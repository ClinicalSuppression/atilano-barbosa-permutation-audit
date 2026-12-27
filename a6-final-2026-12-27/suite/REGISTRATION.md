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
  smoke test: the ideal-null benchmark, seeds 991002..992001 (1,000 replicates;
  prose corrected by amendment A3 — the code has always used seed0 991001
  with replicate r taking seed 991001 + r, so the executed range is
  991002..992001; the code and the frozen reference counts are unchanged),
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
made after separate validation).** Three changes, bundled as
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

---

## Amendment A3 (2026-12-24, before any suite arm completed under A1+A2; suite version 1.2.0)

From this version the tool is named the **Atilano-Barbosa Permutation
Audit** (renamed from "HCP secondary suite" by me, 2026-12-24; the
registration above and amendments A1/A2 keep their original wording).

I directed this amendment after two separate verification passes on v1.1.0
(a design and implementation audit and an 11-finding check) and a verified
cross-check of those findings. Scope is deliberately the integrity and
comparator core of those checks — not their full engineering programme.
All partial results under earlier designs were deleted on 2026-12-24, so
every arm runs from zero under A1 + A2 + A3 and no result mixes designs.
The original registration and amendments A1/A2 above are unchanged,
except the single factual prose correction to the smoke-seed range in
the Environment paragraph (the executed seeds were always
991002..992001; the code and frozen reference counts are untouched).

### A3.1 Chunk integrity contract (one validator)

Motivated by a reproduced defect in v1.1.0: a single fabricated CSV
could make the progress tool report an arm complete and the aggregator
issue a verdict (existence-only skip in the worker, a predictable temp
name in the atomic write, first-row progress counting, unvalidated
glob-and-pool aggregation). A3 replaces all of that with ONE validation
contract, implemented in `R/validate.R` and mirrored in
`SuiteCommon.psm1` (`Test-ChunkFile`), with both implementations tested
against the same fixtures:

- Every chunk CSV carries a `suite_version` column (= the suite VERSION,
  1.2.0). Chunk files from any other version — including all A1/A2-era
  files, which lack the column — are rejected as era mismatches and are
  never pooled.
- A chunk is valid only if: the filename is exactly
  `<arm>__c%04d.csv`; every row's scenario/chunk/rstart/reps match the
  plan exactly (rstart = (chunk-1)*chunkReps + 1); the profile row set
  is exact (S4: exactly the 3 rho x 2 procedure cells per chunk; S5:
  exactly the 8 registered measures; S1–S3/M1: exactly 1 row); every
  tally is a finite integer in range with nesting
  count(.05) >= count(.001) >= count(.05/51) >= count(.05/68) >=
  count(== 0), plus the profile-specific bounds (S4 Holm bookkeeping,
  S5 paired margins, M1 discordance margins — see `R/validate.R`).
- The worker skips an existing chunk ONLY if it validates. An existing
  invalid file is a named failure (logged, counted, exit status 1): it
  is never silently skipped and never overwritten; it is preserved for
  investigation until a human removes it deliberately.
- Publishing is: validate the data, write to a UNIQUE temp file
  (pid + random suffix) in the chunk directory, re-read and re-validate
  from disk, then rename into place, refusing if the destination exists.
  Abandoned temp files are ignored by every reader.
- Progress (`Get-SuiteProgress`) counts VALIDATED chunks only, lists
  invalid and unexpected files by name, and reports completion only
  when every planned chunk is present and valid and no unexpected .csv
  exists. A stale excess in one arm can no longer offset a missing
  chunk in another; files for a disabled S5 are unexpected files.
- The aggregator validates before pooling anything. Verdicts are issued
  ONLY for arms whose chunk set is complete and valid. Incomplete arms
  are reported as interim pooled counts with NO verdicts; invalid arms
  are reported with their named file-level problems and no pooled data.
  Unexpected files are a global integrity failure (no verdicts at all).
  Aggregation exit status is 0 only when every planned arm is complete
  and valid.
