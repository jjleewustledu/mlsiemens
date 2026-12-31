**Seat:** primary · **Branch:** docs/e7-recon-exploration

# Handoff: e7 reconstruction exploration, paused in Phase 0

## Objective

Carry out the campaign of `specs/PLAN_e7_recon_exploration.md` under
`specs/SPEC_e7_recon_exploration.md` (SPEC-E7X): choose OSEM iterations, PSF modelling, matrix
and frame schedules for dynamic CO, OO, HO and FDG reconstructions, for IDIFs, TACs and forward
PVC. The operator's standing instruction is to proceed through all phases and stop only for
problems that cannot be reconciled with the plan and spec.

## State of play

Reconstructions are **paused by the operator**. Resume only on their word.

**Done and committed** (branch `docs/e7-recon-exploration`, off `master`, not pushed, no PR):

| Commit | Content |
|---|---|
| `49c9161` | plan and RFC 2119 spec |
| `3e6eec9` | `E7Recon`, `E7ReconSpec`, `Test_E7Recon` |
| `ee0300b` | head-first / feet-first orientation fix, legacy switch, sidecar records |
| `c7c61f9` | campaign tools `bin/e7x_run.m`, `bin/e7x_datasets.m`, `bin/e7x_lsf.py` |

Unit tests: 29 pass (`Test_E7Interfile`, `Test_E7Recon`), MATLAB R2026b.

**Staged on the reconstruction host** (`D:\CCIR_01211\sourcedata`, resolved by `e7x_datasets`):

| Key | Listmode folder | CT in `CT/` |
|---|---|---|
| `o15air` | `sub-phantomO15air/ses-*/lm` | AC CT, series 2, 500 mm |
| `fdgwater` | `sub-phantomFDGwater/ses-*/lm` | AC CT, series 3, 500 mm (series 2 is a topogram in that session) |
| `co`, `oo`, `ho` | `sub-<e7x_subject>/ses-*/lm-co2`, `lm-oo2`, `lm-ho2` | AC CT, series 2, 500 mm (restaged; was brain CT) |
| `fdg` | `sub-<e7x_subject>/ses-*/lm-fdg` | AC CT, series 2, 500 mm (restaged) |

The operator also placed AC CT and brain CT DICOMs beside the listmode in `rawdata`, as folders
`2` and `3` under each `PET_Raw_Data_0602`.

**Smoke runs** (production recipe, one static frame; logs in
`D:\CCIR_01211\derivatives\e7x\logs`, run tables in `derivatives\e7x\e7x_runs_<key>.csv`):

| Key | Result | Note |
|---|---|---|
| `o15air` | ok, 21 min | valid; line within one console voxel of console position; activity within 3 % |
| `fdgwater` | ok, 24 min | valid CT; not yet measured |
| `co`, `oo`, `ho` | ok, 32, 46 and 23 min | **stale**: made with the 300-mm brain CT and before the orientation fix; redo |
| `fdg` | no_output at 5 min | e7 inventory found calibration and CT but no listmode, every header field NULL |
| `o15air` at matrix 220 | no_output at 27 min | stopped at the BMCRecon batch step; SPEC-E7X P-5 not met |

Scripts used and prepared are in `D:\CCIR_01211\derivatives\e7x\scripts` (`e7x_init.m`,
`p0_smoke.m`, `p1a_fdgwater.m`, `p1c_o15air.m`). Launch MATLAB with
`matlab -batch "addpath('D:\CCIR_01211\derivatives\e7x\scripts'); p0_smoke('co')"`; do not put
double quotes inside the `-batch` string from Git Bash.

## Next concrete action

When the operator says resume:

1. Check that no MATLAB, cscript or e7 process is still running (none were at handoff).
2. Delete the stale working folders and products of the human smoke runs
   (`lm-<x>-static0*`, `pet-<x>-static0`, and the `*static*` files in `pet/`) for `co`, `oo`,
   `ho`, `fdg`.
3. Rerun the four human smoke runs on the AC CT, **started one minute apart**, to test whether
   the `fdg` failure was a start-up collision in JSRecon12's inventory.
4. Rebuild one head-first product with the new code and confirm against the console image that
   it is now Left-Anterior-Superior (the fix is unit-tested but not yet run on real images).
5. Run the CT comparison (below), then Phase 1.

