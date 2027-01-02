"""Inventory of FSL registration matrices: names, headers, rigidity, composition, loop closure.

Read-only on every root. Only roots named on the command line are walked, to a bounded depth. Folders and
files whose name contains 'redcap' are pruned, and DICOM and listmode files are never opened. NIfTI files are
opened for shape and affine only, unless --overlap is given; TOF and CT values are never read, as they may show a face.
Dates in names are replaced by ranks (<d1>, <d2>, ...).

A matrix 'A_on_B.mat' is taken as FLIRT '-in A -ref B' (mlfsl.Flirt). The name is a claim, not evidence: --overlap
compares the images under the stated direction, the opposite direction and a mirrored input. It registers nothing.

What is not checked: the determinant is 1 whether or not a left-right reversal was missed, and the mirrored
score of a nearly symmetric head is weak evidence only.

Usage: python e7x_mat_inventory.py --root <folder> [--root <folder>] --out <csv> [--depth 5] [--overlap]
"""
# ruff: noqa: E402
from __future__ import annotations

import argparse
import csv
import hashlib
import itertools
import os
import re
from collections.abc import Iterable, Iterator
from dataclasses import dataclass, field
from pathlib import Path

# One thread: the matrices are tiny, and threaded BLAS stalls on a host shared with other jobs.
for _v in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS"):
    os.environ.setdefault(_v, "1")

import nibabel as nib
import numpy as np
from scipy.ndimage import map_coordinates

RIGID_TOL = 2e-3        # old FLIRT versions print few digits
OLD_DZ_MM = 1.65002     # slice spacing stated by archived PET headers
TRUE_DZ_MM = 1.64557
LEVER_MM = 70.0         # distance from the centre at which loops are evaluated (skull base)
DATE = re.compile(r"\d{4}([-_.])\d{2}\1\d{2}|\d{8,}")
FIELDS = ["path", "kind", "in_name", "ref_name", "in_found", "ref_found", "in_shape", "in_vox_mm", "in_det_sign",
          "ref_shape", "ref_vox_mm", "ref_det_sign", "det", "ortho_err", "rot_deg_world", "composed_from",
          "overlap", "loop_closure", "sha256", "verdict", "reason"]


class Masker:
    """Replaces dates by their rank, so that scans stay distinguishable without a date being shown."""

    def __init__(self, texts: Iterable[str]) -> None:
        found = sorted({m.group() for t in texts for m in DATE.finditer(t)})
        self.rank = {d: f"<d{i + 1}>" for i, d in enumerate(found)}

    def __call__(self, text: str) -> str:
        return DATE.sub(lambda m: self.rank.get(m.group(), "<date>"), text)


@dataclass
class Grid:
    """Shape, voxel sizes (mm) and affine of an image, from its header."""

    path: Path
    shape: tuple[int, ...]
    vox: np.ndarray
    affine: np.ndarray

    @classmethod
    def read(cls, path: Path) -> Grid:
        img = nib.load(path)
        return cls(path, img.shape[:3], np.array(img.header.get_zooms()[:3], float), np.asarray(img.affine, float))

    @property
    def positive(self) -> bool:
        return bool(np.linalg.det(self.affine[:3, :3]) > 0)

    def same_as(self, other: Grid) -> bool:
        return self.shape == other.shape and np.allclose(self.affine, other.affine, atol=1e-3)

    def vox2fsl(self) -> np.ndarray:
        """Voxel index to FSL millimetres; FSL reverses x when the determinant is positive."""
        m = np.diag([*self.vox, 1.0])
        if self.positive:
            m[0, 0], m[0, 3] = -self.vox[0], (self.shape[0] - 1) * self.vox[0]
        return m

    def fsl2world(self) -> np.ndarray:
        return self.affine @ np.linalg.inv(self.vox2fsl())

    def centre(self) -> np.ndarray:
        return self.affine @ np.append((np.array(self.shape) - 1) / 2, 1.0)


def fsl_to_world(m: np.ndarray, src: Grid, ref: Grid) -> np.ndarray:
    """World (mm) transform from src to ref for a FLIRT matrix made with -in src -ref ref."""
    return ref.fsl2world() @ m @ np.linalg.inv(src.fsl2world())