- Run lock: `Run-Suite.ps1` holds `work\run.lock` exclusively for the
  whole run. A second launch exits immediately, having changed nothing,
  and never touches the first run's processes. The A2 path-based orphan
  reaping is RETIRED (it could terminate a live run's workers); the
  try/finally stop of the run's OWN workers is retained.
- Run manifest: at launch, `work\run-manifest.json` records the suite
  version and amendment, SHA-256 of every source file, the config
  snapshot, and the R version / lmPerm version / RNGkind. Resuming with
  changed sources is a named refusal. The aggregator likewise refuses
  when a present manifest's version/amendment do not match the code.
- Failure propagation: worker failure, validation failure, an
  incomplete suite, or aggregation failure each make `Run-Suite.ps1`
  exit nonzero with the causes named. Exit 0 means complete, valid,
  aggregated.

### A3.2 Seed ledger and the S1d family-map stream

All seed streams in the suite are disjoint (asserted by a test in
`tests/test-a3.R`). Replicate r of an arm uses `set.seed(seed0 + r)`,
r = 1..total_reps, so an arm's executed range is seed0+1 .. seed0+total.

| Stream | seed0 / base | Executed range |
|---|---|---|
| smoke benchmark | 991001 | 991002..992001 |
| s1a | 731000001 | 731000002..731100001 |
| s1b | 731100001 | 731100002..731200001 |
| s1c | 731200001 | 731200002..731300001 |
| s1d | 731300001 | 731300002..731400001 |
| s2_x1 | 732000001 | 732000002..732100001 |
| s2_x001 | 732100001 | 732100002..732200001 |
| s2_x0001 | 732200001 | 732200002..732300001 |
| s2_x1000 | 732300001 | 732300002..732400001 |
| s3_d03 | 733000001 | 733000002..733100001 |
| s3_d05 | 733100001 | 733100002..733200001 |
| s3_d08 | 733200001 | 733200002..733300001 |
| s4_f51_null | 734000001 | 734000002..734010001 |
| s4_f51_sparse | 734100001 | 734100002..734110001 |
| s4_f68a_null | 734200001 | 734200002..734210001 |
| s4_f68a_sparse | 734300001 | 734300002..734310001 |
| s4_f68b_null | 734400001 | 734400002..734410001 |
| s4_f68b_sparse | 734500001 | 734500002..734510001 |
| s5_real | 735000001 | 735000002..736000001 |
| m1_mech (new, A3.5) | 737000001 | 737000002..737100001 |
| S1d family map (structural) | 881000001 | single value |
| S5 paired-reference draws | 881100001 | 881100001..889100000 |

**The collision being fixed.** The pre-A3 family map was generated with
`set.seed(731399999)`, which lies inside s1d's executed range — it is
exactly replicate 99,998's outcome seed. This was stream reuse (not, by
itself, proof of material bias, but unacceptable in a frozen design).
A3 moves the map to the reserved structural block: `FAMILY_SEED =
881000001`. The map generated from the new seed REPLACES the pre-A3 map
(no s1d results exist under the old map — all partial results were
deleted — so nothing mixes). New frozen map facts: 191 families; sizes
1/2/3/4 occur 72/59/39/21 times; subjects remain numbered 1..391 in
group order, so families are consecutive blocks, as registered.

### A3.3 S1d reference: known-covariance oracle; Welch/pooled-F demoted

The A2 chunk-lib comment claimed the Welch test "is" a valid reference
under s1d's family dependence. That claim is false: Welch corrects
unequal variances, not dependence between subjects. A3:

- Adds the valid reference for this synthetic design — a Gaussian
  contrast test using the KNOWN covariance of the frozen DGP. With
  contrast weights w = +1/56 (group A) / -1/335 (group B), the exact
  null variance of sum(w*y) is
  vf = sum(w^2) + (3/7) * sum over families of (sum of w in family)^2
  = 0.0432923701734 under the A3 family map (grouped formula verified
  against a brute-force full-covariance computation to < 1e-10 in
  tests). p = 2*Phi(-|sum(w*y)| / sqrt(vf)), tallied as a fifth set
  (prefix `o`) in s1d chunks.
- Relabels pooled-F and Welch in s1d output as independence
  DIAGNOSTICS. Neither is scored as s1d's reference.
