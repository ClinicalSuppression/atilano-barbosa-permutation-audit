# Calibration of permutation inference and Holm correction in a published HCP brain-morphometry analysis

**Public working paper · Not submitted or journal peer reviewed**

## Abstract

Atilano-Barbosa and Barrios (2023) used permutation analysis of covariance and Holm adjustment to compare brain morphometry between self-identified White and African American participants in the Human Connectome Project (HCP). The motivating question was whether the analytical choices in the original study obscure or attenuate genuine differences between the groups, thereby understating their extent. This audit tests whether the statistical procedure reliably detects associations and controls error. This audit evaluated the calibration of a reconstruction based on the public notebook and lmPerm 2.1.0. The notebook leaves the stopping tolerance unspecified. The package default and the article’s stated tolerance differ. In 100,000 Gaussian group-only null datasets, the default procedure rejected at *p* < .05 in 7.660% of trials, the article-compatible tolerance in 6.132%, and a fixed independent permutation reference in 4.996%. A separate, previously reported million-run default estimate was 7.6707%. The secondary archive’s aggregate results were verified across 19 arms and 2,260,000 planned outer positions. In nine all-null correlated-outcome settings, empirical family-wise error after Holm adjustment was 18.40–34.59% with historical defaults and 1.93–3.79% with the reference. Across eight HCP measures assigned random labels, default rejection ranged from 5.6943% to 7.8582%. In matched comparisons it exceeded the reference by 0.679–2.922 percentage points. Reversing the variance imbalance in a synthetic experiment reduced rejection from 17.046% to 2.343%. The results warrant recalculation of the published inferential statistics. They do not identify the settings actually executed, estimate the published study’s error rate, or determine which original associations would persist or which additional associations would be detected.

## 1. Scope and documentary evidence

### Motivation for the audit

My concern is that genuine differences in brain morphology between the groups studied may be obscured or attenuated by the analytical choices in the original paper. Although the paper reports several morphological differences, I question whether adjustment for education, income and head size, together with the choice of statistical procedure, may have reduced the extent of the differences that the analysis detected. My hypothesis is that a properly calibrated reanalysis may reveal additional or larger associations than were reported.

Adjusting for covariates changes the quantity being estimated; whether that change is appropriate depends on the role of each covariate and the scientific question. This audit therefore examines the procedure's calibration in both directions, including the potential to miss associations under overly conservative testing and to reject true nulls under inflationary testing. The simulations cannot establish which associations the original analysis missed. Assessing that requires the original participant-level analysis and a comparison of unadjusted and adjusted effect estimates. Establishing causes requires separate evidence.

### 1.1 Population, models and comparison families

The article reports 56 African American and 338 White participants after filtering, with three White participants subsequently excluded for missing education or income information. The principal permutation analysis therefore used 56 and 335 participants (N = 391). Volume measures were divided by intracranial volume (ICV). The article describes adjustment for age, sex, education and income, a second analysis in a matched subset, R 3.6.3, and the function `aovp` [1]. The restricted group assignments and complete analysis records were unavailable. This audit examined a statistical procedure without reconstructing participant-level group contrasts or the matched subset.

In the public notebook [2], the principal volume adjustment selects columns 6–17 and 24–62 (12 + 39 = 51). Thickness and surface area each use 6–73 (68). The notebook puts racial identity first after the intercept, extracts row 2 of `$perm$P`, and applies Holm adjustment separately to those three vectors. These are 187 outcome positions in three families. There is no single 187-test adjustment in these calls. Separate family control does not by itself guarantee 5% error control across all outcomes and analyses.

The notebook refits the models to obtain the adjustment inputs. **Each corresponding fitting and extraction block resets the seed to 1234.** Given the same data, order, software, random-number settings and sequence of random draws, the refits could agree exactly. Refitting alone is no evidence of divergent inputs. Archiving the raw vector used for each adjustment would resolve this question directly.

### 1.2 Historical algorithm and stopping rule

