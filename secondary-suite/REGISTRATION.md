# Registration — HCP confirmatory SECONDARY suite (PC edition)

Frozen: 2026-12-23 (America/Chicago), before any secondary-suite replicate was run.
Written before the implementation, per the primary registration's "Secondary (after
primary, separately registered)" clause in
`permutation-test/confirmatory/REGISTRATION.md`. I approved running this suite
on my PC on 2026-12-23, as a self-installing PowerShell 7 package.

## Question

The primary run established that the published procedure (lmPerm 2.1.0 `aovp`,
perm="Prob", defaults maxIter=5000, Ca=0.1, nCycle=1000) is miscalibrated under an
ideal null (7.6707% at nominal .05; 0.9105% at nominal .001; 7,568 literal zeros in
1,000,000 replicates). This suite asks how that miscalibration behaves under the
conditions of the actual Atilano-Barbosa & Barrios (2023) analysis: unequal group
variances, the paper's full covariate set, related participants treated as
independent, responses on very different scales, real planted effects, families of
correlated tests corrected with Holm (this arm is correction-audit T5(b), registered
once here and cited in both places), and real FreeSurfer measurements under random
group splits.

## Common design

- Environment: R 3.6.3 + lmPerm 2.1.0 (CRAN archive tarball, sha256
  c3b6382932a364ed15d7ea77af6ef2eb2a60c195675f0f8d25d86ddc1d8342eb), compiled on
  my PC by Setup.ps1. Before any suite replicate runs, Setup.ps1 must pass a
  smoke test: the ideal-null benchmark, seeds 991001..992000 (1,000 replicates,
  aovp defaults only), must reproduce EXACTLY the reference counts generated on
  the reference VM with the identical script ([813-style tally] stored in
  `reference/bench-1000-counts.txt`). If the smoke test does not match exactly,
  the suite does not run — a platform whose compiled package disagrees with the
  reference on 1,000 seeded replicates is not the registered environment.
- N = 391, group sizes 56 (group A) / 335 (group B), unless stated otherwise.
- Seeding: replicate r (1-based, within an arm) uses `set.seed(seed0 + r)`, the
  primary run's scheme. seed0 per arm is frozen in the table below.
- Chunking: chunks write one CSV each on completion; a driver skips chunks whose
  CSV already exists, so any interruption loses at most one chunk per worker.
  No early stopping based on results. Every arm is reported, including failures.