@dataclass
class Record:
    """One matrix file and what was established about it."""

    path: Path
    kind: str = "fsl"
    m: np.ndarray | None = None
    src: Grid | None = None
    ref: Grid | None = None
    world: np.ndarray | None = None
    row: dict[str, object] = field(default_factory=dict)


def walk(roots: Iterable[Path], depth: int) -> Iterator[Path]:
    """Files below the roots, to a bounded depth, never entering or yielding a 'redcap' name."""
    for root in roots:
        if "redcap" in str(root).lower():
            raise ValueError("a root whose path contains 'redcap' is refused")
        base = len(root.parts)
        for folder, dirs, files in os.walk(root):
            level = len(Path(folder).parts) - base
            dirs[:] = sorted(d for d in dirs if "redcap" not in d.lower()) if level < depth else []
            yield from (Path(folder) / f for f in sorted(files) if "redcap" not in f.lower())


def read_matrix(path: Path) -> tuple[str, np.ndarray | None]:
    """Kind of file ('fsl', 't4', 'matlab', 'other') and, for 'fsl', its 4 x 4 matrix."""
    with path.open("rb") as f:
        head = f.read(4096)
    if path.name.endswith("_t4"):
        return "t4", None
    if head.startswith(b"MATLAB") or b"\x00" in head or head.startswith(b"\x89HDF"):
        return "matlab", None
    try:
        m = np.array([[float(x) for x in s.split()] for s in head.decode("ascii").splitlines() if s.strip()])
    except ValueError:
        return "other", None
    return ("fsl", m) if m.shape == (4, 4) and np.allclose(m[3], [0, 0, 0, 1]) else ("other", None)


def split_name(path: Path) -> tuple[str, str]:
    """(input, reference) claimed by the name; the last '_on_' separates them, as inputs may contain one."""
    stem = path.name.removesuffix(".mat")
    if path.name.endswith("_t4"):
        a, _, b = stem.removesuffix("_t4").partition("_to_op_")
        return a, b
    a, sep, b = stem.rpartition("_on_")
    return (a, b) if sep else (stem, "")


def scan_key(name: str) -> str:
    """Name of the head pose: modality for MR, session and tracer for PET (statics and averages share it)."""
    pet = re.search(r"(ses-[^_]+)_trc-([a-z]+)", name)
    if pet and "_on_" not in name:
        return "_".join(pet.groups())
    for tag in ("tof", "t1w", "ct"):
        if re.search(rf"(^|[_-]){tag}([_-]|$)", name.lower()):
            return tag
    return name


def may_show_face(name: str) -> bool:
    """True for TOF, angiography and CT names, whose image values are never read."""
    return re.search(r"tof|angio|(^|[_-])ct([_.-]|$)", name.lower()) is not None


def find_grid(name: str, images: dict[str, list[Path]]) -> tuple[Grid | None, str]:
    """Grid of the image a name refers to: exact name first, then an abbreviation if its candidates agree."""
    exact = images.get(name, [])
    pool = exact or ([p for n, ps in images.items() for p in ps if "_on_" not in n and scan_key(n) == name.lower()]
                     if name.lower() in ("tof", "t1w") else [])
    if not pool:
        return None, "no"
    grids = []
    for p in pool:
        try:
            grids.append(Grid.read(p))
        except (OSError, nib.filebasedimages.ImageFileError):
            return None, "unreadable"
    if any(not grids[0].same_as(g) for g in grids[1:]):
        return None, f"ambiguous ({len(grids)} grids)"
    return grids[0], "exact" if exact else "by abbreviation"


def rigidity(m: np.ndarray) -> tuple[float, float]:
    """Determinant and largest deviation of R'R from the identity."""
    r = m[:3, :3]
    return float(np.linalg.det(r)), float(np.abs(r.T @ r - np.eye(3)).max())


def rotation(w: np.ndarray) -> tuple[float, np.ndarray]:
    """Angle (degrees) and axis of a world rotation."""
    r = w[:3, :3]
    angle = float(np.degrees(np.arccos(np.clip((np.trace(r) - 1) / 2, -1, 1))))
    vals, vecs = np.linalg.eig(r)
    return angle, np.real(vecs[:, np.argmin(np.abs(vals - 1))])