The article specifies a maximum of 5,000 iterations and a stopping threshold of one thousandth of the estimated *p*-value for its estimated standard error [1]. The notebook’s calls omit `Ca` and `maxIter`. In lmPerm 2.1.0 [3], the default exact request switches to probabilistic sampling when N exceeds 10. The defaults are `Ca = 0.1`, `maxIter = 5000`, and `nCycle = 1000`. Thus the article suggests `Ca = 0.001` while the notebook under this version implies 0.1. The audit treats these as two reconstructions. Neither the package version in the original session nor undocumented execution settings can be inferred from the tables alone.

The historical C routine starts with a full shuffle. Subsequent iterations ordinarily draw two row indices and exchange their responses. The indices can coincide, and in a group-only test many exchanges leave group membership unchanged. A further full shuffle is scheduled every 1,000 × 391 = 391,000 iterations, beyond the cap. Uniform marginal permutations can be dependent. Dependence alone does not establish the direction or magnitude of any error.

For the term test the code compares permuted and observed quantities with an additive tolerance of 10⁻⁸. It uses sums of squares relative to residual sums of squares when available. After 50 iterations, a stopping condition at iteration *t* is that the running proportion reaches at least 1/(1 + *t* × Ca²), subject also to coefficient completion. At 5,000 iterations the boundary is about 0.01961 for 0.1 and 0.99502 for 0.001. The stricter setting therefore usually carries small proportions to the cap. The printed iteration count of 5,000 for highly significant rows is compatible with either setting. A binomial standard-error expression does not account for serial dependence. The returned fraction can equal zero when there are no counted exceedances.

### 1.3 Resolution and Holm adjustment

The published tables include entries such as 2 × 10⁻¹⁶ and adjusted 0.0000 [1, Tables 2–4]. With a cap of 5,000, any positive raw count fraction *b/t* is at least 1/5,000. A zero count is possible. A near-machine-precision display may represent a formatting convention. Such a display cannot resolve a probability at that scale, and the printed row does not establish the unrounded software output.

For the fixed reference under exchangeability, comparing the observed statistic with B independently sampled random assignments and counting ties as extreme gives *p* = (*b* + 1)/(B + 1) [4]. With B = 5,000 the minimum is 1/5,001 ≈ 0.00019996. Holm’s smallest adjusted value is min(1, *m* × the smallest raw value). Every adjusted value in a complete family therefore has a lower bound of 51/5,001 ≈ 0.01020 or 68/5,001 ≈ 0.01360, respectively, **under this fixed reference**. These bounds do not apply to the historical zero-permitting output, exact enumeration or other higher-resolution procedures. The bounds still permit significance at .05. Reformatting a zero or adding one to a dependent, adaptively stopped count does not establish valid calibration.

**Implication for the original paper.** The manuscript’s Tables 2–4 report some Holm-adjusted values below .001. With the stated 5,000-iteration budget, such a level cannot be justified by the fixed, independently sampled plus-one reference and the reported family sizes alone. The historical raw fraction can output zero, but zero is not evidence of an arbitrarily small probability. The authors should establish the provenance and calibration of those extreme values rather than relying on their printed precision. This challenges the reliability of the reported significance; it does not establish whether the measured group differences were overstated or understated.

## 2. Methods

### 2.1 Evidence and denominators

The separate primary benchmark is documented by public simulation code and reported summary constants [5]. The A6 checkpoint records R 3.6.3, lmPerm 2.1.0, suite 1.4.1 and Mersenne-Twister/Inversion/Rejection random-number settings. Its design document dates the initial plan to 23 December 2026. The public version inspected includes amendment A3. The local A6 text describes reporting and recovery changes without scientific sampling changes, but retains an explicit “not approved” heading and prospective authorization conditions. The checkpoint establishes the implemented version and counts. It does not independently establish prospective approval, the complete chronology of amendments or the absence of prior inspection. The term versioned design is used here, and additional calculations are identified separately.

The 19 arms comprise four S1, four S2, three S3, six S4, one S5 and one M1. The twelve S1–S3 and M1 arms each used 100,000 positions. Six S4 arms each used 10,000 and S5 used 1,000,000. Their sum is 2,260,000. Each S4 position generated a family at each of three correlations, evaluated by two procedures. Each S5 position generated eight measure-specific samples. These yield 12 + 36 + 8 = 56 reporting groups. The position count is neither a participant count nor a denominator for pooling all tests.

