"""Line-spread measurements on a line-source phantom image (SPEC-E7X, Q-1 to Q-5).

Independent of the reconstruction code (requirement V-5): it reads only NIfTI.

For each axial plane that holds the line, the image is cropped about the line, a constant
baseline is taken from the annulus 10 to 15 mm from the line and subtracted, and the image
is projected onto x and onto y within R_trunc = 12 mm, which gives two line-spread functions.
Planes (and frames) are recentred on the line and pooled, weighted by activity.  From the
pooled functions:

    fwhm, fwtm   NEMA: parabolic peak through the top three samples, linear interpolation
                 at 50 % and 10 % of that peak
    mom          2.355 x sqrt(second moment) within R_trunc, the moment-matched Gaussian FWHM
    line_kBq_mm  baseline-subtracted activity per unit length of line, within R_trunc
    undershoot   minimum of the pooled function, 3 to 10 mm from the line, as a fraction of peak

Usage:
    python e7x_lsf.py image.nii.gz [more.nii.gz ...] [--z0 K --z1 K] [--per-frame] [--png DIR]
                      [--csv out.csv] [--search-mm 60]
"""
from __future__ import annotations

import argparse
import csv
import sys
from pathlib import Path

import nibabel as nib
import numpy as np

R_TRUNC_MM = 12.0
BASE_IN_MM, BASE_OUT_MM = 10.0, 15.0
GRID_MM = np.arange(-15.0, 15.0 + 1e-9, 0.05)


def _width(u: np.ndarray, f: np.ndarray, frac: float) -> float:
    """NEMA width of profile f(u) at fraction frac of its parabolic peak; nan if undefined."""
    k = int(np.argmax(f))
    if k == 0 or k == len(f) - 1:
        return float("nan")
    y0, y1, y2 = f[k - 1], f[k], f[k + 1]
    den = y0 - 2 * y1 + y2
    peak = y1 - 0.125 * (y2 - y0) ** 2 / den if den < 0 else y1
    level = frac * peak
    left = k
    while left > 0 and f[left] > level:
        left -= 1
    right = k
    while right < len(f) - 1 and f[right] > level:
        right += 1
    if f[left] > level or f[right] > level:
        return float("nan")
    ul = u[left] + (level - f[left]) * (u[left + 1] - u[left]) / (f[left + 1] - f[left])
    ur = u[right] - (level - f[right]) * (u[right] - u[right - 1]) / (f[right - 1] - f[right])
    return float(ur - ul)


def _moment_fwhm(u: np.ndarray, f: np.ndarray) -> float:
    m = np.abs(u) <= R_TRUNC_MM
    w = f[m]
    s = w.sum()
    if s <= 0:
        return float("nan")
    mu = (u[m] * w).sum() / s
    var = (((u[m] - mu) ** 2) * w).sum() / s
    return float(2.3548 * np.sqrt(var)) if var > 0 else float("nan")


def find_line(vol: np.ndarray, vox: tuple[float, float, float], search_mm: float,
              z0: int | None, z1: int | None) -> dict[int, tuple[float, float]]:
    """Planes holding the line, and its (x, y) position in voxels in each.

    A plane is a candidate if its peak is compact (area above half maximum under 60 mm^2, which
    excludes a tracer reservoir).  The line is a run of at least five consecutive candidates whose
    peak moves by at most 1.5 voxels between neighbours, taking the brightest such run; a
    straight line is fitted to it.
    """
    nx, ny, nz = vol.shape
    hx, hy = int(search_mm / vox[0]), int(search_mm / vox[1])
    cx, cy = nx // 2, ny // 2
    sub = vol[cx - hx:cx + hx + 1, cy - hy:cy + hy + 1, :]
    zs = np.arange(nz) if z0 is None else np.arange(z0, z1 + 1)
    px, py, ok, amp = [], [], [], []
    for z in zs:
        p = sub[:, :, z]
        k = np.unravel_index(int(np.argmax(p)), p.shape)
        px.append(k[0] + cx - hx)
        py.append(k[1] + cy - hy)
        area = (p > 0.5 * p[k]).sum() * vox[0] * vox[1]
        ok.append(p[k] > 0 and area < 60.0)
        amp.append(float(p[k]))
    px, py, ok, amp = np.array(px, float), np.array(py, float), np.array(ok), np.array(amp)
    best, start, best_score = (0, 0), None, 0.0
    for i in range(len(zs) + 1):
        good = i < len(zs) and ok[i] and (
            start is None or np.hypot(px[i] - px[i - 1], py[i] - py[i - 1]) <= 1.5)
        if good and start is None:
            start = i
        elif not good and start is not None:
            score = amp[start:i].sum()  # the brightest run of at least five planes
            if i - start >= 5 and score > best_score:
                best, best_score = (start, i), score
            start = i if (i < len(zs) and ok[i]) else None
    lo, hi = best
    if hi - lo < 5:
        raise RuntimeError("no line found")
    if z0 is None and hi - lo > 8:
        lo, hi = lo + 2, hi - 2  # away from end caps and reservoir
    sel = slice(lo, hi)
    ax = np.polyfit(zs[sel], px[sel], 1)
    ay = np.polyfit(zs[sel], py[sel], 1)
    return {int(z): (float(np.polyval(ax, z)), float(np.polyval(ay, z))) for z in zs[sel]}


