# Permutation-Procedure Audit — Test Harnesses

Code for an independent audit of the permutation ANCOVA procedure (the R package **lmPerm**, function `aovp`) as used in Atilano-Barbosa & Barrios (2023), *Frontiers in Integrative Neuroscience* 17:1027382.

This repository currently contains **code only**: the test harnesses used to run the audit. Results, registrations, and documentation will be added at final distribution.

## Contents

- `benchmark/` — ideal-null benchmark harnesses: a JavaScript reconstruction of the procedure (`ideal-null.js`) and the same test against the compiled lmPerm package (`bench-lmperm.R`).
- `confirmatory/` — the chunked, resumable runner for the large-scale ideal-null simulation (`run-chunk.R`, driven by `run-stream2.sh`; `run-batch.R` is the earlier single-batch version; `timing-check.R` is a throughput probe).
- `correction-audit/` — simulation scripts testing each covariate/head-size correction in the paper's model, plus the aggregation script (`aggregate.R`) that pools chunk output.
- `data/` — the derived HCP measures table for the real-data test, under the HCP Open Access Data Use Terms (see the Data section below). Not covered by this repository's Unlicense.

## Requirements

- **R 3.6.3** with **lmPerm 2.1.0**. lmPerm is third-party software under its own licence and is not redistributed here. Download it from the CRAN archive:
  - https://cran.r-project.org/src/contrib/Archive/lmPerm/lmPerm_2.1.0.tar.gz
  - SHA-256: `c3b6382932a364ed15d7ea77af6ef2eb2a60c195675f0f8d25d86ddc1d8342eb`
- **Node.js** (only for `benchmark/ideal-null.js`).
- The original authors' analysis code is not included; it is theirs and is available in their own repository: https://github.com/Daniel-atilano/HCP_structural_analysis
- No HCP participant data is required by the simulation harnesses; they generate synthetic data. The real-data test uses the derived measures table under `data/` (see below). Absolute paths in the runner scripts are placeholders — set them to your own locations; paths are configurable.

## Data

`data/s5-measures.csv` is the per-subject measures table consumed by the S5 real-data arm of the secondary test suite: one row per subject, with a subject ID column and the 8 registered measures — six ICV-normalised volumes from `aseg.stats` (total subcortical grey matter, total cortical white matter, left thalamus, left caudate, right caudate, left choroid plexus), mean cortical thickness (mean of the two hemispheres' aparc thickness means), and total surface area (sum of the two hemispheres' aparc areas).

The table is derived data computed from the FreeSurfer stats files (`aseg.stats`, `lh.aparc.stats`, `rh.aparc.stats`) of the HCP Young Adult S1200 release. It is produced by the suite's own prep step, `prep-s5.R`, which writes exactly this table as its `measures.csv`; place it at the suite's `work/measures.csv` and the S5 arm runs from this repository alone. To regenerate it yourself: register at https://www.humanconnectome.org, accept the Open Access Data Use Terms, download the S1200 FreeSurfer stats (the approach used here was a stats-only sync from BALSA, restricted to `*/T1w/*/stats/*`), and run `prep-s5.R` over the stats tree.

As of this commit, `data/` contains the governing data-use terms; the generated table is added under those same terms.

Data were provided [in part] by the Human Connectome Project, WU-Minn Consortium (Principal Investigators: David Van Essen and Kamil Ugurbil; 1U54MH091657) funded by the 16 NIH Institutes and Centers that support the NIH Blueprint for Neuroscience Research; and by the McDonnell Center for Systems Neuroscience at Washington University.

## Licence

The code in this repository is released into the public domain under [The Unlicense](LICENSE). The contents of `data/` are an exception: they are derived from WU-Minn HCP Open Access data and are redistributed under the WU-Minn HCP Open Access Data Use Terms, reproduced in [`data/HCP-DATA-USE-TERMS.md`](data/HCP-DATA-USE-TERMS.md). The Unlicense does not apply to them, and using them for research requires registering with the Human Connectome Project and accepting those terms.