The suite uses arm-specific seed offsets plus replicate indices, with separate seeds for the family map and paired S5 reference. Monte Carlo intervals use the usual working assumption of independent outer trials within a cell. Fixed seeds make results reproducible in a matching environment, without proving stochastic independence. Procedures on the same simulated data are paired.

### 2.2 Simulation and reference methods

**M1 and the primary benchmark.** Outcomes were independent standard normal draws in fixed groups of 56 and 335. M1 applied the two historical settings, a raw independent count fraction, its plus-one counterpart using the same draws, and a pooled linear-model F test to the same 100,000 datasets. The two historical calls used successive random draws, without a shared permutation path. The separate million-run harness includes the two historical settings and the parametric test. Its reported default totals are distinguished below from independently reaggregated A6 results.

**S1.** Two equal-mean normal designs assigned standard deviations of 1.5 and 1 to the smaller and larger groups, then reversed the assignment. The distributions differ, so unrestricted labels are not exchangeable under this equal-means null. Welch’s test serves as an approximate reference. S1c generated group-specific age, binary sex, education and income-band distributions. The outcome combined standardized age, a binary indicator, standardized education and standardized income midpoints with weights 0.30, 0.40, 0.25 and 0.25 plus normal noise of SD 0.85. The fitted model included an eight-level income factor and no planted conditional group effect. The reference is the two-sided group coefficient *t* test, equivalent here to a one-df partial F test. S1d used one frozen map of contiguous clusters of size 1–4, a Gaussian random intercept of variance 3/7 and independent noise of variance 1 (ICC .30). With group rows contiguous, nearly all clusters fall within one group. The oracle standardizes the group mean difference using known variance Σᵢ wᵢ² + (3/7) Σ_f (Σᵢ∈f wᵢ)², where weights are 1/56 or −1/335. This design is a stress test, without a fitted HCP pedigree model.

**S2 and S3.** S2 scaled standard normal outcomes by 1, 0.01, 0.001 or 1,000 in separate seed streams. S3 added 0.3, 0.5 or 0.8 residual SD to the smaller group under equal normal variances.

**S4.** For each person, outcomes combined a shared standard normal draw weighted by √ρ and independent standard normal draws weighted by √(1 − ρ). Each family size (51, 68a, 68b) had all-null and sparse arms at ρ = .30, .45 and .60. The two 68-outcome sets repeat the same design with distinct seeds. They do not encode separate empirical covariance matrices. Sparse arms shifted the first 5 of 51 or 6 of 68 outcomes by 0.65 SD in the smaller group. Historical defaults and the reference were applied to the same family. Each procedure used Holm adjustment and strict adjusted *p* < .05. Family-wise error (FWER) is the proportion of families with at least one rejected true null.

**S5.** For each measure, the recorded pool contained 1,113 nonmissing FreeSurfer values. Each trial sampled 391 without replacement, assigning the first 56 to one group and the remaining 335 to the other. The code draws a new sample for each measure. It does not apply one common split across all eight. The first 1,000 positions in each of 100 chunks per measure also received the reference test on the identical ordered sample. The full historical rate includes this paired subset. The measures include six ICV ratios, the mean of two hemispheric mean thicknesses, and the sum of hemispheric surface areas. Randomization supplies the null conditional on the fixed measurements. It leaves their empirical distribution intact without recreating the original labels, eligibility filters, covariate relationships or family allocation. Counts alone cannot verify participant identities or raw-measure extraction.

**Independent permutation reference.** For M1, S4 and paired S5 the code samples 5,000 independent subsets of 56 indices from 391, without replacement within a subset. It counts absolute mean differences at least as large as observed using an algebraically proportional centered sum. S4 draws separately for each outcome. This reference is appropriate for the exchangeable group-only simulations and S5 random assignment. The original adjusted observational analysis requires a separate justification for its resampling scheme [7].

### 2.3 Uncertainty

