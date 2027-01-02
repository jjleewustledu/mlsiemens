"""Self-checks of e7x_mat_inventory.py on synthetic images and matrices.

Run: python -m pytest test_e7x_mat_inventory.py
"""
# ruff: noqa: E402
from __future__ import annotations

import os
from pathlib import Path

# One thread: the matrices are tiny, and threaded BLAS stalls on a host shared with other jobs.
for _v in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS"):
    os.environ.setdefault(_v, "1")

import nibabel as nib
import numpy as np
import pytest

import e7x_mat_inventory as mi

DAY = "20010203"     # invented
HO = f"sub-X_ses-{DAY}040506_trc-ho_proc-static"
CO = f"sub-X_ses-{DAY}050607_trc-co_proc-static"


def _pose(deg: float, axis: int, shift: tuple[float, float, float]) -> np.ndarray:
    c, s = np.cos(np.radians(deg)), np.sin(np.radians(deg))
    i, j = [k for k in range(3) if k != axis]
    w = np.eye(4)
    w[i, i], w[i, j], w[j, i], w[j, j] = c, -s, s, c
    w[:3, 3] = shift
    return w


def _head(xyz: np.ndarray) -> np.ndarray:
    """An asymmetric head in person coordinates (mm)."""
    x, y, z = xyz[:3]
    body = ((x / 60) ** 2 + (y / 75) ** 2 + (z / 55) ** 2 < 1).astype(float)
    spots = [(30, 20, 10, 12, 3.0), (-20, -40, 20, 15, 2.0), (10, 45, -25, 10, 4.0)]
    return body + sum(h * np.exp(-((x - a) ** 2 + (y - b) ** 2 + (z - c) ** 2) / (2 * s * s))
                      for a, b, c, s, h in spots)


def _image(path: Path, pose: np.ndarray, vox: tuple[float, float, float], x_sign: int) -> mi.Grid:
    """Head moved by pose (person to world), on a centred grid whose x axis has the given sign."""
    shape = tuple(int(200 / v) for v in vox)
    aff = np.diag([x_sign * vox[0], vox[1], vox[2], 1.0])
    aff[:3, 3] = -aff[:3, :3] @ ((np.array(shape) - 1) / 2)
    ijk = np.stack([g.ravel() for g in np.indices(shape)] + [np.ones(np.prod(shape))])
    img = _head(np.linalg.inv(pose) @ aff @ ijk).reshape(shape).astype(np.float32)
    nib.save(nib.Nifti1Image(img, aff), path)
    return mi.Grid.read(path)


def _save(path: Path, world: np.ndarray, src: mi.Grid, ref: mi.Grid) -> np.ndarray:
    m = np.linalg.inv(ref.fsl2world()) @ world @ src.fsl2world()
    np.savetxt(path, m, fmt="%.10f")
    return m


@pytest.fixture
def tree(tmp_path: Path) -> dict[str, object]:
    poses = {"t1": np.eye(4), "ho": _pose(8, 0, (3, -6, 12)), "co": _pose(180, 1, (2, 4, -5))}
    g = {"t1": _image(tmp_path / "sub-X_T1w_orient-std_brain.nii.gz", poses["t1"], (4, 4, 4), 1),
         "ho": _image(tmp_path / f"{HO}.nii.gz", poses["ho"], (4, 4, 5), -1),
         "co": _image(tmp_path / f"{CO}.nii.gz", poses["co"], (4, 4, 5), -1)}
    _save(tmp_path / f"T1w_on_{HO}.mat", poses["ho"], g["t1"], g["ho"])
    _save(tmp_path / f"T1w_on_{CO}.mat", poses["co"], g["t1"], g["co"])
    return {"dir": tmp_path, "poses": poses, "grids": g}


def _row(rows: list[dict[str, object]], text: str) -> dict[str, object]:
    return next(r for r in rows if text in str(r["path"]))


def test_world_transform_is_recovered_despite_the_x_reversal(tree: dict[str, object]) -> None:
    g, d = tree["grids"], tree["dir"]
    _, m = mi.read_matrix(d / f"T1w_on_{HO}.mat")
    assert g["t1"].positive and not g["ho"].positive
    np.testing.assert_allclose(mi.fsl_to_world(m, g["t1"], g["ho"]), tree["poses"]["ho"], atol=1e-6)