- Methods (S1–S3, on the SAME generated dataset, paired):
  1. aovp defaults: maxIter=5000, Ca=0.1, nCycle=1000 (the published procedure)
  2. aovp with Ca=0.001 (the tolerance the paper's methods describe)
  3. Parametric reference (partial-F for `y ~ group`; group-coefficient p for the
     covariate model in S1c), same data.
  The group-term permutation p is row 2 of `fit$perm$P` (intercept is row 1; the
  group term is the first term in every formula used here — verified by probe on
  the VM build, 2026-12-23).
- Recorded per chunk (S1–S3): counts below p < .05, p < .001, p < .05/51,
  p < .05/68, and literal zeros, per method; elapsed seconds.

## Arms, scales, seeds (frozen)

| Arm | Scenario | Replicates | Chunk | seed0 |
|---|---|---|---|---|
| s1a | Variance asymmetry: group A (n=56) SD 1.5, group B SD 1.0, means 0 | 100,000 | 10,000 | 731000001 |
| s1b | Variance asymmetry reversed: group A SD 1.0, group B SD 1.5 | 100,000 | 10,000 | 731100001 |
| s1c | Nuisance covariates: paper's Table 1 covariate distributions (below), group effect 0, covariates affect outcome; paper's full formula | 100,000 | 10,000 | 731200001 |
| s1d | Correlated families: family random effect ICC = 0.3, treated as independent, null | 100,000 | 10,000 | 731300001 |
| s2_x1 | Rescaling control: ideal null, response x 1 | 100,000 | 10,000 | 732000001 |
| s2_x001 | Ideal null, response x 0.01 | 100,000 | 10,000 | 732100001 |
| s2_x0001 | Ideal null, response x 0.001 | 100,000 | 10,000 | 732200001 |
| s2_x1000 | Ideal null, response x 1000 | 100,000 | 10,000 | 732300001 |
| s3_d03 | Positive control: planted group effect d = 0.3 | 100,000 | 10,000 | 733000001 |
| s3_d05 | Positive control: d = 0.5 | 100,000 | 10,000 | 733100001 |
| s3_d08 | Positive control: d = 0.8 | 100,000 | 10,000 | 733200001 |
| s4_f51_null | Family of 51 correlated outcomes (rho = 0.45), null, Holm | 10,000 | 250 | 734000001 |
| s4_f51_sparse | Family of 51, 5 planted outcomes at d = 0.5, Holm | 10,000 | 250 | 734100001 |
| s4_f68a_null | Family of 68 correlated outcomes, null, Holm | 10,000 | 250 | 734200001 |
| s4_f68a_sparse | Family of 68, 6 planted outcomes at d = 0.5, Holm | 10,000 | 250 | 734300001 |
| s4_f68b_null | Family of 68 (second family), null, Holm | 10,000 | 250 | 734400001 |
| s4_f68b_sparse | Family of 68 (second family), 6 planted, Holm | 10,000 | 250 | 734500001 |
| s5_real | Real-data random splits of open FreeSurfer measures (below) | 1,000,000 (config) | 10,000 | 735000001 |

Total planned replicates at default scale: 2,160,000.

### S1c covariate parameterisation (from the paper's Table 1; identical to the correction audit's registered DGP)

- Age: A ~ N(29.25, 3.62); B ~ N(29.12, 3.60).
- Sex: P(female) = 0.589 (A), 0.442 (B).
- Education (years): A ~ N(14.41, 1.90); B ~ N(15.15, 1.69).
- Income: 8 bands sampled with the published frequencies — A counts
  (7, 10, 9, 10, 5, 8, 1, 6), B counts (12, 22, 34, 32, 39, 76, 53, 67);
  band midpoints ($k) 5, 15, 25, 35, 45, 62.5, 87.5, 125.
- Outcome (null): y = 0.30*age_z + 0.40*female + 0.25*educ_z + 0.25*income_z +
  N(0, 0.85), with z-scores using the frozen pooled constants (age 29.14/3.60;
  education 15.04/1.72; income midpoint 61.9/33.5). No group term.
- Fitted model (the paper's formula): y ~ group + age + sex + education +
  income_band(factor).

### S1d family structure (frozen)

One fixed assignment of the 391 subjects to families, generated once with
`set.seed(731399999)`: family sizes drawn from {1,2,3,4} with probabilities
(0.4, 0.3, 0.2, 0.1) until the cumulative size reaches 391 (last family
truncated). Subjects are numbered 1..391 in group order (1..56 = A), so families
are consecutive blocks, as in HCP where relatives share a group. Per replicate:
y_i = u_family(i) + e_i, u ~ N(0, sqrt(0.3/0.7)) (ICC = 0.3), e ~ N(0, 1).
Fitted as if independent: y ~ group.

### S4 details (correction-audit T5(b), registered here once)

Per replicate and family: outcomes y_j = sqrt(0.45)*u + sqrt(0.55)*e_j
(u, e_j iid N(0,1) per subject), j = 1..m. Sparse case: the first
floor(0.1*m) outcomes (5 of 51; 6 of 68) additionally get +0.5 for group A.
Every outcome is tested with aovp defaults (y_j ~ group); Holm is applied within
the family (stats::p.adjust, method = "holm"). Recorded per chunk: replicates
with >= 1 Holm rejection among the truly-null outcomes (FWER count), total false
Holm rejections, total Holm discoveries among planted outcomes, total Holm
discoveries overall, number of null and planted outcomes. Only the published
procedure (aovp defaults) is used in S4, as registered for T5(b).

**Amendment A1 (2026-12-24, before any S4 arm completed; made at my direction).**
The text above narrowed T5(b) relative to its original registration in the
correction audit (`correction-audit/REGISTRATION.md`), which specifies
rho in {0.3, 0.45, 0.6}, sparse effects at d = 0.65, and TWO procedures: the
paper's (aovp defaults) vs an honest permutation test (plus-one counting,
fixed 5,000 draws). A partial S4 run under the narrowed design produced 43
chunk files (about 10,750 replicates, no scenario completed, nothing
aggregated); at my direction those 43 files were deleted on 2026-12-24
and S4 restarts from zero under this amendment:

- Each S4 chunk now runs its `reps` replicates at EACH of rho in
  {0.3, 0.45, 0.6} (10,000 replicates per rho per arm, as before per rho).
- Every replicate is tested by both procedures: aovp defaults (Ca = 0.1) and
  the honest permutation test (pooled two-sample t, 5,000 label permutations,
  plus-one counting, minimum p = 1/5001). Within a replicate, the honest test
  applies the same set of 5,000 permutations to all outcomes (joint
  permutation scheme; each outcome's marginal p-value remains valid).
  Permutation sets are independent across replicates.
- Sparse arms plant d = 0.65 (was 0.5) on the first floor(0.1*m) outcomes.
- Chunk files carry one row per (rho, procedure) cell, with columns
  rho and procedure; the aggregator pools and verdicts per cell, using the
  same S4 decision rule (Holm controls FWER for a cell iff its FWER Wilson
  interval includes or lies below .05).
- Arm ids, seed0 values, chunk sizes (250), and chunk counts (40 per arm)
  are unchanged. All other arms are unaffected.

**Amendment A2 (2026-12-24, before any suite arm completed under A1;
made at my direction after external review).** Three changes, bundled as
suite version 1.1.0. All partial chunk results gathered under the original
design and under A1 were deleted at my direction on 2026-12-24, so
every arm restarts from zero under A1 + A2; no result mixes designs.

- **S4 honest arm — independent permutations (supersedes one A1 sentence).**
  A1's honest test applied the same set of 5,000 permutations to all
  outcomes within a replicate (joint scheme). A2 replaces that sentence:
  each outcome now gets its OWN independently drawn set of 5,000 label
  permutations (plus-one counting, pooled two-sample t), matching the
  correction audit's T5(b) registration text ("honest permutation
  (plus-one, fixed 5,000 draws)") as an independent-per-test procedure.
  Everything else in A1 stands: the rho grid {0.3, 0.45, 0.6}, sparse
  d = 0.65, both procedures on the same generated dataset, per-(rho,
  procedure) chunk rows, per-cell pooling and verdicts, unchanged arm
  ids / seed0 / chunk sizes.
- **S1–S3 — Welch reference added (fourth tally set, prefix `w`).**
  The pooled-F parametric reference assumes equal group variances, which
  fails by design in the S1 stress scenarios (s1a/s1b variance asymmetry;
  s1d family dependence treated as independent), so pooled-F is not a
  valid reference there. Each S1–S3 replicate now also records a Welch
  two-sample t-test p-value (unequal variances), tallied at the same five
  cutpoints; the aggregator reports Welch rates and the paired excess of
  aovp-default over Welch alongside the existing lines. The pooled-F
  tally is retained as a diagnostic contrast, and the registered S1/S3
  decision rules (which reference the parametric comparator) are
  unchanged. For s1c (covariates), the natural Welch analogue — the group
  coefficient with HC2 heteroskedasticity-consistent standard errors
  (sandwich::vcovHC) — is unavailable because sandwich is not installed
  in the suite's pinned environment (Setup installs lmPerm only); the
  s1c Welch tally is therefore the raw two-group Welch contrast on y,
  ignoring covariates, and is labelled as such in the code. This changes
  the S1–S3 chunk format (five added columns w05/w001/w51/w68/wzero),
  which is why all pre-A2 chunks were discarded.
- **Operations — Run-Suite.ps1 worker cleanup (no design change).**
  The launcher now (a) wraps worker launch/monitoring in try/finally so
  every worker it started is stopped on any exit path (completion,
  error, Ctrl-C), and (b) at startup reaps orphaned Rscript workers from
  previous runs of this suite (matched by this suite's R\worker.R path
  in the process command line), logging how many were reaped. This fixes
  the 2026-12-24 incident in which six orphaned workers from a stopped
  run kept running alongside a rerun's four.

### S5 details

Measures assembled per subject from FreeSurfer stats under the configured HCP
path (`<subject>/T1w/<subject>/stats/`):
subcortical GM volume/ICV, total cortical WM volume/ICV, left thalamus/ICV,
left caudate/ICV, right caudate/ICV, left choroid plexus/ICV (aseg.stats);
mean cortical thickness = mean of lh/rh average thickness (aparc stats);
total surface area = lh + rh surface area (aparc stats). ICV =
EstimatedTotalIntraCranialVol from aseg.stats. A subject enters a measure's pool
only with complete data for that measure. Per replicate: for each measure, draw
56 of its pool as group A and the next 335 as group B (without replacement),
run aovp defaults (y ~ group), record rejection at .05/.001 and literal zeros
per measure. A measure whose pool has fewer than 391 subjects, or that cannot
be assembled, is logged and skipped — the arm continues with the rest. If no
measure can be assembled, S5 is reported as skipped with the reason.
S5 replicate count is a config knob (config.json `S5Replicates`, default
1,000,000); changing it changes scale only, not seeds or design.

## Decision rules (fixed in advance)

- S1 (per scenario): the published procedure **manufactures signal** in that
  scenario if the aovp-default rejection rate's Wilson 95% interval excludes
  the nominal rate from above, at .05 (primary) and, reported separately, at
  .001. It is **cleared** for the scenario if the interval includes the nominal
  rate. The paired excess over the parametric reference is reported alongside.
- S2: rescaling **matters** for a scale if that scale's aovp-default rate at .05
  differs from the x1 control's rate with non-overlapping Wilson 95% intervals.
  All four rates are reported regardless.
- S3: power is reported per method per d. The procedure's power is **not
  materially degraded** if at each d it is no more than 2 points below the
  parametric reference on the same data. Power is interpreted jointly with the
  null results: excess power bought by an inflated null is not a virtue, so
  (power - own null rate from the primary run) is also reported.
- S4: Holm **controls** the family-wise error rate for a family size if the
  null-case FWER's Wilson 95% interval includes or lies below .05; it **fails**
  if the interval excludes .05 from above — showing the procedure's
  miscalibration propagates through a correctly implemented Holm. Sparse-case
  mean discoveries (planted and total) are reported descriptively.
- S5 (per measure): same manufactures/cleared rule as S1 at .05 and .001,
  against the nominal rates, with the caveat printed in the results: group
  labels are random by construction, so the null is true for every split; any
  excess is a property of the procedure on real, non-normal measurements.
- No result in this suite counts false findings in the original paper or
  implies intent. Results are reported per scenario, never pooled into a
  single verdict.

## Execution

PowerShell 7 package (Setup.ps1 / Run-Suite.ps1 / Show-Progress.ps1 /
Aggregate.ps1) on my PC; W parallel Rscript workers (default cores - 2),
each owning a disjoint set of chunks across all arms; chunk CSVs under
`work/chunks/`; aggregation into `RESULTS-PC.md` by R/aggregate.R.
