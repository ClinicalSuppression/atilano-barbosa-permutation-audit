# Permutation-Procedure Audit — Test Harnesses

Code for an independent audit of the permutation ANCOVA procedure (the R package **lmPerm**, function `aovp`) as used in Atilano-Barbosa & Barrios (2023), *Frontiers in Integrative Neuroscience* 17:1027382.

This repository currently contains **code only**: the test harnesses used to run the audit. Results, registrations, and documentation will be added at final distribution.

## Contents

- `benchmark/` — ideal-null benchmark harnesses: a JavaScript reconstruction of the procedure (`ideal-null.js`) and the same test against the compiled lmPerm package (`bench-lmperm.R`).
- `confirmatory/` — the chunked, resumable runner for the large-scale ideal-null simulation (`run-chunk.R`, driven by `run-stream2.sh`; `run-batch.R` is the earlier single-batch version; `timing-check.R` is a throughput probe).
- `correction-audit/` — simulation scripts testing each covariate/head-size correction in the paper's model, plus the aggregation script (`aggregate.R`) that pools chunk output.

## Requirements

- **R 3.6.3** with **lmPerm 2.1.0**. lmPerm is third-party software under its own licence and is not redistributed here. Download it from the CRAN archive:
  - https://cran.r-project.org/src/contrib/Archive/lmPerm/lmPerm_2.1.0.tar.gz
  - SHA-256: `c3b6382932a364ed15d7ea77af6ef2eb2a60c195675f0f8d25d86ddc1d8342eb`
- **Node.js** (only for `benchmark/ideal-null.js`).
- The original authors' analysis code is not included; it is theirs and is available in their own repository: https://github.com/Daniel-atilano/HCP_structural_analysis
- No HCP participant data is included or required by the simulation harnesses; they generate synthetic data. Absolute paths in the runner scripts are placeholders — set them to your own locations; paths are configurable.

## Licence

Everything in this repository is released into the public domain under [The Unlicense](LICENSE).