def test_direction_and_half_turn(tree: dict[str, object]) -> None:
    rows = mi.inventory([tree["dir"]], overlap=True)
    assert _row(rows, "trc-ho")["verdict"] == "usable"
    co = _row(rows, "trc-co")
    assert co["verdict"] == "usable after conversion" and "anterior-posterior" in co["reason"]


def test_matrix_saved_the_wrong_way_round_is_not_called_usable(tree: dict[str, object]) -> None:
    f = tree["dir"] / f"T1w_on_{HO}.mat"
    np.savetxt(f, np.linalg.inv(np.loadtxt(f)), fmt="%.10f")
    assert _row(mi.inventory([tree["dir"]], overlap=True), "trc-ho")["verdict"] == "unknown"


def test_loop_closure_reports_a_planted_error_of_two_mm(tree: dict[str, object]) -> None:
    p, g, d = tree["poses"], tree["grids"], tree["dir"]
    direct = p["co"] @ np.linalg.inv(p["ho"])
    direct[0, 3] += 2.0
    _save(d / f"{HO}_on_{CO}.mat", direct, g["ho"], g["co"])
    row = _row(mi.inventory([d]), "trc-ho_proc-static_on_")
    assert row["loop_closure"].startswith("2.00 mm via") and row["composed_from"] == ""


def test_products_and_inverses_are_recognised(tree: dict[str, object]) -> None:
    d = tree["dir"]
    a, b = (np.loadtxt(d / f"T1w_on_{s}.mat") for s in (HO, CO))
    np.savetxt(d / f"{HO}_on_T1w.mat", np.linalg.inv(a), fmt="%.10f")
    np.savetxt(d / f"{HO}_on_{CO}.mat", b @ np.linalg.inv(a), fmt="%.10f")
    rows = mi.inventory([d])
    assert "then" in _row(rows, "trc-ho_proc-static_on_sub")["composed_from"]
    assert "inverse" in _row(rows, "trc-ho_proc-static_on_T1w")["composed_from"]


def test_other_files_and_scalings_are_rejected(tmp_path: Path) -> None:
    (tmp_path / "indices.mat").write_bytes(b"MATLAB 5.0 MAT-file" + bytes(100))
    np.savetxt(tmp_path / "A_on_B.mat", np.diag([1.02, 1, 1, 1]))
    np.savetxt(tmp_path / "C_on_D.mat", np.eye(4))
    (tmp_path / "E_to_op_F_t4").write_text("t4\n1 0 0 0\n")
    rows = mi.inventory([tmp_path])
    got = {Path(str(r["path"])).name: r["verdict"] for r in rows}
    assert got == {"A_on_B.mat": "unusable", "C_on_D.mat": "unknown", "E_to_op_F_t4": "unknown",
                   "indices.mat": "unusable"}


def test_dates_are_masked_and_forbidden_names_pruned(tree: dict[str, object]) -> None:
    hidden = tree["dir"] / "RedCap"
    hidden.mkdir()
    np.savetxt(hidden / "A_on_B.mat", np.eye(4))
    rows = mi.inventory([tree["dir"]])
    text = " ".join(str(v) for r in rows for k, v in r.items() if k not in ("sha256", "det", "ortho_err"))
    assert len(rows) == 2 and DAY not in text and "<d" in text
    with pytest.raises(ValueError):
        mi.inventory([hidden])


def test_tof_values_are_never_read(tree: dict[str, object], monkeypatch: pytest.MonkeyPatch) -> None:
    d, g = tree["dir"], tree["grids"]
    tof = _image(d / "sub-X_tof_fl3d_orient-std.nii.gz", np.eye(4), (4, 4, 4), -1)
    _save(d / f"tof_on_{HO}.mat", tree["poses"]["ho"], tof, g["ho"])
    read = []
    monkeypatch.setattr(mi, "overlap_scores", lambda m, s, r: read.extend([s.path.name, r.path.name])
                        or {"stated": 1.2, "opposite": 1.0, "mirrored": 1.1})
    row = _row(mi.inventory([d], overlap=True), "tof_on_")
    assert row["overlap"].startswith("not run") and row["verdict"] == "usable"
    assert read and not any("tof" in n for n in read)