## Decisions and rulings this session, not yet in the plan or spec

- **AC CT is the CT for attenuation** (operator): it has the 500-mm field of view that contains
  the bed. e7 receives two mu-maps, with and without the bed, so a 300-mm brain CT leaves the
  bed out of the correction. Earlier production runs followed the brain CT.
- **Compare AC CT with brain CT** (operator: "comparing them is worthwhile"; the error from
  excluding the bed "may be substantially greater" for [15O] "because of scattering cross
  sections"). Proposed, not yet approved in detail: one production-recipe static frame per
  dataset with the brain CT in a sibling listmode folder (for example `lm-co2-ctbrain`);
  measure total activity, scatter fraction, and for the head the posterior-to-anterior ratio.
- **Orientation.** e7 writes gantry-fixed axes: head-first supine arrays run Left, Posterior,
  Inferior; feet-first run Right, Posterior, Superior. Products were right for feet-first and
  rotated 180 degrees about the anterior-posterior axis for head-first. Default is now correct
  for both; `BrainMoCo2.legacy_flip(true)` or `MLSIEMENS_LEGACY_FLIP=1` reproduces the old
  products. The operator asked for exactly this default and switch.
- **sub-<e7x_subject> was feet-first in its first TriplePack and head-first in its second.** The CO and
  HO scans of this campaign are head-first; OO and FDG are unchecked.
- **Sidecars** are already built from the e7 headers by `E7Interfile` (not the
  `vision_zeros` template). The operator's request for a separate repair session was dropped
  after that was shown; the two gaps (attenuation, flips) were fixed here in `ee0300b`.
- **Water-filled O-15 phantom listmode** is due from the archive about 2027-01-04; it becomes
  Phase 1d and the key `o15water`. Phase 2 does not wait for it.
- **Phase 1c is 48 runs** (24 recipes, each static and dynamic). The O-15 phantom listmode is
  about 905 s long, not 360 s.
- **Line-spread measurements** come from `bin/e7x_lsf.py`, written this session because the
  original report code was not found on this host. It reproduces the report on the water-filled
  O-15 console image. For the FDG phantom the x moment is inflated by reservoir scatter; use y
  and the NEMA widths. Console 440 images of the FDG phantom give FWHM 3.6/3.3 mm against
  5.0/4.8 mm at 220.
- **Privacy handling used throughout:** agents list names and sizes and read image voxels, but do
  not open human listmode or DICOM headers; human sessions are named by tracer; output that
  could carry header text goes to log files and is scrubbed before it is read.

## Open questions and risks

- **Matrix 220 fails in BMC.js** (no images). Either diagnose it or use the spec's fallback,
  rebinning 440 images, for requirements M-4 and R-6.
- **The human FDG listmode was not recognised by e7's inventory.** Unexplained. Its size is
  4.0 GB, small for FDG, and its duration is unconfirmed.
- **The O-15 "in air" phantom's mu-map shows no 70-mm cylinder**, only an object about 12 mm
  across at the line. Asked of the operator; unanswered.
- **HO starts about 46 min after its CT** (CO 10 min, OO 26 min, FDG 3 min; phantoms 43 s).
  Check the HO image against its mu-map for misalignment.
- **e7 records no attenuation correction in BMC image headers.** The new `attenuation` sidecar
  record is the evidence; confirm it reads `BedInView: true` for AC CT runs.
- **Existing head-first products across the archive are rotated.** Downstream code that
  compensates would over-correct on new products. The operator has not yet said how to handle
  the archive.
- **Each run needs about twice its listmode in disk** plus sinograms; the FDG phantom is about
  65 GB per run. D: had 1.2 TB free at handoff. Use `clean_batches=true`.
- **`specs/spec_config.yaml` does not exist**, so the specs lookup generator cannot run here.
- Untracked and left alone: `src/+mlsiemens/JSRecon.m`,
  `test/+mlsiemens_unittest/Test_JSReconBuilder_Win_20260111.m` (the latter holds session
  folder names with dates).

## Artifacts and links

None published.

## Transcript

`C:\Users\jjlee\.claude\projects\C--Users-jjlee-MATLAB-Drive-mlsiemens\94fbb8bc-49ee-4724-bbc1-0d6f2d77ad34.jsonl`
(ephemeral; the fallback source of truth).