- The oracle exploits known simulation parameters; it is not applicable
  to the original paper's data and no claim about the paper rests on it
  directly — it exists so s1d's aovp rates are compared against a
  reference that is actually calibrated under the simulated design.

### A3.4 S1c: raw Welch removed from calibration scoring

The s1c `w` tally is the raw two-group Welch contrast on y, ignoring
covariates. In the s1c DGP the covariate distributions differ by group
and the covariates affect y, so the raw contrast's null is false by
construction (its expected value is about -0.2158, not 0): it is not a
calibration measure for the adjusted model. A3 keeps the tally in the
chunk file but the aggregator reports it as DESCRIPTIVE ONLY — no
nominal comparison, no paired excess, no verdict is ever computed
against it. S1c's calibration reference remains the adjusted OLS
group-coefficient test (the `p` tally), as registered.

### A3.5 New arm M1: mechanism experiment

New suite M1, arm `m1_mech`: 100,000 replicates, chunks of 10,000,
seed0 737000001 (ledger above). Per replicate, ONE ideal-null dataset
(N = 391, groups 56/335, standard normal) is generated and five
p-values are computed on that same dataset:

1. aovp defaults (perm = "Prob", Ca = 0.1, maxIter = 5000);
2. aovp with Ca = 0.001;
3. independent uniform permutations, fixed B = 5000, raw b/B counting;
4. independent uniform permutations, fixed B = 5000, plus-one counting
   (b+1)/(B+1) — methods (iii) and (iv) share the SAME permutation
   draws and the same exceedance count b;
5. parametric pooled F.

Recorded per chunk: the five tally sets (rejections at .05, .001,
.05/51, .05/68, and literal zeros) plus the paired discordance between
(i) and (iv) at .05 and .001 (both / (i) only / (iv) only / neither).
Registered contrasts: (iii) vs (iv) isolates the counting rule exactly
(same datasets, same draws, same b). (iii)/(iv) vs (i)/(ii) reflects
the historical sampler's dependence and adaptive stopping JOINTLY.
(i) vs (ii) is the stopping-tolerance sensitivity. **Stated
limitation:** swap-chain dependence alone is NOT isolated — this build
contains no swap-chain tracing implementation, and no claim attributing
the miscalibration to dependence alone (as opposed to stopping) may be
drawn from M1. RNG consumption order per replicate is frozen as
implemented: seed, outcome draw, aovp (i), aovp (ii), permutation
draws, (v). Suite totals become 2,260,000 replicates in 460 chunks at
default scale (with S5 at its default 1,000,000).

### A3.6 S5: modes, paired reference, and data locality

- **S5Mode** (config.json): `disabled` (the shipped default — the suite
  is designed to run on machines with no HCP data, e.g. a cloud VM),
  `optional`, or `required`. Disabled: step 0 is skipped entirely and
  the run performs ZERO HCP data access; S5 contributes no jobs and any
  s5 chunk files present are unexpected files under the validator.
  Optional: step 0 is attempted; unavailable data is a recorded skip
  (`work/s5-skipped.txt`, `work/s5-status.txt`) and the other arms
  proceed. Required: step 0 failure is a preflight failure and nothing
  else runs. Changing S5Mode never changes any other arm's splits,
  seeds, or results.
- **Paired reference.** On a preselected subset of splits — the first
  1,000 replicates of every s5 chunk, i.e. 100,000 paired splits per
  eligible measure at the registered scale — the SAME 56/335 assignment
  tested by aovp is also tested by an independent-uniform-permutation
  reference (B = 5000, plus-one counting, mean-difference statistic;
  draws from the dedicated ledger stream above). Selection is by fixed
  position, independent of outcomes. Per measure and chunk the four-way
  counts (both reject / aovp only / reference only / neither) at .05
  and .001 are recorded; the full historical (aovp-only) million-split
  rate is kept separate and unchanged. **The 100,000 figure is
  PROVISIONAL** pending the blinded timing pilot (A3.8): if the pilot
  shows the paired subset is not affordable, the paired count is
  reduced by a further amendment BEFORE any paired result is inspected.