def displacement(a: np.ndarray, b: np.ndarray, centre: np.ndarray) -> float:
    """Largest distance (mm) between two transforms, over the centre and six points LEVER_MM from it."""
    offsets = np.vstack([np.zeros(3), LEVER_MM * np.eye(3), -LEVER_MM * np.eye(3)])
    pts = np.c_[centre[:3] + offsets, np.ones(7)].T
    return float(np.linalg.norm(((a - b) @ pts)[:3], axis=0).max())


def nmi(x: np.ndarray, y: np.ndarray, bins: int = 48) -> float:
    """Normalised mutual information of two samples, clipped at their 1st and 99th percentiles."""
    x, y = (np.clip(v, *np.percentile(v, [1, 99])) for v in (x, y))
    p = np.histogram2d(x, y, bins)[0]
    p /= p.sum()

    def entropy(q: np.ndarray) -> float:
        q = q[q > 0]
        return float(-(q * np.log(q)).sum())

    return (entropy(p.sum(0)) + entropy(p.sum(1))) / entropy(p)


def overlap_scores(m: np.ndarray, src: Grid, ref: Grid, step_mm: float = 4.0) -> dict[str, float]:
    """NMI of the images under the stated direction, the opposite one, and with the input mirrored."""
    vol = {}
    for key, g in (("src", src), ("ref", ref)):
        v = np.asarray(nib.load(g.path).dataobj, dtype=np.float32)
        vol[key] = v if v.ndim == 3 else v.mean(axis=-1)
    axes = [np.arange(0, n, max(1, round(step_mm / z))) for n, z in zip(ref.shape, ref.vox)]
    ijk = np.stack([g.ravel() for g in np.meshgrid(*axes, indexing="ij")] + [np.ones(np.prod([len(a) for a in axes]))])
    target = vol["ref"][tuple(ijk[:3].astype(int))]
    mirror = np.eye(4)
    mirror[0, 0], mirror[0, 3] = -1, src.shape[0] - 1
    ref2src = np.linalg.inv(src.affine) @ np.linalg.inv(fsl_to_world(m, src, ref)) @ ref.affine
    opposite = np.linalg.inv(src.affine) @ fsl_to_world(m, ref, src) @ ref.affine
    out = {}
    for key, t in (("stated", ref2src), ("opposite", opposite), ("mirrored", mirror @ ref2src)):
        out[key] = nmi(map_coordinates(vol["src"], (t @ ijk)[:3], order=1, cval=0.0), target)
    return out


def find_composed(recs: list[Record]) -> None:
    """Mark matrices equal to the inverse of another, or to the product of two others."""
    ms = [(r, *split_name(r.path)) for r in recs if r.m is not None]
    for r, a, c in ms:
        for s, b, d in ms:
            if s is not r and (b, d) == (c, a) and np.allclose(r.m @ s.m, np.eye(4), atol=1e-2):
                r.row["composed_from"] = f"inverse of or inverted to {s.path.name}"
        for (s, a1, b1), (t, b2, c2) in itertools.permutations(ms, 2):
            if r not in (s, t) and a1 == a and c2 == c and b1 == b2 and np.allclose(t.m @ s.m, r.m, atol=1e-2):
                r.row["composed_from"] = f"{s.path.name} then {t.path.name}"


def close_loops(recs: list[Record]) -> None:
    """Record, for each matrix, its disagreement in mm with every one- or two-step route joining the same scans."""
    edges = []
    for r in recs:
        if r.world is not None:
            a, b = (scan_key(n) for n in split_name(r.path))
            edges += [(r, a, b, r.world), (r, b, a, np.linalg.inv(r.world))]
    for r in recs:
        if r.world is None:
            continue
        a, b = (scan_key(n) for n in split_name(r.path))
        found = [f"{displacement(r.world, w, r.src.centre()):.2f} mm via {s.path.name}"
                 for s, p, q, w in edges if s is not r and (p, q) == (a, b)]
        found += [f"{displacement(r.world, w2 @ w1, r.src.centre()):.2f} mm via {s.path.name} and {t.path.name}"
                  for s, p, q, w1 in edges for t, q2, z, w2 in edges
                  if len({id(r), id(s), id(t)}) == 3 and p == a and q == q2 and z == b and q not in (a, b)]
        r.row["loop_closure"] = "; ".join(found)


