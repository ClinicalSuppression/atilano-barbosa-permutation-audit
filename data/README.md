# S5 derived HCP input

[Download s5-measures.csv](s5-measures.csv). This is the complete derived table used for the A6 random-label negative control, not the restricted participant dataset used in the original article. It contains 1,113 HCP subject keys and eight numeric measurements per key (8,904 values).

The table is distributed under the [WU-Minn HCP Open Access Data Use Terms](HCP-DATA-USE-TERMS.md), not the repository's Unlicense. Read and accept the terms before using the data for research.

| Column | Meaning | Unit |
|---|---|---|
| subject | HCP subject key | identifier |
| subcort_gm_icv | Total subcortical gray matter / estimated ICV | ratio |
| cort_wm_icv | Total cortical white matter / estimated ICV | ratio |
| thalamus_l_icv | Left thalamus / estimated ICV | ratio |
| caudate_l_icv | Left caudate / estimated ICV | ratio |
| caudate_r_icv | Right caudate / estimated ICV | ratio |
| choroid_l_icv | Left choroid plexus / estimated ICV | ratio |
| mean_thickness | Mean of both hemispheres' mean cortical thickness | mm |
| total_area | Sum of both hemispheres' cortical white surface area | mm² |

## Input provenance

- Source: HCP Young Adult S1200 release, Open Access FreeSurfer stats. The source stats-only ZIP used for A6 had SHA-256 cdd9eb06f1930872cebc6935ae732be38b649afa6d54a036c6b429ecd1453657. It is not redistributed here.
- Canonical input: one aseg.stats and two hemisphere aparc.stats files per subject, selected at subject/T1w/subject/stats/ (3,339 files).
- The original [normalizer](../a6-final-2026-12-27/input-prep/normalize-hcp-aparc.py) adds aliases for MeanThickness and WhiteSurfArea without changing source numeric text or units. It leaves all 1,113 aseg.stats files unchanged.
- The frozen [A6 parser](../a6-final-2026-12-27/suite/R/prep-s5.R) was run under R 3.6.3. The [independent source checker](../a6-final-2026-12-27/input-prep/check-cache.py) confirmed all 8,904 values, source units, eligible pools, and missingness.
- On 28 December 2026 the complete table was regenerated from the same source archive, with LF line endings. Its exact SHA-256 is:

    a8082678985f8d825705e77e9cd6f97ab4db1e09639735258d7e761568accc1a

This fingerprint matches s5_input_sha256 in the original [A6 run manifest](../a6-final-2026-12-27/suite/work/run-manifest.json). All eight pools contain 1,113 distinct subjects with nonmissing finite values. No group labels, exact age, family relationships, education, income or restricted variables are included. The public aggregate archive is unchanged.

See the [reproducibility guide](../REPRODUCIBILITY.md) for verification and rebuilding.