- **Data locality.** `work/measures.csv` contains subject-level brain
  measures. It is an input cache that stays on the machine holding the
  HCP data; it must never be copied out, published, or sent anywhere.
  Only aggregate outputs (RESULTS-PC.md and the chunk tally CSVs, which
  contain counts and pool sizes only) may be shared. Earlier package
  text that encouraged handing measures.csv over for the public
  repository is removed by this amendment.

### A3.7 Reporting corrections

- The S3 power line no longer hardcodes the primary-run null rate. The
  rate lives in ONE named, sourced constant block
  (`PRIMARY_RUN_REFERENCE` in `R/common.R`: 7.6707% at .05, 0.9105% at
  .001, 7,568 zeros; primary confirmatory run, 1,000,000 ideal-null
  replicates, completed 2026-12-23) and is cited wherever used.
- Verdict language: the word "cleared" is removed from aggregator
  output. A rate's interval is reported as above nominal, below
  nominal, or inconclusive (includes nominal). Below nominal is
  compatible with control for a valid discrete procedure; it is not
  proof of exact calibration, and no equivalence claim is made without
  margins. (The decision-rule text in the original registration above
  still uses the registered wording; the aggregator's printed verdicts
  follow this amendment's wording.)
- The aggregator header no longer claims the design was frozen "before
  any replicate ran" without qualification; it cites this registration
  including amendments A1–A3.

### A3.8 Deployment and the blinded timing pilot

- **Deployment:** extract v1.2.0 FRESH. Do not overlay it onto a folder
  containing an earlier version's files (an extracted pre-1.1.0 folder
  beside the old ZIP was found to differ from its ZIP at nine paths).
  Nothing in this suite needs to run on the machine that holds the HCP
  data unless S5 is explicitly enabled there: with the shipped default
  (S5Mode = disabled), S1–S4 and M1 run fully on any machine with
  PowerShell 7 + R 3.6.3 + lmPerm 2.1.0, including a cloud Linux VM,
  and perform no HCP data access at all.