Rates use pointwise 95% Wilson intervals. For each paired contrast let *u* and *v* count historical-only and reference-only rejections out of *n*. The difference in percentage points is 100(*u* − *v*)/*n*. For each discordant proportion construct a two-sided 97.5% Clopper–Pearson interval. Subtract the second upper endpoint from the first lower endpoint and vice versa, multiplying by 100. The union bound gives at least 95% coverage for **each** contrast under the binomial sampling model, without requiring independent discordance counts. It gives no simultaneous 95% coverage across measures, thresholds or scenarios. These intervals quantify conditional Monte Carlo error only.

## 3. Results

### 3.1 Ideal null and mechanism comparison

The separate benchmark reports 76,707/1,000,000 rejections at .05 (7.6707%), 9,105 at .001 (0.9105%) and 7,568 literal zeros. The absolute excesses are 2.6707 and 0.8105 percentage points. These values recur in the earlier public design and A6 source. The primary chunk ledger was unavailable for independent summation. The A6 results below supply direct aggregate evidence for the same broad pattern.

**Table 1. M1. Rejection percentages and zero counts on 100,000 common Gaussian null datasets.**

| Procedure | *p* < .05 (%) | *p* < .001 (%) | Zeros |
|---|---:|---:|---:|
| Historical Ca = 0.1 | 7.660 | 0.883 | 728 |
| Historical Ca = 0.001 | 6.132 | 0.865 | 718 |
| Independent raw *b*/B | 4.996 | 0.090 | 12 |
| Independent plus-one | 4.996 | 0.090 | 0 |
| Pooled F | 4.990 | 0.087 | 0 |

At .05 there were 3,679 historical-default-only and 1,015 plus-one-only rejections, a difference of +2.664 percentage points (95% bound 2.458–2.869). At .001 the discordant counts were 800 and 7, a difference of +0.793 points (0.723–0.863). Tightening Ca reduced the observed .05 rate by 1.528 points. Both historical settings remained above nominal. The smaller .001 change is descriptive because the archive does not give the paired discordances between the two Ca settings.

At strict thresholds .05 and .001, the largest rejecting exceedance counts for B = 5,000 are respectively 249 and 4 for **both** independent rules. At .05/51 the maxima are 4 raw and 3 plus-one (90 versus 71 rejections). At .05/68 they are 3 and 2 (71 versus 50). These are single-test cutoff comparisons, not family simulations. Counting alone cannot explain the M1 differences at .05 and .001. M1 does not separately identify the contributions of serial dependence, stopping, and numerical comparison. In particular, the fixed reference and historical code do not use identical arithmetic.

**Implication for the original paper.** Its motivation for permutation ANCOVA includes the unequal 56/335 sample sizes [1, Sections 2 and 4]. Yet in M1, where equality of the underlying distributions is known, the historical default rejected 7.660% instead of 5%, and the article-compatible stopping setting still rejected 6.132%. The fixed reference and pooled F test were close to 5%. At the more stringent .001 threshold the two historical rejection rates were 8.83 and 8.65 times nominal. Unequal group size alone therefore does not justify assuming that the reconstructed permutation procedure is more reliable than a parametric test. This challenges the rationale for the particular implementation, not the general principle of permutation testing; it leaves open how other methods would perform on the actual adjusted HCP design.

### 3.2 Stress tests, response scale and positive controls

**Table 2. S1. Percent rejected at .05, 100,000 trials per row. Intervals apply to historical defaults.**

| Null design | Default (95% interval) | Ca = 0.001 | Design-specific reference |
|---|---:|---:|---|
| Smaller group SD 1.5, larger SD 1 | 17.046 (16.814–17.280) | 15.308 | Welch 5.013 |
| Smaller group SD 1, larger SD 1.5 | 2.343 (2.251–2.439) | 1.533 | Welch 4.941 |
| Zero conditional group effect | 7.869 (7.704–8.038) | 6.211 | Partial F 5.091 |
| Cluster dependence, ICC .30 | 13.704 (13.492–13.919) | 11.859 | Known covariance 5.125 |

The variance reversal produced conservatism at .05. The ordinary pooled F test also departed from nominal (13.895% and 0.916% in these rows), as it did under clustering (10.561%). Consequently, model-assumption failures contribute to the stress results and those rates cannot all be attributed to a particular permutation algorithm. In S1c the unadjusted Welch rejection rate of 31.725% targets a marginal contrast that is nonzero by construction. It is excluded from the conditional-null comparison. The oracle in S1d relies on knowledge unavailable for the study data.

