<a id="readme-top"></a>
<div align="center">
  <a href="https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit">
    <img src="images/logo.png" alt="Logo" width="80" height="80">
  </a>

<h3 align="center">Atilano-Barbosa Permutation Audit</h3>

  <p align="center">
    Test harnesses for my independent audit of the permutation ANCOVA procedure used in Atilano-Barbosa &amp; Barrios (2023).
    <br />
    <a href="https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit"><strong>Explore the docs »</strong></a>
    <br />
    <br />
    <a href="https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/issues">Report Bug</a>
    ·
    <a href="https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/issues">Request Feature</a>
  </p>
</div>

[![Contributors][contributors-shield]][contributors-url]
[![Forks][forks-shield]][forks-url]
[![Stargazers][stars-shield]][stars-url]
[![Issues][issues-shield]][issues-url]
[![project_license][license-shield]][license-url]
[![HCP Terms][hcp-shield]][hcp-url]

<details>
  <summary>Table of Contents</summary>
  <ol>
    <li>
      <a href="#about-the-project">About The Project</a>
      <ul>
        <li><a href="#built-with">Built With</a></li>
      </ul>
    </li>
    <li>
      <a href="#getting-started">Getting Started</a>
      <ul>
        <li><a href="#prerequisites">Prerequisites</a></li>
        <li><a href="#installation">Installation</a></li>
      </ul>
    </li>
    <li><a href="#usage">Usage</a></li>
    <li><a href="#roadmap">Roadmap</a></li>
    <li><a href="#contributing">Contributing</a></li>
    <li><a href="#license">License</a></li>
    <li><a href="#contact">Contact</a></li>
    <li><a href="#acknowledgments">Acknowledgments</a></li>
  </ol>
</details>

## About The Project

This is the code for my independent audit of the permutation ANCOVA procedure (the R package **lmPerm**, function `aovp`) as used in Atilano-Barbosa & Barrios (2023), *Frontiers in Integrative Neuroscience* 17:1027382.

The completed A6 audit release is now available: **[read the critique](a6-final-2026-12-27/CRITIQUE.md)**, [read the final report](a6-final-2026-12-27/REPORT.md), or [download the reproducibility evidence](a6-final-2026-12-27/a6-evidence-public.zip). The [release index](a6-final-2026-12-27/README.md) links the source, independent checks and limitations. Start with the [reproducibility guide](REPRODUCIBILITY.md) to verify the evidence and reproduce the S5 input. The paper is a public working paper, not a journal-reviewed publication.

What is in here:

- `benchmark/` — ideal-null benchmark harnesses: a JavaScript reconstruction of the procedure (`ideal-null.js`) and the same test against the compiled lmPerm package (`bench-lmperm.R`).
- `confirmatory/` — the chunked, resumable runner for the large-scale ideal-null simulation (`run-chunk.R`, driven by `run-stream2.sh`; `run-batch.R` is the earlier single-batch version; `timing-check.R` is a throughput probe).
- `correction-audit/` — simulation scripts testing each covariate/head-size correction in the paper's model, plus the aggregation script (`aggregate.R`) that pools chunk output.
- `a6-final-2026-12-27/suite/`: the final A6 source (version 1.4.1), registered design, run manifest and original regression tests.
- `atilano-barbosa-permutation-audit/`: the older A3 source (version 1.2.0), retained for history; use the A6 release for the final results.
- [`data/`](data/README.md): exact S5 derived input, governed by the HCP Open Access Data Use Terms, not the repository Unlicense.

### Built With

* [![R][R-shield]][R-url]
* [![Node.js][Node.js-shield]][Node.js-url]
* [![PowerShell][PowerShell-shield]][PowerShell-url]

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Getting Started

### Prerequisites

* **R 3.6.3** with **lmPerm 2.1.0**. lmPerm is third-party software under its own licence and is not redistributed here. Download it from the CRAN archive:
  - https://cran.r-project.org/src/contrib/Archive/lmPerm/lmPerm_2.1.0.tar.gz
  - SHA-256: `c3b6382932a364ed15d7ea77af6ef2eb2a60c195675f0f8d25d86ddc1d8342eb`
* **Node.js** (only for `benchmark/ideal-null.js`).

No HCP participant data is required by the simulation harnesses; they generate synthetic data. The real-data test uses the published derived measures table under `data/` (see below). Absolute paths in the runner scripts are placeholders, so set them to your own locations; paths are configurable.

The original authors' analysis code is not included. It is theirs, and it is available in their own repository: https://github.com/Daniel-atilano/HCP_structural_analysis

### Installation

1. Clone the repo
   ```sh
   git clone https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit.git
   ```
2. Install lmPerm 2.1.0 from the CRAN archive link above.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Usage

Each arm of the audit has its own harness:

- Run the ideal-null benchmark either as the JavaScript reconstruction in `benchmark/ideal-null.js` (Node.js) or against the compiled lmPerm package with `benchmark/bench-lmperm.R` (R).
- Run the large-scale confirmatory simulation with the chunked runner in `confirmatory/` (`run-chunk.R`, driven by `run-stream2.sh`). The runner saves per chunk, so an interrupted run can resume instead of starting over.
- Run the correction tests with the scripts in `correction-audit/`, then pool the chunk output with `correction-audit/aggregate.R`.