- **Blinded timing pilot — REQUIRED before the full run.** S4 chunk
  timing on the target hardware is unmeasured (the ~47 min/chunk figure
  in circulation is a scenario estimate, not a measurement; the old
  README's 4–8 h full-suite estimate is withdrawn). Before launching
  the full run on any new machine: time (a) ONE s4 chunk (250
  replicates), (b) ONE s1c chunk, and (c) if S5 is enabled, ONE s5
  chunk's paired block, using the worker on one-chunk job files, and
  record ONLY the elapsed times (chunk `elapsed_s` / wall clock). Do
  not inspect, aggregate, or compare any tally columns from pilot
  chunks; delete the pilot chunk files afterwards (they belong to no
  run). Use the three timings to project the full run and to confirm or
  amend the provisional paired-S5 count (A3.6) before any result is
  unblinded.

### A3.9 FreeSurfer parser: no partial subcortical totals

`subcort_sum` (the aseg row-sum fallback for subcortical gray-matter
volume) now returns NA unless the COMPLETE registered structure set
(all 8 structures x 2 hemispheres, accepting "-Proper" spellings) is
present. The pre-A3 code returned a partial sum whenever at least one
structure was found — a silently wrong total (one caudate row alone
returned 4,000 as the "total"). The header-measure path is unchanged
and remains preferred; the complete synthetic fallback fixture still
sums exactly as before.

## Amendment A4 — proposed review candidate, version 1.3.0 (NOT APPROVED)

Base revision: 1c2f3cff21ca4f824fc5d05f54f13063e868ef25. No primary
million-run records, original registration, frozen A3 arm sizes, outer
seed blocks, inner permutation counts, rho values, or lmPerm Ca parameters
are changed. These are proposed repair and reporting changes **before**
any A4 pilot or full run. A4 chunks cannot be pooled with earlier versions.
Do not execute production until the owner freezes this amendment after
separate verification and approves a blinded pilot and later a full run.

### A4.1 Validation, provenance and recovery
- A chunk uses an exact schema; no extra participant identifiers or private
  values. Counts must be finite whole nonnegative values bounded by their
  denominators; S4 requires FWER <= false discoveries <= FWER * n_null;
  paired counts nest margins, intersection and union, including S5
  unpaired remainder. S5 requires min(1000,reps) pairs for each eligible
  pool and zero for ineligible pools. M1 shared-draw identities include
  c05=e05, c001=e001=c51, e51=c68, ezero=0 and e68>=czero.
- Production requires the 19-arm canonical plan, parsed/hash-verified
  manifest, run ID per chunk, strict job authorization and active worker
  lease. S5 scale is at most 1,000,000 in 10,000-replicate units. No partial
  widths. Enabled scientific configuration, effective plan, explicit
  source allowlist, setup receipt, loaded lmPerm binary, Rscript, smoke
  script, RNG identity, and private ordered cache identity are bound.
  Worker count and derived results are not scientific identity.
- Validation pools the same in-memory validated rows. Hidden CSV files
  count as unexpected; missing middle chunks retain their proper indices.
  Invalid global provenance or chunks suppress all scientific verdicts.
  Synthetic fixture aggregation is clearly labeled, never a production
  report. Atomic no-replacement publication uses same-filesystem hard
  links; unsupported filesystems must stop, not fall back to overwrite.
- Crash recovery is conservative: a persistent active marker fences
  workers and prevents automatic recovery. Confirm prior owned worker
  deaths before manually clearing stale state. A private durable
  checkpoint/restore drill is required on the cloud VM before production:
  save immutable source, approved registration, exact plan and private
  manifest, validated aggregate chunks only, runtime receipt and hashes;
  prove restore and validated resume in a fresh workspace. Do not publish
  private input or participant-linked metadata. Checkpoint during any
  production run at a frozen interval and verify full hashes after restore.
  If private HCP cache is lost, rebuild from authorized data and require exact
  digest before resuming; otherwise stop. Never move the primary run.
  Source/receipt hashes are consistency guards, not adversarial signatures.

### A4.2 Independent comparator and S5 sequence
Keep the same draw sets, B=5000, absolute two-sided ranking and inclusive
ties. The absolute centered group contrast ranks the fixed-size pooled-t
partitions equivalently for nonconstant data; constants tie. This avoids
catastrophic cancellation in squared sums; numerical boundary differences
are possible, so this version is new and must not overlay earlier results.
The S5 reference obtains its own dedicated seed but restores the historical
R RNG state in normal/error paths. The authoritative historical sequence is
the no-reference sequence on the same ordered cache and outer seed. Fix the
paired selection in the first 1,000 positions of each 10,000 chunk until
timing amendment. No selection on results. S5 enforces unique subject
keys, exact fields, finite nonnegative measures with explicit missingness,
and at least 391 valid values in one registered measure. Optional absence
is distinguished from corruption. Canonical lh/rh aparc header values
are preferred; missing average-thickness header means unavailable, not
a different area-weighted regional approximation. Area fallback requires
complete unique canonical DK region set. No alternate atlas fallback.
This affects input eligibility; report privately by aggregate pool counts.

### A4.3 Reporting and blinded timing
All intervals are pointwise Monte Carlo intervals, not uncertainty about
the original observational groups. Paired M1/S5 difference bounds are
conservative 95% differences from 97.5% exact marginal binomial intervals
for the two discordant proportions (union bound; no independence assumed).
M1 .05 and .001 strict cutoffs have identical raw/plus-one rejection sets.
Report the two first-step family cutoffs separately, not whole-family
FWER. Historical sampling, stopping and numerical details are joint;
no causal claim isolating dependence. S3 per-effect point comparisons
do not establish noninferiority; excess power against inflated null is
descriptive. No manufactured-signal or intent claims about the original study.

Timing must be frozen before any unblinding. Proposed initial concurrency
is six workers within actual CPU/memory quota; compare sustained throughput
against single-worker and resource-appropriate alternatives. Time S1c,
M1 (50 million independent draws per full chunk), representative S4
51/68 null/sparse chunks with all three rho values, and simpler classes
for class-weighted projection. Pilot only produces elapsed seconds and
resource measurements; never stores/aggregates p-values or tally rows.
Registered-seed blinded replay is allowed only if explicitly frozen by the
owner; do not retain its outcomes. S5 pilot remains unauthorized pending separately approved private input,
eligible pools and predefined paired-budget/capacity rule and verified export
allowlist. A future approved invocation passes only a private prepared cache
with -ApprovePrivateS5; it records paired-block, remainder and total seconds,
not outcomes or cache entries. Timing-based budget amendments must precede any unblinding.
No pilot or scientific run is authorized by this proposed amendment.


## Amendment A5: focused integrity and recovery candidate (1.4.0; NOT APPROVED)

This amendment is proposed before timing or unblinding. The primary million
outer-null-replicate study remains separate and unchanged. No new scientific
results are generated by this amendment. The secondary scenario sizes, seeds,
inner maximum 5,000, paired selections and decision thresholds remain as
registered in A1–A4. This is a method calibration audit, not an exact
replication of the unavailable participant groups or proof of absent effects.

### Acceptance conditions

S4 pools only the exact registered integer cell identifiers and canonical rho
values. Near-equal floating-point labels and incorrect cell denominators
invalidate completion. S5 eligibility and pool size must match the actual
ordered, validated input cache; a caller-supplied eligible count is not
evidence. The R and PowerShell validators both enforce these constraints.
A row that parses only after rounding or coercion is not a valid count.

Every production chunk has a SHA-256 receipt of the bytes that passed
validation. Publication refuses replacement and the controller verifies its
own generation and worker assignment before publishing. Incomplete, changed,
foreign or unsealed chunks block a scientific verdict. Reporting rechecks the
inventory before publication; the runtime receipt binds the actual loaded
engine and lmPerm installation to the registered smoke result. Previous
versions' chunks are not accepted in this era.

### Cloud operation and limits

Assume one cooperative operator, not a hostile administrator. Hashes and
ownership guards address accidental substitution, corruption, and stale
workers; they are not a cryptographic signature against deliberate operator
tampering. The cloud workspace is disposable. Use bounded batches, initially
six chunks and six workers after approval, with one BLAS thread per worker.
A partial batch is not completion. Retain private aggregate-only ZIP
checkpoints separately from the VM; retain their SHA-256 out of band. Restore
to a fresh path, validate the exact run identity, runtime, plan, and all chunk
receipts, and resume only missing jobs. A restore must not silently regenerate
a different run. The S5 participant cache is excluded; if enabled, reconstruct
it privately and require the exact input fingerprint before resume. Do not
upload participant-level measurements, identifiers, or restricted variables to
a public repository.

The review package includes bounded synthetic validation and recovery tests.
Before an explicitly approved production run, independently review this exact
source, verify pinned-runtime recovery, complete the blinded timing pilot at
six workers, and freeze any timing-based budget amendment before unblinding.
No pilot or production run is authorized by A5 itself.


## Amendment A6: narrow reporting and batch-recovery correction (1.4.1; not approved)

A6 makes no change to the scientific design, sampling, random streams,
thresholds, inner counts, outer replicate budgets or first primary million-run.
It supersedes A3's incomplete-arm reporting permission: every enabled arm
must be complete and valid before any pooled scientific results or verdicts
are produced. Invalid or incomplete production aggregation retires stale
RESULTS-PC.md and writes AGGREGATION-STATUS.md containing operational status
and named missing or invalid files only, with nonzero exit. Valid complete
aggregation retains the existing statistical output.

Reconcile the registered chunk names and exact CSV receipt names before
launch and after workers have stopped. During live polling, a publication
gap is not credited; it is rechecked after shutdown. Exit 2 for a bounded
batch requires the exact intended set of validated chunks, not merely
successful child exit. Resume preserves prior sealed rows. Use a separate
disposable synthetic stub-worker fixture to exercise the six-worker launcher
and recovery without scientific computations. A6 is a new versioned era;
previous chunks are not adopted. No real pilot, production or private S5
input is authorized.

Before a blinded pilot, freeze source/runtime, approved timing-only replay,
six-worker configuration, arm weights, output allowlist, retry and resource
stop rules. S5 is separately gated on private input qualification and owner
approval; timing does not decide scientific efficacy. Before production
obtain approval of timing and budget and checkpoint each bounded batch in
private storage. This is a cooperative single-operator audit of method
calibration, not an enterprise workflow or an exact replication of restricted
participant groups.
