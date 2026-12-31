---
title: "Spec: e7 reconstruction-parameter exploration for IDIFs and TACs"
description: >
  Requirements for the campaign that chooses OSEM iterations, PSF modelling, matrix and frame
  schedules for dynamic CO, OO, HO and FDG reconstructions on the Biograph Vision 600: scope,
  data handling, the parameter space, measurements, decision rules, provenance and deliverables.
keywords: [e7, JSRecon12, BrainMoCo, OSEM, PSF, TOF, IDIF, TAC, partial volume, phantom, RFC 2119]
code_keywords: [E7Recon, E7ReconSpec, BrainMoCo2, BrainMoCoParams2, BrainMoCoBuilder]
status: draft
completion: spec-only
spec_type: implementation
---

# Spec: e7 reconstruction-parameter exploration for IDIFs and TACs

Identifier: SPEC-E7X. Written 2026-12-27. Status: draft.

The key words MUST, MUST NOT, REQUIRED, SHALL, SHALL NOT, SHOULD, SHOULD NOT, RECOMMENDED, MAY
and OPTIONAL in this document are to be interpreted as described in RFC 2119.

The order of work, the sweeps and their cost are in
[PLAN_e7_recon_exploration.md](PLAN_e7_recon_exploration.md). This document states what the
campaign must satisfy. A completed acceptance criterion is marked ✅.

## 1. Terms

| Term | Meaning |
|---|---|
| Recipe | The algorithm settings of one reconstruction: iterations, subsets, PSF modelling, TOF, matrix, zoom, post-filter, scatter scaling, attenuation correction. |
| Schedule | The framing of one reconstruction: starts and frame durations, contiguous or sliding. |
| Production recipe | OP-OSEM, 4 iterations, 5 subsets, PSF on, TOF on, matrix 440, zoom 2, no post-filter, absolute scatter, attenuation corrected: the defaults of `E7ReconSpec`. |
| Arm | One recipe with one schedule on one listmode. |
| Run | One invocation of e7 for one arm and one start. |
| Kernel | The effective point-spread function of a recipe for a nuclide, summarised by NEMA FWHM, FWTM and moment-matched FWHM in x and y. |
| Converged | The moment-matched FWHM changes by less than 0.1 mm between successive iteration counts of the sweep. |
| Low-count bias | A change in a quantity that should be constant, such as decay-corrected line activity, as counts per frame fall. |

## 2. Scope

- **S-1.** The campaign MUST cover [15O]CO, [15O]O2, [15O]H2O and [18F]FDG on the Biograph
  Vision 600 with e7 tools, JSRecon12 and BMC as driven by `mlsiemens.E7Recon`.
- **S-2.** Human data MUST be limited to subject `sub-<e7x_subject>`, and to its last four listmode
  acquisitions: the CO, OO and HO of the second TriplePack and the FDG acquisition.
  `<e7x_subject>` stands for the subject's number, which is kept in the site configuration
  (`mlsiemens.SiteConfig`, key `e7x_subject`) and not in tracked files (D-3).
- **S-3.** The first TriplePack of `sub-<e7x_subject>` MUST NOT be reconstructed for this campaign.
- **S-4.** Phantom data MUST include the [18F]FDG line source in tap water and the [15O]water
  line source in air. The water-filled [15O]water line source MUST be included once its
  listmode is retrieved.
- **S-5.** Extending the campaign to other subjects is out of scope and REQUIRES an amendment
  to this document.

## 3. Data handling and privacy

- **D-1.** Listmode, calibration and CT files under `rawdata/` MUST NOT be modified, moved or
  deleted. Runs MUST work on copies under `sourcedata/`.
- **D-2.** Automated agents MUST NOT open or parse human listmode or DICOM headers. Listing
  file names and sizes is permitted.
- **D-3.** Tracked files, commit messages and pull requests MUST NOT contain patient names,
  initials, record numbers, birth dates, or the dates or clock times of patient sessions.
  Human sessions MUST be referred to by tracer and acquisition order. Times MUST be given in
  seconds from the start of listmode.
