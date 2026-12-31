---
title: "Plan: exploring e7 reconstruction parameters for IDIFs and TACs"
description: >
  Phased campaign of e7 reconstructions, first on line-source phantoms and then on one human
  subject's CO, OO, HO and FDG listmode, to choose OSEM iterations, PSF modelling, matrix and
  frame schedules for image-derived input functions and tissue time-activity curves.
keywords: [e7, JSRecon12, BrainMoCo, OSEM, PSF, TOF, IDIF, TAC, partial volume, phantom, Vision 600]
code_keywords: [E7Recon, E7ReconSpec, BrainMoCo2, BrainMoCoParams2, BrainMoCoBuilder]
status: draft
completion: spec-only
spec_type: plan
related_specs:
  - depends_on: SPEC_e7_recon_exploration.md
---

# Plan: exploring e7 reconstruction parameters for IDIFs and TACs

Written 2026-12-27. Normative requirements are in
[SPEC_e7_recon_exploration.md](SPEC_e7_recon_exploration.md); this plan gives the order of work,
the sweeps, their cost, and what each phase must deliver. Where the two differ, the spec wins.

Status markers: a completed phase or step is marked ✅. Nothing is complete yet.

## 1. Purpose

Choose, per tracer, one reconstruction recipe and one frame schedule for dynamic [15O]CO,
[15O]O2, [15O]H2O and [18F]FDG scans on the Biograph Vision 600, such that

- image-derived input functions (IDIFs) keep the shape of the bolus, and
- tissue time-activity curves (TACs) are unbiased down to the shortest frames,

with a point-spread kernel that the idif2026 project can use for forward partial-volume
correction (PVC).

## 2. Starting point

### 2.1 Recipes in use

| | Production listmode reconstruction | Console phantom reconstruction |
|---|---|---|
| Algorithm | OP-OSEM, 4 iterations × 5 subsets | OSEM, 8 iterations × 5 subsets |
| PSF modelling | on | off |
| TOF | on | on |
| Matrix, in-plane voxel | 440 at zoom 2, about 0.8 mm | 220, 1.65 mm (440 variants also exist) |
| Axial voxel | 1.65 mm (159 planes) | 1.65 mm, or 3 mm for one O-15 series |
| Post-filter | none | all-pass |
| Scatter | absolute | console default |

Production schedules, from `test/+mlsiemens_unittest/Test_JSReconBuilder_Win_20260111.m`:
windows of 10 s sliding by 1 s (CO × 29, HO and OO × 11, FDG × 29), then coarse late frames
(OO 20 s × 4 from 30 s; FDG 300 s from 300 s).

### 2.2 What the phantom report established

Source: `vision600_psf_qc_report` (Box, `Vlassenko-Goyal/resolution_phantoms`), a line source
in a PMMA cylinder, reconstructed at the console.

| Nuclide | FWHM, NEMA (mm) | FWHM, moment-matched (mm) | Supplied to SGTM (mm) |
|---|---|---|---|
| F-18, water-filled | 4.69–4.91 | 4.74–5.30 | 4.74 |
| O-15, water-filled | 6.37–6.39 | 6.05 | 6.05 |

These kernels describe the console recipe. They do not describe the production listmode
recipe, which differs in iterations, PSF modelling and voxel size. Closing that gap is the
first purpose of Phase 1.

### 2.3 Data

| Dataset | Location under `rawdata/` | Listmode | Note |
|---|---|---|---|
| O-15 water phantom, in air | `Phantom3_015_water_phantom_20160226` | 0.5 GB | about 360 s; decays through a count ladder |
| FDG phantom in tap water | `FDGphantom+tap_water_FDGphantom+tap_water` | 31.8 GB | 1800 s |
| O-15 phantom, water-filled | not yet present | — | manual retrieval from archive expected about 2027-01-04 |
| Human, CO | `sub-<e7x_subject>`, second TriplePack, 1st listmode | 5.2 GB | |
| Human, OO | `sub-<e7x_subject>`, second TriplePack, 2nd listmode | 4.1 GB | |
| Human, HO | `sub-<e7x_subject>`, second TriplePack, 3rd listmode | 4.4 GB | |
| Human, FDG | `sub-<e7x_subject>`, FDG acquisition | 4.0 GB | small for FDG; confirm its duration in Phase 0 |