def plane_lsf(img: np.ndarray, vox: tuple[float, float, float], xc: float, yc: float):
    """Baseline-subtracted line-spread functions of one plane on GRID_MM, and line activity."""
    hx, hy = int(np.ceil(BASE_OUT_MM / vox[0])) + 1, int(np.ceil(BASE_OUT_MM / vox[1])) + 1
    ix, iy = int(round(xc)), int(round(yc))
    crop = img[ix - hx:ix + hx + 1, iy - hy:iy + hy + 1].astype(float)
    x = (np.arange(ix - hx, ix + hx + 1) - xc) * vox[0]
    y = (np.arange(iy - hy, iy + hy + 1) - yc) * vox[1]
    X, Y = np.meshgrid(x, y, indexing="ij")
    R = np.hypot(X, Y)
    base = crop[(R >= BASE_IN_MM) & (R <= BASE_OUT_MM)].mean()
    d = crop - base
    # refine the centre once by centroid within 6 mm
    m = R <= 6.0
    s = d[m].sum()
    if s > 0:
        x, y = x - (X[m] * d[m]).sum() / s, y - (Y[m] * d[m]).sum() / s
        X, Y = np.meshgrid(x, y, indexing="ij")
        R = np.hypot(X, Y)
        base = crop[(R >= BASE_IN_MM) & (R <= BASE_OUT_MM)].mean()
        d = crop - base
    lx = (d * (np.abs(Y) <= R_TRUNC_MM)).sum(axis=1) * vox[1]
    ly = (d * (np.abs(X) <= R_TRUNC_MM)).sum(axis=0) * vox[0]
    activity = d[R <= R_TRUNC_MM].sum() * vox[0] * vox[1]  # Bq/mL x mm^2 = mBq/mm
    gx = np.interp(GRID_MM, x, lx, left=0.0, right=0.0)
    gy = np.interp(GRID_MM, y, ly, left=0.0, right=0.0)
    return gx, gy, activity * 1e-6, base  # kBq/mm


def measure(vol: np.ndarray, vox, line: dict[int, tuple[float, float]]) -> dict:
    sx = np.zeros_like(GRID_MM)
    sy = np.zeros_like(GRID_MM)
    acts, bases = [], []
    for z, (xc, yc) in line.items():
        gx, gy, a, b = plane_lsf(vol[:, :, z], vox, xc, yc)
        sx += gx
        sy += gy
        acts.append(a)
        bases.append(b)
    out = {"n_planes": len(line), "line_kBq_mm": float(np.mean(acts)),
           "baseline_Bq_mL": float(np.mean(bases))}
    for name, f in (("x", sx), ("y", sy)):
        out[f"fwhm_{name}"] = _width(GRID_MM, f, 0.5)
        out[f"fwtm_{name}"] = _width(GRID_MM, f, 0.1)
        out[f"mom_{name}"] = _moment_fwhm(GRID_MM, np.clip(f, 0, None))
        ring = (np.abs(GRID_MM) >= 3.0) & (np.abs(GRID_MM) <= 10.0)
        out[f"undershoot_{name}"] = float(f[ring].min() / f.max()) if f.max() > 0 else float("nan")
    out["_lsf"] = (sx, sy)
    return out


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    ap.add_argument("images", nargs="+")
    ap.add_argument("--z0", type=int)
    ap.add_argument("--z1", type=int)
    ap.add_argument("--per-frame", action="store_true", help="also one row per frame of 4D images")
    ap.add_argument("--search-mm", type=float, default=60.0)
    ap.add_argument("--csv")
    ap.add_argument("--png", help="folder for a plot of the pooled line-spread functions")
    args = ap.parse_args(argv)

    rows = []
    for fn in args.images:
        nii = nib.load(fn)
        vox = tuple(float(v) for v in nii.header.get_zooms()[:3])
        data = np.asanyarray(nii.dataobj).astype(np.float32)
        data = np.nan_to_num(data)
        mean = data.mean(axis=3) if data.ndim == 4 else data
        try:
            line = find_line(mean, vox, args.search_mm, args.z0, args.z1)
        except RuntimeError as e:
            print(f"{Path(fn).name}: {e}", file=sys.stderr)
            continue
        zs = sorted(line)
        res = measure(mean, vox, line)
        lsf = res.pop("_lsf")
        rows.append({"file": Path(fn).name, "frame": "mean", "vox_mm": round(vox[0], 3),
                     "z0": zs[0], "z1": zs[-1], **res})
        if args.per_frame and data.ndim == 4:
            for t in range(data.shape[3]):
                r = measure(data[:, :, :, t], vox, line)
                r.pop("_lsf")
                rows.append({"file": Path(fn).name, "frame": t, "vox_mm": round(vox[0], 3),
                             "z0": zs[0], "z1": zs[-1], **r})
        if args.png:
            import matplotlib
            matplotlib.use("Agg")
            import matplotlib.pyplot as plt
            fig, ax = plt.subplots(1, 2, figsize=(9, 3.2))
            for k, nm in enumerate("xy"):
                ax[k].plot(GRID_MM, lsf[k] / lsf[k].max(), lw=1.5)
                ax[k].axhline(0, color="0.6", lw=0.5)
                ax[k].set_xlabel(f"{nm} (mm)")
                ax[k].set_title(f"FWHM {res['fwhm_' + nm]:.2f}  mom {res['mom_' + nm]:.2f} mm",
                                fontsize=9)
            fig.suptitle(Path(fn).name[:90], fontsize=8)
            fig.tight_layout()
            Path(args.png).mkdir(parents=True, exist_ok=True)
            fig.savefig(Path(args.png) / (Path(fn).name.split(".nii")[0] + "_lsf.png"), dpi=110)
            plt.close(fig)

    if not rows:
        return 1
    cols = list(rows[0])
    w = csv.DictWriter(open(args.csv, "w", newline="") if args.csv else sys.stdout, fieldnames=cols)
    w.writeheader()
    for r in rows:
        w.writerow({k: (f"{v:.4g}" if isinstance(v, float) else v) for k, v in r.items()})
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