- **D-4.** Reconstructed images, NIfTI products and working folders MUST NOT be committed.
- **D-5.** Working copies of listmode SHOULD be removed with `E7Recon.clean()` after each batch.
  Free space on the data drive MUST stay above 200 GB.

## 4. Preconditions

- **P-1.** `E7Recon.m`, `E7ReconSpec.m` and `Test_E7Recon.m` MUST be committed before any arm
  whose results are reported, and `Test_E7Recon` MUST pass.
- **P-2.** Each dataset MUST have a listmode folder in the layout
  `<home>/<project>/sourcedata/sub-*/ses-*/lm*` with its listmode, calibration and CT.
- **P-3.** Before any sweep, one static run at the production recipe MUST succeed on each
  dataset, with attenuation and scatter corrections recorded as applied.
- **P-4.** Before phantom results are used, motion correction MUST be shown to leave the line
  source within one voxel of its position in the console reconstruction. If it does not, phantom
  arms MUST be reconstructed without motion correction, and the report MUST say so.
- **P-5.** Before any arm at matrix 220 is planned, one run at matrix 220 MUST succeed. If it
  fails, matrix 220 is unavailable, and requirements M-4 and R-6 MUST be met by rebinning
  440 images, reported as such.

## 5. Parameter space

- **M-1.** Arms MUST be specified as `E7ReconSpec` objects, and variants MUST be made with
  `E7ReconSpec.sweep()`, so that every departure from the production recipe appears in the tag.
- **M-2.** The iteration sweep MUST include 2, 4, 8, 12, 16 and 24 on phantoms. Human arms MAY
  use the subset that phantom results justify.
- **M-3.** PSF modelling MUST be swept on and off wherever iterations are swept.
- **M-4.** Matrix MUST be swept over 440 and 220 for [15O] phantoms. For [18F] it SHOULD be
  swept at iterations 4, 8 and 16.
- **M-5.** TOF MUST be on, subsets MUST be 5, zoom MUST be 2 and attenuation correction MUST be
  on in every arm that is compared with another.
- **M-6.** Scatter scaling MUST be absolute. One spot check of relative scaling on a bolus-peak
  frame MAY be run and, if run, MUST be reported separately.
- **M-7.** Post-filters MUST NOT be swept in e7. Smoothing, where wanted, MUST be applied
  offline to unfiltered images.
- **M-8.** The production recipe MUST be an arm in every sweep, as the reference.
- **M-9.** Schedules compared in the human phase MUST include contiguous frames of
  3 s × 23, 5 s × 6, 10 s × 8, 30 s × 4, and windows of 10 s sliding by 1 s. Windows of 5 s and
  20 s sliding by 1 s SHOULD be included.

## 6. Measurements

### 6.1 Phantoms

- **Q-1.** For every phantom arm, NEMA FWHM, FWTM and moment-matched FWHM MUST be reported in
  x and y, with the method and truncation radius of the existing phantom report
  (R_trunc = 12 mm; baseline from 10 to 15 mm).
- **Q-2.** For every phantom arm, activity per unit length of the line MUST be reported.
- **Q-3.** For arms with PSF modelling, overshoot and the depth of any negative lobe beside the
  line MUST be reported as fractions of the peak.
- **Q-4.** Q-1 and Q-2 MUST be reported against frame duration for [18F] over frames of
  3, 5, 10, 30 and 60 s.
- **Q-5.** For [15O] phantoms, the decay-corrected line integral MUST be reported against time
  over the whole acquisition.
- **Q-6.** Results from the phantom in air MUST NOT be used as the [15O] kernel in tissue.

### 6.2 Human scans

- **Q-7.** Vessel profile width and peak MUST be reported per arm on the CO scan at blood-pool
  steady state.
- **Q-8.** For HO and OO, Q-7 MUST be reported at bolus arrival, peak and tail.
- **Q-9.** Grey-matter and white-matter means MUST be reported per arm and frame duration,
  relative to the most-iterated arm.
- **Q-10.** For each recipe carried to schedule comparison, the count-weighted mean of short
  frames MUST be compared with one long frame over the same interval, by region.
- **Q-11.** For each schedule, IDIF peak height, peak time and area under the curve MUST be
  reported, with the scatter of the tail about a smooth fit.