### Data

`data/s5-measures.csv` is the per-subject measures table consumed by the S5 real-data arm of the secondary test suite: one row per subject, with a subject ID column and the 8 registered measures — six ICV-normalised volumes from `aseg.stats` (total subcortical grey matter, total cortical white matter, left thalamus, left caudate, right caudate, left choroid plexus), mean cortical thickness (mean of the two hemispheres' aparc thickness means), and total surface area (sum of the two hemispheres' aparc areas).

The table was computed from the three canonical FreeSurfer stats files for each of 1,113 HCP Young Adult S1200 subjects. On 28 December 2026 I recovered the exact input by rerunning the frozen A6 preparation script with the original normalization step. All eight pools contain 1,113 measurements, and the SHA-256 of the published CSV matches the completed run manifest byte for byte. An independent source check agreed with all 8,904 measurement values and units.

- [Download the derived table](data/s5-measures.csv)
- [Data dictionary, provenance and checksum](data/README.md)
- [HCP Open Access Data Use Terms](data/HCP-DATA-USE-TERMS.md)

The aggregate-only evidence ZIP remains unchanged. The raw HCP archive and restricted demographic or family data are not included. The final A6 launcher intentionally regenerates its private cache from canonical stats for a fresh production run; the published table is sufficient for direct S5 chunk replay with the frozen R functions. See the [reproducibility guide](REPRODUCIBILITY.md) for both paths and the outstanding limitations.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Roadmap

- [x] Test harnesses for the benchmark, confirmatory, and correction-audit arms
- [x] A6 results, versioned design, and working critique published

See the [open issues](https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/issues) for a full list of proposed features (and known issues).

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Contributing

Contributions are what make the open source community such an amazing place to learn, inspire, and create. Any contributions you make are **greatly appreciated**.

If you have a suggestion that would make this better, please fork the repo and create a pull request. You can also simply open an issue with the tag "enhancement".
Don't forget to give the project a star! Thanks again!

1. Fork the Project
2. Create your Feature Branch (`git checkout -b feature/AmazingFeature`)
3. Commit your Changes (`git commit -m 'Add some AmazingFeature'`)
4. Push to the Branch (`git push origin feature/AmazingFeature`)
5. Open a Pull Request

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## License

The code in this repository is distributed under the Unlicense. See `LICENSE` for more information.

Data and materials derived from the Human Connectome Project are NOT covered by the Unlicense. They are governed by the WU-Minn HCP Open Access Data Use Terms, included in this repository at `data/HCP-DATA-USE-TERMS.md`. Using them for research requires registering with the Human Connectome Project and accepting those terms.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Contact

Chris Miller - chrispm84@gmail.com

Project Link: [https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit](https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit)

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Acknowledgments

* Data were provided [in part] by the Human Connectome Project, WU-Minn Consortium (Principal Investigators: David Van Essen and Kamil Ugurbil; 1U54MH091657) funded by the 16 NIH Institutes and Centers that support the NIH Blueprint for Neuroscience Research; and by the McDonnell Center for Systems Neuroscience at Washington University.
* [Best-README-Template](https://github.com/othneildrew/Best-README-Template)

<p align="right">(<a href="#readme-top">back to top</a>)</p>

[contributors-shield]: https://img.shields.io/github/contributors/ClinicalSuppression/atilano-barbosa-permutation-audit.svg?style=for-the-badge
[contributors-url]: https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/graphs/contributors
[forks-shield]: https://img.shields.io/github/forks/ClinicalSuppression/atilano-barbosa-permutation-audit.svg?style=for-the-badge
[forks-url]: https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/network/members
[stars-shield]: https://img.shields.io/github/stars/ClinicalSuppression/atilano-barbosa-permutation-audit.svg?style=for-the-badge
[stars-url]: https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/stargazers
[issues-shield]: https://img.shields.io/github/issues/ClinicalSuppression/atilano-barbosa-permutation-audit.svg?style=for-the-badge
[issues-url]: https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/issues
[license-shield]: https://img.shields.io/github/license/ClinicalSuppression/atilano-barbosa-permutation-audit.svg?style=for-the-badge
[license-url]: https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/blob/main/LICENSE
[hcp-shield]: https://img.shields.io/badge/HCP%20Terms-Data%20Use%20Terms-blue?style=for-the-badge
[hcp-url]: https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/blob/main/data/HCP-DATA-USE-TERMS.md
[R-shield]: https://img.shields.io/badge/R-276DC3?style=for-the-badge&logo=r&logoColor=white
[R-url]: https://www.r-project.org/
[Node.js-shield]: https://img.shields.io/badge/Node.js-339933?style=for-the-badge&logo=node.js&logoColor=white
[Node.js-url]: https://nodejs.org/
[PowerShell-shield]: https://img.shields.io/badge/PowerShell-5391FE?style=for-the-badge&logo=powershell&logoColor=white
[PowerShell-url]: https://learn.microsoft.com/powershell/