**Implication for the original paper: unequal variance.** Table 2 of [1] reports, for example, a subcortical gray matter/ICV SD of 0.005034 in the smaller group and 0.002698 in the larger group, a ratio of approximately 1.87. These are unadjusted SDs, not residual variances, but they illustrate why the variance stress tests matter. When the smaller simulated group has the larger variance, the historical procedure substantially over-rejects. Reversing the imbalance produces under-rejection instead. Thus the procedure can overstate evidence against a true null or be conservative instead. The latter raises a concern about missed genuine associations, although the false-positive rate alone does not establish power under unequal variances. Neither direction should be presumed for the real fitted model. Residual variance diagnostics and an appropriate variance-aware analysis are needed.

**Implication for the original paper: covariates and dependence.** Education and income differ between the reported groups [1, Table 1]. S1c shows that a marginal difference can exist even when the conditional group effect is exactly zero, and that the historical test can still over-reject the true conditional null. This addresses the original concern that conditioning can obscure a marginal group association and that the resulting test may itself be miscalibrated. It also demonstrates why marginal and conditional effects must be distinguished. It does not establish whether the actual adjustments erased or induced a particular real association; that requires unadjusted and adjusted estimates and a justification of the causal roles of the covariates. S1d likewise shows that ordinary individual-level permutations can be unreliable in a clustered sample. If related HCP participants were included, family membership and the corresponding exchangeability restrictions must be documented before treating observations as independent. The simulated cluster design does not establish the amount of dependence in the study.

S2 default rates were 7.750%, 7.774%, 7.781% and 7.790%, respectively. No comparison met the design’s nonoverlapping-Wilson-interval criterion against scale 1. Interval overlap alone is an insensitive test of differences. An additional exploratory Pearson test across the four independent-stream counts gives χ²(3) = 0.123, *p* ≈ .989. This comparison of rates cannot establish numerical invariance for individual inputs or for small ICV ratios with different residual scales. The source’s absolute tolerance makes that distinction relevant.

**Implication for the original paper (S2).** The volumetric outcomes in [1] were divided by ICV, bringing many values onto small numerical scales. This raised a question about whether the historical routine's fixed numerical tolerance could itself distort inference after transformation. S2 did not demonstrate a scale-related change in false-positive rates under the tested normal-data conditions. It therefore does not support criticizing the paper on that specific basis. Whether volume/ICV is the appropriate biological estimand, including its assumption of proportional scaling, remains a separate modeling question.

S3 default rejection was 56.519%, 92.142% and 99.950% for shifts of 0.3, 0.5 and 0.8 SD. Corresponding pooled F rates were 54.355%, 93.099% and 99.986%. The direction changes with effect size. Higher rejection at the weakest alternative does not establish greater discrimination at a common false-positive rate. The comparison establishes neither equivalence nor noninferiority.

**Implication for the original paper (S3).** The positive controls demonstrate that the reconstructed procedure can detect planted group differences of sufficient magnitude. They do not provide evidence that the original paper's reported differences are absent. They also cannot establish a power advantage for an uncalibrated test: a higher detection rate is not compelling when it has a higher false-positive rate under the null. Reanalysis should preserve power while establishing comparable type-I error, so both false discoveries and missed genuine differences are considered.

### 3.3 Holm adjustment

Holm’s strong FWER guarantee requires valid true-null *p*-values and does not require independence between outcomes [6]. Here the historical inputs failed to deliver nominal family control even in group-only settings where the null outcomes were exchangeable.

**Table 3. Empirical Holm FWER (%). Each procedure has 10,000 trials per cell. Parentheses give pointwise 95% Wilson intervals for all-null cells. Sparse columns count errors only on the remaining true nulls.**

