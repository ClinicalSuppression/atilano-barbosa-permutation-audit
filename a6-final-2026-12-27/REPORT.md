# Final A6 audit report (27 December 2026)

This report records the completed secondary simulation suite for the published study [Atilano-Barbosa & Barrios (2023)](https://doi.org/10.3389/fnint.2023.1027382). The [working paper](CRITIQUE.md) connects each experiment to the original analysis. The evidence supports reconsidering the calibration of the published tests and recomputing raw and adjusted p-values. It does not identify which, if any, of the original findings would change, or establish the cause of any group differences.

## Completed work

- Version 1.4.1, design amendment A6; recorded R 3.6.3, lmPerm 2.1.0. Run ID: a2880c9fdb454851af783069f4682fca.
- 19 arms, 460 completed chunk receipts, 2,260,000 planned outer replicate positions, and 56 pooled groups. Within a position, several outcomes or paired procedures may be evaluated, so these counts are not all independent tests.
- Original checkpoint verified against all 956 listed member hashes and sizes. R validation checked all 460 chunks; direct independent Python aggregation and R summaries agree on counts, denominators and the available paired intervals. Recalculation covered 310 rates and Wilson intervals, 18 paired contrasts and integer cutoffs; no numerical correction was needed to the four manuscript tables.
- A same-seed Windows replay of one 10,000-replicate S2 chunk matched 25 identity/tally fields. This is not an independent rerun of all 2.26 million positions.

## Main findings

| Experiment | Observed result | Interpretation |
|---|---|---|
| M1, ideal null | Default historical 7.660% vs independent plus-one 4.996% at nominal 5%; difference +2.664 percentage points, conservative paired 95% interval 2.458–2.869 | Excess rejection in the reconstructed historical procedure even without nuisance covariates |
| M1, stricter test | Default .883% vs independent .090% at nominal .1%; tighter Ca=.001 historical .865% | Extreme p-values warrant recalculation; a tighter stopping setting does not remove the discrepancy |
| S1, variance and clustering | Smaller group with larger variance 17.046%; reversed imbalance 2.343%; clustered null 13.704%; conditional-null covariate case 7.869% | Calibration is sensitive to design; direction is not uniformly inflationary |
| S2, scale | 7.750%, 7.774%, 7.781%, 7.790% across four scales | No demonstrated scale effect in this design |
| S3, planted signals | Historical 56.519%, 92.142%, 99.950%; F reference 54.355%, 93.099%, 99.986% | Different null calibration prevents simple claims of superior power |
| S4, Holm families | All-null family-wise rejection 18.40–34.59% vs independent 1.93–3.79% | The historical inputs undermine nominal 5% family-wise control even with Holm correction |
| S5, real-measure random assignment | Across eight outcomes historical .05 rates 5.6943–7.8582%; paired excess 0.679–2.922 percentage points | The excess also occurs on distributions of observed morphological measurements with random labels |

The separate earlier primary million-run totals (76,707 at .05, 9,105 at .001, 7,568 zeros) are reported historical values; the primary execution ledger has not been independently recovered. These are not a substitute for the verified secondary results.

## Public evidence

- [Critique](CRITIQUE.md), [verification notes](verification-notes.md), [aggregate JSON](independent-aggregate.json), [R cross-check](R-independent-aggregate.csv), and [same-seed replay tally](independent-s2x1-c0001-replay.csv).
- [Public evidence ZIP](a6-evidence-public.zip), [public member manifest](public-evidence-manifest.json), [source and versioned design](suite/), [R verification](verify-aggregate.R), and [R replay script](independent-replay.R).
- The original private checkpoint had SHA-256 `dabde5a4ed2763dc1d039bae45e54b05c92944fd1842cc30d0c1fcdb8a93ec54`. The public ZIP preserves 948 of its 957 members byte-for-byte. Nine members have documented public-release redactions: two machine-local configuration paths and seven documentation, comment or diagnostic-message wording changes. No statistical computations, settings, seeds, eligibility rules, tallies or receipts were changed. The original checkpoint.json is preserved unchanged and records the original member hashes. The separate public manifest records the new public ZIP/member hashes. This package is for verification and reproduction documentation, not a resumable checkpoint. All 460 CSVs and all 460 receipts remain byte-identical. No participant-level input or restricted demographic/family data is inside the aggregate ZIP. On 28 December 2026 the exact derived S5 input was released separately under the HCP Open Access Data Use Terms; see the [data provenance and checksum](../data/README.md). No restricted data was added.
- The S5 input-pool identities and extraction provenance were subsequently verified against the exact manifest fingerprint and canonical source (28 December 2026). The complete chronology of A6 amendments/approval and the earlier million-run ledger remain to be confirmed before journal submission. The original observational study itself was not replicated.

## Acknowledgment

Data were provided [in part] by the Human Connectome Project, WU-Minn Consortium (Principal Investigators: David Van Essen and Kamil Ugurbil; 1U54MH091657) funded by the 16 NIH Institutes and Centers that support the NIH Blueprint for Neuroscience Research; and by the McDonnell Center for Systems Neuroscience at Washington University.

## Review status

The separate aggregate calculations are not journal peer review. The public working paper is not a submitted or accepted article.