def judge(r: Record) -> tuple[str, str]:
    """Verdict and reason."""
    if r.kind == "t4":
        return "unknown", "4dfp transform, not FSL; conversion may be lossy and needs a round-trip test with 4dfp tools"
    if r.m is None:
        return "unusable", "not a 4 x 4 text matrix (MATLAB data or other text)"
    det, ortho = rigidity(r.m)
    if abs(det - 1) > RIGID_TOL or ortho > RIGID_TOL:
        return "unusable", "not rigid (scaling, shear or reflection)"
    if r.src is None or r.ref is None:
        return "unknown", "rigid, but the grid of the input or reference is not established"
    notes = []
    angle, axis = rotation(r.world)
    if angle > 150:
        near_ap = abs(axis[1]) > 0.9
        notes.append(f"world rotation {angle:.0f} deg" + (" about the anterior-posterior axis (archived head first)"
                                                          if near_ap else ""))
    if any(abs(g.vox[2] - OLD_DZ_MM) < 1e-3 for g in (r.src, r.ref)):
        notes.append(f"header slice spacing {OLD_DZ_MM}, true {TRUE_DZ_MM}")
    verdict = "usable after conversion" if notes else "usable"
    notes.append("left-right reversal not excluded")
    scores = r.row.get("_scores")
    if scores is None:
        notes.append("direction rests on the name")
    elif scores["opposite"] >= scores["stated"]:
        return "unknown", "the opposite direction overlays at least as well; " + "; ".join(notes)
    return verdict, "; ".join(notes)


def inventory(roots: list[Path], depth: int = 5, overlap: bool = False) -> list[dict[str, object]]:
    """Rows of the inventory, with masked names."""
    files = list(walk(roots, depth))
    images: dict[str, list[Path]] = {}
    for p in files:
        if p.name.endswith((".nii", ".nii.gz")):
            images.setdefault(re.sub(r"\.nii(\.gz)?$", "", p.name), []).append(p)
    recs = []
    for p in (f for f in files if f.name.endswith((".mat", "_t4"))):
        kind, m = read_matrix(p)
        r = Record(p, kind, m)
        a, b = split_name(p)
        r.row = dict(path=str(p), kind=kind, in_name=a, ref_name=b,
                     sha256=hashlib.sha256(p.read_bytes()).hexdigest() if kind in ("fsl", "t4") else "")
        if m is not None:
            r.src, r.row["in_found"] = find_grid(a, images)
            r.ref, r.row["ref_found"] = find_grid(b, images)
            r.row["det"], r.row["ortho_err"] = (f"{v:.6f}" for v in rigidity(m))
            for tag, g in (("in", r.src), ("ref", r.ref)):
                if g is not None:
                    r.row |= {f"{tag}_shape": "x".join(map(str, g.shape)),
                              f"{tag}_vox_mm": " ".join(f"{v:.5f}" for v in g.vox),
                              f"{tag}_det_sign": "+" if g.positive else "-"}
            if r.src is not None and r.ref is not None:
                r.world = fsl_to_world(m, r.src, r.ref)
                r.row["rot_deg_world"] = f"{rotation(r.world)[0]:.2f}"
                if overlap and any(may_show_face(g.path.name) for g in (r.src, r.ref)):
                    r.row["overlap"] = "not run: TOF or CT, may not be de-faced"
                elif overlap:
                    r.row["_scores"] = overlap_scores(m, r.src, r.ref)
                    r.row["overlap"] = " ".join(f"{k}={v:.4f}" for k, v in r.row["_scores"].items())
        recs.append(r)
    find_composed(recs)
    close_loops(recs)
    mask = Masker(map(str, files))
    rows = []
    for r in recs:
        r.row["verdict"], r.row["reason"] = judge(r)
        rows.append({k: mask(str(r.row.get(k, ""))) if k != "sha256" else r.row.get(k, "") for k in FIELDS})
    return rows


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", type=Path, action="append", required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--depth", type=int, default=5)
    ap.add_argument("--overlap", action="store_true", help="read image values to test the direction")
    a = ap.parse_args()
    rows = inventory(a.root, a.depth, a.overlap)
    with a.out.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, FIELDS)
        w.writeheader()
        w.writerows(rows)
    for v in ("usable", "usable after conversion", "unknown", "unusable"):
        print(f"{v}: {sum(r['verdict'] == v for r in rows)}")


if __name__ == "__main__":
    main()