| Family / ρ | All-null default | All-null plus-one | Sparse default | Sparse plus-one |
|---|---:|---:|---:|---:|
| 51 / .30 | 29.72 (28.83–30.62) | 3.79 (3.43–4.18) | 28.87 | 4.31 |
| 51 / .45 | 23.72 (22.90–24.56) | 2.98 (2.66–3.33) | 22.92 | 3.33 |
| 51 / .60 | 18.40 (17.65–19.17) | 1.93 (1.68–2.22) | 18.02 | 2.28 |
| 68a / .30 | 34.59 (33.66–35.53) | 3.58 (3.23–3.96) | 33.51 | 3.49 |
| 68a / .45 | 27.29 (26.43–28.17) | 2.95 (2.64–3.30) | 26.99 | 3.38 |
| 68a / .60 | 20.15 (19.38–20.95) | 1.93 (1.68–2.22) | 20.78 | 2.40 |
| 68b / .30 | 34.55 (33.62–35.49) | 3.38 (3.04–3.75) | 33.66 | 3.70 |
| 68b / .45 | 27.80 (26.93–28.69) | 2.91 (2.60–3.26) | 25.86 | 3.07 |
| 68b / .60 | 21.01 (20.22–21.82) | 2.27 (2.00–2.58) | 20.61 | 2.16 |

All nine default all-null intervals exceed 5%. The range, 18.40–34.59%, is about 3.7–6.9 times nominal. All nine corresponding reference intervals lie below 5%. Correlation and discrete cutoffs can make valid Holm tests conservative. The key comparison is therefore with the nominal bound itself, not just with the lower reference rates. In an all-null family any Holm rejection requires the smallest raw value to pass the first threshold. The very small historical values in M1 are relevant to that event. S4 does not estimate the published family error rate or evaluate the stricter Ca setting.

In the sparse arms, mean planted discoveries per family ranged from 4.6752 to 4.6846 of 5 with defaults and 4.3590 to 4.3657 with the reference. For six planted outcomes the ranges were 5.5835–5.5989 and 5.0027–5.0142. The historical procedure found more planted outcomes while also rejecting more true nulls. The archive stores totals rather than joint family-by-family decision records. It does not support recovering paired S4 discordances from the marginal FWER counts.

**Implication for the original paper.** This is the most direct challenge to the published multiple-comparison analysis. The authors applied Holm adjustment to the volume, thickness and surface-area families and interpreted the surviving comparisons as statistically significant [1, Tables 2–4]. In all nine simulated all-null families of the same sizes, the reconstructed default procedure exceeded the intended 5% family-wise error bound, sometimes by nearly sevenfold, despite applying Holm. Under sparse alternatives, additional discoveries came with substantially more false discoveries. Holm itself is not defective; its guarantee depends on calibrated input p-values. These results call into question the assurance provided by the published correction, and warrant recomputing the raw and adjusted values. They do not establish the actual family-wise error of the original analysis or identify which significant findings might change or which additional associations might emerge.

### 3.4 Random labels on HCP measurements

**Table 4. S5. Percent rejected at .05. Full historical rates use 1,000,000 splits per measure. Matched rates use 100,000 common splits within each row. Differences are historical minus reference in percentage points (pp).**

| Measure | Full default | Matched default | Matched plus-one | Difference (95% bound, pp) |
|---|---:|---:|---:|---:|
| Subcortical gray matter/ICV | 7.8148 | 7.829 | 5.033 | +2.796 (2.588–3.003) |
| Cortical white matter/ICV | 7.8582 | 7.942 | 5.020 | +2.922 (2.715–3.129) |
| Left thalamus/ICV | 7.6096 | 7.744 | 4.985 | +2.759 (2.553–2.965) |
| Left caudate/ICV | 7.2066 | 7.292 | 5.072 | +2.220 (2.021–2.419) |
| Right caudate/ICV | 7.2112 | 7.100 | 5.002 | +2.098 (1.902–2.294) |
| Left choroid plexus/ICV | 5.6943 | 5.767 | 5.088 | +0.679 (0.497–0.861) |
| Mean cortical thickness | 7.7050 | 7.644 | 4.922 | +2.722 (2.519–2.924) |
| Total cortical area | 7.7157 | 7.704 | 5.065 | +2.639 (2.434–2.844) |

All eight full default intervals lie above 5%, including the smallest rate for left choroid plexus (5.6491–5.7399%). Matched reference rates range from 4.922% to 5.088%. At .001, full historical rejection ranged from 0.7065% to 1.0116%, with 5,871–8,652 zeros per million. Matched reference rates ranged from 0.093% to 0.123%. Closeness in absolute terms does not establish exact calibration in each cell. Differences across measurements could reflect distributional and numerical features. S5 does not identify their cause. Repeated sampling of a finite pool can estimate conditional randomization probabilities precisely without adding independent people or estimating population associations.