The first TriplePack of `sub-<e7x_subject>` (its first CO, OO and HO) is out of scope.

### 2.4 Tools and host

- `mlsiemens.E7ReconSpec` describes one reconstruction; `sweep()` makes variants, each with its
  own tag. `mlsiemens.E7Recon` plans, runs in parallel, checks output, builds NIfTI and reports.
- The reconstruction host has 72 logical cores, 473 GB RAM and e7, JSRecon12 and BMC installed.
  D: had 1.47 TB free on 2026-12-27.
- Every e7 run copies its listmode folder. A run on the FDG phantom therefore needs 32 GB.
- JSRecon12 accepts only matrix 440 or 220 for the Vision, so in-plane voxels are about 0.8 mm
  or 1.65 mm and nothing between.

## 3. Guiding criterion

Forward PVC convolves a model with the scanner kernel. It needs a kernel that is known,
stationary across the image and independent of counts, more than it needs the smallest kernel.
The campaign therefore looks for the cheapest recipe at which

1. resolution has converged with iteration count, and
2. resolution and quantitation are the same in a 3-s bolus frame and in a late frame.

Noise is handled downstream by averaging over regions. A Gaussian post-filter is linear and is
applied offline; it costs no e7 runs.

## 4. Phases

### Phase 0. Setup and smoke runs (about half a day)

| Step | Work | Done when |
|---|---|---|
| 0.1 | Commit `E7Recon.m`, `E7ReconSpec.m`, `Test_E7Recon.m` | campaign code has a commit hash |
| 0.2 | Build `sourcedata/sub-*/ses-*/lm` folders from rawdata for both phantoms and the four human sessions; phantoms get `sub-` and `ses-` names | `E7Recon(lm_path)` constructs for all six |
| 0.3 | `E7Recon.plan()` dry run of Phase 1a | plan table has no shared working folders |
| 0.4 | One static reconstruction per dataset at the production recipe | images exist; attenuation and scatter corrections recorded as applied |
| 0.5 | Check that motion correction leaves the line source in place | line centroid within one voxel of the console image |
| 0.6 | One static reconstruction at matrix 220 | images exist, or the failure is recorded (an earlier sweep left an `Errors-r220` folder) |
| 0.7 | Record wall time and disk per run; confirm the FDG listmode's duration | numbers entered in §6 |

### Phase 1. Phantoms (2 to 3 days)

| Step | Data | Framing | Sweep | e7 runs |
|---|---|---|---|---|
| 1a | FDG phantom | one 300-s frame | iterations 2, 4, 8, 12, 16, 24 × PSF on, off at 440; iterations 4, 8, 16 × PSF on, off at 220 | 18 |
| 1b | FDG phantom | 3 s × 10, 5 s × 6, 10 s × 6, 30 s × 4, 60 s × 2 | the 4 to 6 best recipes of 1a | 4 to 6 |
| 1c | O-15 phantom, in air | 10 s × 36, and one static frame | iterations 2, 4, 8, 12, 16, 24 × PSF on, off × matrix 440, 220 | 48 |
| 1d | O-15 phantom, water-filled, when retrieved | as 1c | the O-15 shortlist and production, at 440 and 220 | 6 to 8 |

Runs on the FDG phantom go in batches of five, with `E7Recon.clean()` after each batch
(160 GB per batch).

What is measured, with the line-spread analysis that produced the phantom report:

| Measure | Question it answers |
|---|---|
| FWHM, FWTM and moment-matched FWHM in x and y, against iterations | at what iteration count has resolution converged |
| Overshoot and negative lobes beside the line | does PSF modelling ring |
| Activity per unit length of line | is quantitation independent of the recipe |
| The above against frame duration (1b) | does the recipe hold at low counts |
| Decay-corrected line integral against time (1c, 1d) | is there low-count bias as activity decays |

Limits of the phantoms:

- In air, positrons leave the catheter and annihilate elsewhere, so 1c tests convergence and
  count dependence, not the O-15 kernel in tissue. That kernel comes from 1d.