- **Q-12.** Frames in which motion correction failed or visibly misregistered MUST be listed
  per arm.

## 7. Decision rules

- **R-1.** A recipe is eligible only if it is converged (§1) for its nuclide at its matrix.
- **R-2.** A recipe is eligible only if its moment-matched FWHM over frames of 3 to 60 s stays
  within 0.3 mm of its value in the 300-s frame, and its line activity stays within 5 %.
- **R-3.** Among eligible recipes, the one with the fewest iterations SHOULD be chosen.
- **R-4.** Where a recipe with PSF modelling and one without are both eligible, the one without
  SHOULD be chosen, unless its kernel is wider by more than 1 mm.
- **R-5.** One recipe MUST be chosen per tracer and used for every frame of that tracer's scan.
  Recipes MUST NOT vary between frames of one scan.
- **R-6.** Matrix 440 MUST be kept for every tracer unless Q-5 or Q-10 show low-count bias above
  5 % in frames of 3 to 5 s. In that case longer bolus windows MUST be tried before matrix 220.
- **R-7.** The [15O] recipe MUST NOT be declared final before the water-filled phantom has been
  measured. Until then at least one [15O] recipe with PSF modelling and one without MUST be
  carried.
- **R-8.** The thresholds of §1, R-2, R-4 and R-6 are provisional. They MAY be changed after
  Phase 1, by amendment to this document made before the human results are examined.

## 8. Provenance and reproducibility

- **V-1.** For every run the report table of `E7Recon.run()` MUST be kept: tag, start,
  LMFrames, status, elapsed time and message.
- **V-2.** For every arm the commit hash of mlsiemens and the versions of e7, JSRecon12 and BMC
  MUST be recorded.
- **V-3.** A failed or empty run MUST be reported as such. It MUST NOT be silently rerun under
  the same tag with different settings.
- **V-4.** Two arms MUST NOT share a working folder or a product name.
- **V-5.** Measurements MUST be computed by code independent of the reconstruction code.

## 9. Deliverables

- **L-1.** A kernel table: recipe × nuclide × matrix, with the quantities of Q-1 to Q-3.
- **L-2.** For each tracer, the chosen recipe and schedule, the shortest frame at which R-2
  holds, and the comparison with the production recipe.
- **L-3.** The kernel of each chosen recipe, in the form idif2026 forward PVC consumes.
- **L-4.** A written report of the campaign, with the tables of V-1 and the expectations E1 to
  E4 of the plan each marked confirmed, refuted or undecided.
- **L-5.** Full dynamic reconstructions of the four human scans with the chosen recipes and
  schedules, and with the production recipe.

## 10. Acceptance criteria

| # | Criterion | Requirements | Status |
|---|---|---|---|
| AC-1 | Campaign code committed; unit tests pass | P-1 | |
| AC-2 | Six datasets have listmode folders; smoke runs succeed with corrections applied | P-2, P-3 | |
| AC-3 | Motion correction and matrix 220 checked on phantoms | P-4, P-5 | |
| AC-4 | [18F] phantom: iteration, PSF and matrix sweeps measured | M-2 to M-4, Q-1 to Q-4 | |
| AC-5 | [15O] phantom in air: sweeps measured | M-2 to M-4, Q-1 to Q-3, Q-5 | |
| AC-6 | [15O] phantom in water: shortlist measured | S-4, Q-1 to Q-3, Q-5, R-7 | |
| AC-7 | Human short-window sweeps measured for four scans | Q-7 to Q-10, Q-12 | |
| AC-8 | Schedules compared | M-9, Q-11 | |
| AC-9 | One recipe and schedule chosen per tracer by the decision rules | R-1 to R-7 | |
| AC-10 | Deliverables L-1 to L-5 produced | §9 | |
| AC-11 | No tracked file carries patient identifiers or session dates | D-2 to D-4 | |

## 11. Open questions

1. Is there an arterial reference for `sub-<e7x_subject>` against which IDIFs can be compared?
2. Where does the line-spread analysis code live, and does it run on the reconstruction host?
3. Does BMC.js accept matrix 220 (P-5)?
4. What is the duration of the FDG listmode, which is small at 4.0 GB?