**Implication for the original paper.** Several of the measurements studied in S5, including subcortical gray matter/ICV, total cortical white matter/ICV, and left thalamus/ICV, are among those reported as significant in [1, Table 2]. By assigning artificial group labels to genuine HCP values, S5 tests the statistical procedure while removing the original group membership from the comparison. Rejection above 5% for all eight measures shows that the problem is not confined to artificial Gaussian data. It can appear with real morphological measurements as well. The paper's descriptive means and directions are not invalidated by this negative control, but the strength of their reported inferential support must be reassessed. Random-label calibration cannot determine which originally significant comparisons would survive or which previously nonsignificant comparisons might become significant.

## 4. Implications for reanalysis

The first question is whether the reported significance levels are reproducible. A reanalysis should provide the original package and R versions, full calls, factor coding, complete-case rules, seeds and random-number settings, iteration and exceedance counts, unrounded raw values, membership of each correction family and the exact adjusted vector. Saving each fitted result once would simplify this audit. Display conventions for very small values should be documented.

The second question is whether the tests target the intended null. A group coefficient conditional on covariates need not vanish under the same conditions as a marginal mean difference. Exchange of raw labels or responses need not preserve a conditional null. The reanalysis should inspect residual variance, covariate overlap, the available family identifiers and any matching constraints. Candidate procedures include a nuisance-aware GLM resampling method with justified exchangeability blocks and variance treatment [7], or an appropriate heteroskedasticity- or cluster-robust model. Their calibration should be checked for the actual design, including the matched subset. A permutation budget should be justified by precision near the relevant multiplicity cutoffs. A fixed budget or a sequential procedure with demonstrated error control should be specified in advance.

The third question concerns the quantities being compared. A volume/ICV ratio targets relative volume and assumes proportional scaling if intended to remove head-size dependence. Models including ICV directly or allowing allometry can assess sensitivity to that assumption. Adjustment for education and income also changes the comparison. Reporting raw and conditional estimates with confidence intervals would make these distinctions visible. Calibration experiments cannot decide the appropriate scientific estimand or establish causal explanations.

The discussion and conclusion of [1] suggest that social and environmental experiences may help explain the observed morphological differences. The analysis compares self-identified groups conditional on selected covariates; it does not separately identify those proposed mechanisms or test competing genetic, environmental and developmental explanations. Accordingly, the empirical association, the significance assigned to it and its causal interpretation should be evaluated separately. A persuasive reanalysis should disclose why each covariate is included, whether it is plausibly a confounder or lies on a pathway of interest, and how the estimates change across justified alternative specifications. This would test how sensitive the reported differences and their interpretation are to the selected covariates.

## 5. Limitations and conclusion

The evidence is strongest for the specific historical implementation under the tested designs. The benchmark and S4 simplify the model substantially. S1c addresses nuisance adjustment in one synthetic design. S1d uses a particular cluster layout, and S5 tests random allocation rather than the original observational labels. None reconstructs the study’s full joint distribution. Strong signals could remain significant after recalculation; other associations might lose or gain statistical significance. Neither the observed rejection frequencies nor their ratios to nominal are estimates of the fraction of false discoveries in the paper.

Three findings warrant re-estimation: the unresolved tolerance discrepancy, the limited information in very small printed values, and error rates above nominal in exchangeable null experiments even after Holm adjustment. The appropriate next step is to reassess the original test statistics with documented and validated methods. In particular, a reanalysis should determine whether genuine group associations were attenuated or missed by the original specification. The audit cannot quantify the actual differences or establish their causes without the original data.

## Reproducibility and data availability

The [public audit repository](https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit) contains primary benchmark code and an earlier secondary design [5]. The cited primary results file and complete run-specific seed and tally ledger were unavailable for this review. The earlier registration and A6 constants report the same benchmark values. Their agreement does not independently verify the primary run.