- The water around the line is cold, so the phantoms cannot measure noise in warm tissue.
  Phase 2 does that.

Delivers: a kernel table by recipe and nuclide; the lowest counts per frame at which each
recipe holds; a shortlist of at most three recipes per nuclide.

### Phase 2. Human scans, sub-<e7x_subject> (3 to 5 days)

Phase 2 does not wait for 1d. Until 1d is done, the O-15 shortlist keeps at least one recipe
with PSF modelling and one without.

**2a. Short windows, shortlisted recipes plus production.**

| Scan | Windows | Purpose |
|---|---|---|
| CO | one frame of 120 to 300 s at blood-pool steady state | width and recovery of carotids and venous sinuses |
| HO, OO | 3 frames of 10 s at each of bolus arrival, peak and tail | does resolution hold across the bolus |
| FDG | frames over 0 to 120 s, and one late frame of 300 s | IDIF and tissue TAC |

Measured: vessel profile width and peak, against the phantom kernel; grey and white matter
means against the most-iterated recipe; the count-weighted mean of short frames against one
long frame over the same interval (a test of low-count bias that needs no reference); whether
motion correction still registers the sparse early frames.

**2b. Schedules, on the one or two recipes that survive 2a.**

| Schedule | e7 runs per scan |
|---|---|
| Contiguous: 3 s × 23, 5 s × 6, 10 s × 8, 30 s × 4 | 1 |
| Sliding: window 5 s, stride 1 s | 5 |
| Sliding: window 10 s, stride 1 s (production) | 10 |
| Sliding: window 20 s, stride 1 s | 20 |

Judged by IDIF peak height, peak time and area, and by scatter about a smooth fit in the tail.
The likely result is short windows through the bolus and longer contiguous frames after it.

**2c. Matrix for [15O].** Stay at 440 unless 1c, 1d or 2a show low-count bias in frames of
3 to 5 s. If they do, lengthen the bolus windows first. Reconstruct those frames at 220 only if
that fails, because a second matrix brings a second kernel.

**2d. Confirmation.** Full dynamic reconstruction of the chosen recipe and of production for
each tracer, then idif2026 forward PVC from end to end. The [15O] kernel for this step comes
from 1d.

Delivers: one recipe and one schedule per tracer, with its kernel, its lowest usable frame
duration, and the comparison with production.

## 5. Expectations to test

| # | Expectation | Tested in |
|---|---|---|
| E1 | Four iterations with PSF modelling is under-converged on small vessels | 1a, 2a |
| E2 | Without PSF modelling, 8 to 12 iterations give a more stationary and more Gaussian kernel than with it | 1a, 1b, 1c |
| E3 | For O-15, voxels of 0.8 mm add little resolution to a 6-mm kernel, but help sampling for PVC and locating vessels | 1c, 1d, 2c |
| E4 | Contiguous 3-s frames recover the bolus peak at least as well as 10-s windows sliding by 1 s | 2b |

## 6. Cost

Estimates until Phase 0 measures them. The test file records about 4300 s for ten runs of 29
frames at four iterations, five in parallel; that is roughly 35 min per run.

| Phase | e7 runs | Peak disk | Wall time |
|---|---|---|---|
| 0 | about 8 | 70 GB | half a day |
| 1a, 1b | 22 to 24 | 160 GB per batch | 1 to 2 days |
| 1c | 48 | 30 GB | half a day |
| 1d | 6 to 8 | small | a few hours |
| 2a | about 40 | 100 GB | 1 to 2 days |
| 2b | up to 36 per scan | 100 GB per scan | 1 to 2 days |
| 2d | 2 full dynamics per tracer | 200 GB | 1 day |

## 7. Open items

| Item | Owner | Due |
|---|---|---|
| Retrieve listmode of the water-filled O-15 phantom from archive | operator | about 2027-01-04 |
| Confirm that matrix 220 runs through BMC.js | Phase 0.6 | |
| Locate the line-spread analysis code and confirm it runs on the reconstruction host | Phase 0 | |
| Decide whether an arterial reference exists for sub-<e7x_subject> to compare IDIFs against | operator | before 2d |