The original 27 December 2026 A6 archive `checkpoint-460-0a73ec71206b.zip` has SHA-256 `dabde5a4ed2763dc1d039bae45e54b05c92944fd1842cc30d0c1fcdb8a93ec54`. It includes 956 manifest-listed files plus the manifest, with 460 aggregate chunks and their receipts. It excludes participant records and the original restricted variables. The archive integrity was verified, and the counts were pooled separately against the Python and R summaries. A Windows replay using R 3.6.3 and lmPerm 2.1.0 matched the Debian S2 scale-1 first chunk across 25 identity and tally fields for 10,000 replicates, excluding elapsed time and run identifier. This is one same-seed check, not a second independent simulation suite. Checksums establish consistency rather than computational correctness or execution history. The [public A6 evidence package](https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/tree/main/a6-final-2026-12-27) includes the source, unchanged aggregate chunks and receipts, the original archive manifest, and independent summaries. Nine members have limited public-release redactions: two machine-local configuration paths and seven documentation, comment or diagnostic-message wording changes. The public evidence ZIP is not byte-identical to the original checkpoint and is not a restart image. The release documentation identifies all redactions and provides public checksums.

**Data availability update (28 December 2026).** The exact S5 derived input is now published separately as [data/s5-measures.csv](../data/s5-measures.csv) under the HCP Open Access Data Use Terms. Its SHA-256 matches the input fingerprint recorded in the completed A6 run manifest. The [input provenance](../data/README.md) documents the canonical FreeSurfer extraction, header normalization and independent comparison of all 8,904 values. The original checkpoint, aggregate chunks and scientific results remain unchanged.

## Acknowledgments

Data were provided [in part] by the Human Connectome Project, WU-Minn Consortium (Principal Investigators: David Van Essen and Kamil Ugurbil; 1U54MH091657) funded by the 16 NIH Institutes and Centers that support the NIH Blueprint for Neuroscience Research; and by the McDonnell Center for Systems Neuroscience at Washington University.

Separate R and Python aggregate calculations checked the results. This working paper has not been submitted to or peer reviewed by a journal.

## References

1. Atilano-Barbosa D, Barrios FA (2023). Brain morphological variability between whites and African Americans: the importance of racial identity in brain imaging research. *Frontiers in Integrative Neuroscience* 17, 1027382. [Article and tables](https://doi.org/10.3389/fnint.2023.1027382).

2. Atilano-Barbosa D. [HCP structural analysis, public R Markdown notebook](https://github.com/Daniel-atilano/HCP_structural_analysis/blob/main/HCP_racial_identity_analysis_rev.Rmd). Reviewed Git blob `74a702a6ba98baa3e4723b7c44bb9d904bd7aa7a`.

3. Wheeler B, Torchiano M (2016). *lmPerm: Permutation Tests for Linear Models*, version 2.1.0. [CRAN historical source](https://cran.r-project.org/src/contrib/Archive/lmPerm/lmPerm_2.1.0.tar.gz). See R/aovp.R, R/lmp.R, R/permtst.R and src/lmPerm.c.

4. Phipson B, Smyth GK (2010). Permutation P-values should never be zero: calculating exact P-values when permutations are randomly drawn. *Statistical Applications in Genetics and Molecular Biology* 9(1), Article 39. [DOI](https://doi.org/10.2202/1544-6115.1585).

5. [Atilano-Barbosa permutation audit](https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit). [Primary chunk harness](https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/blob/main/confirmatory/run-chunk.R), [stream driver](https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/blob/main/confirmatory/run-stream2.sh), [earlier secondary design through A3](https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/blob/main/atilano-barbosa-permutation-audit/REGISTRATION.md). The [published A6 evidence package](https://github.com/ClinicalSuppression/atilano-barbosa-permutation-audit/tree/main/a6-final-2026-12-27) includes REGISTRATION.md, R/common.R, R/chunk-lib.R, R/parse-fs.R and work/plan.csv.

6. Holm S (1979). A simple sequentially rejective multiple test procedure. *Scandinavian Journal of Statistics* 6, 65–70. [JSTOR](https://www.jstor.org/stable/4615733).

7. Winkler AM, Ridgway GR, Webster MA, Smith SM, Nichols TE (2014). Permutation inference for the general linear model. *NeuroImage* 92, 381–397. [DOI](https://doi.org/10.1016/j.neuroimage.2014.01.060).
