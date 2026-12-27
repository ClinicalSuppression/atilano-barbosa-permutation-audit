# Chunk runners for the HCP secondary suite. Each function runs ONE chunk of
# ONE arm and returns a data.frame ready to be written as the chunk CSV.
# Design and seeds: ../REGISTRATION.md. Sourced by worker.R (needs common.R
# and lmPerm already loaded).

## ---------- S1c covariate DGP (paper's Table 1; correction-audit DGP) ----
INC_MID <- c(5, 15, 25, 35, 45, 62.5, 87.5, 125)
AA_INC <- c(7, 10, 9, 10, 5, 8, 1, 6); W_INC <- c(12, 22, 34, 32, 39, 76, 53, 67)

gen_covariates <- function() {
  n <- N_TOT; i1 <- seq_len(n) <= N_A   # first 56 subjects are group A
  age <- numeric(n); fem <- numeric(n); educ <- numeric(n); band <- integer(n)
  age[i1]  <- rnorm(N_A, 29.25, 3.62);        age[!i1]  <- rnorm(N_TOT - N_A, 29.12, 3.60)
  fem[i1]  <- rbinom(N_A, 1, 0.589);          fem[!i1]  <- rbinom(N_TOT - N_A, 1, 0.442)
  educ[i1] <- rnorm(N_A, 14.41, 1.90);        educ[!i1] <- rnorm(N_TOT - N_A, 15.15, 1.69)
  band[i1] <- sample(1:8, N_A, replace = TRUE, prob = AA_INC)
  band[!i1] <- sample(1:8, N_TOT - N_A, replace = TRUE, prob = W_INC)
  inc_mid <- INC_MID[band]
  data.frame(age = age, fem = fem, educ = educ,
             band = factor(band, levels = 1:8),
             age_z = (age - 29.14) / 3.60,
             educ_z = (educ - 15.04) / 1.72,
             inc_z = (inc_mid - 61.9) / 33.5)
}

## ---------- S1d frozen family structure ----------------------------------
# Amendment A3: the family map gets its OWN dedicated seed stream in the
# reserved structural block (881xxxxxx), outside every arm's replicate-seed
# range. The pre-A3 map seed (731399999) lay INSIDE s1d's replicate range
# (731300002..731400001) — it was exactly replicate 99,998's outcome seed
# (prior regression finding §5.2). The map generated from the new seed REPLACES the
# pre-A3 map; no s1d results exist under the old map (all partial results
# were deleted 2026-12-24), so nothing mixes. The seed-ledger test in
# tests/test-a3.R asserts every stream in the suite is disjoint.
FAMILY_SEED <- 881000001L
family_structure <- function() {
  set.seed(FAMILY_SEED)
  sizes <- integer(0); total <- 0L
  while (total < N_TOT) {
    s <- sample(1:4, 1, prob = c(0.4, 0.3, 0.2, 0.1))
    sizes <- c(sizes, s); total <- total + s
  }
  fam <- rep(seq_along(sizes), times = sizes)
  fam[seq_len(N_TOT)]
}
FAM_ID <- family_structure()
SD_FAM <- sqrt(0.3 / 0.7)   # ICC = 0.3 with residual SD 1

## ---------- S1d known-covariance oracle (amendment A3) ---------------------
# The valid reference for s1d's synthetic design: a Gaussian contrast test
# using the KNOWN covariance of the frozen DGP (residual variance 1,
# family random-intercept variance 3/7, frozen family map). For contrast
# weights w (+1/56 in group A, -1/335 in group B), the exact null variance
# of sum(w*y) is sum(w^2) + (3/7) * sum_f (sum_{i in f} w_i)^2. Neither the
# pooled-F nor the Welch test is a valid reference here — both assume
# independent subjects; they are retained as independence DIAGNOSTICS.
# This oracle exploits known simulation parameters and cannot be applied
# to the original paper's data.
S1D_W <- ifelse(GRP == "A", 1 / N_A, -1 / (N_TOT - N_A))
S1D_VF <- sum(S1D_W^2) + (3 / 7) * sum(tapply(S1D_W, FAM_ID, sum)^2)
oracle_p_s1d <- function(d) {
  2 * pnorm(-abs(sum(S1D_W * d$y)) / sqrt(S1D_VF))
}

## ---------- generic three-method chunk (S1, S2, S3) ----------------------
# gen(seed) must return a data.frame with columns y and group (factor A/B)
# plus any covariates the arm's formula needs. formula is the aovp/lm formula;
# param_p(data) returns the parametric reference p for the group term;
# welch_p(data) returns the Welch p (amendment A2, below); oracle_p(data),
# when supplied (s1d only, amendment A3), returns the known-covariance
# oracle p and is tallied into a fifth set (prefix `o`).
run_chunk_3method <- function(arm_id, chunk, reps, gen, formula, param_p,
                              welch_p = welch_p_group_only, oracle_p = NULL) {
  seed0 <- arm_row(arm_id)$seed0
  rstart <- (chunk - 1) * reps + 1
  c1 <- integer(5); c2 <- integer(5); c3 <- integer(5); c4 <- integer(5)
  c5 <- if (!is.null(oracle_p)) integer(5) else NULL
  t0 <- proc.time()[3]
  for (r in rstart:(rstart + reps - 1)) {
    set.seed(seed0 + r)
    d <- gen()
    c1 <- tally5(run_aovp(formula, d, 0.1), c1)
    c2 <- tally5(run_aovp(formula, d, 0.001), c2)
    c3 <- tally5(param_p(d), c3)
    c4 <- tally5(welch_p(d), c4)
    if (!is.null(c5)) c5 <- tally5(oracle_p(d), c5)
  }
  el <- round(proc.time()[3] - t0, 1)
  out <- data.frame(scenario = arm_id, chunk = chunk, rstart = rstart, reps = reps,
             elapsed_s = el, suite_version = SUITE_VERSION,
             d05 = c1[1], d001 = c1[2], d51 = c1[3], d68 = c1[4], dzero = c1[5],
             t05 = c2[1], t001 = c2[2], t51 = c2[3], t68 = c2[4], tzero = c2[5],
             p05 = c3[1], p001 = c3[2], p51 = c3[3], p68 = c3[4], pzero = c3[5],
             w05 = c4[1], w001 = c4[2], w51 = c4[3], w68 = c4[4], wzero = c4[5],
             stringsAsFactors = FALSE)
  if (!is.null(c5)) {
    out$o05 <- c5[1]; out$o001 <- c5[2]; out$o51 <- c5[3]
    out$o68 <- c5[4]; out$ozero <- c5[5]
  }
  out
}

# Welch two-sample t-test p (unequal variances). Added as a fourth tally set
# by amendment A2. Welch corrects unequal VARIANCES; it does NOT correct
# dependence between subjects. (The A2 comment here claimed Welch "is" the
# valid reference under s1d's family dependence — that claim was wrong and
# is corrected by amendment A3: under family dependence both pooled-F and
# Welch are independence diagnostics only; the valid s1d reference is the
# known-covariance oracle above.) The pooled-F tally is likewise retained
# as a diagnostic contrast.
welch_p_group_only <- function(d) {
  t.test(y ~ group, data = d, var.equal = FALSE)$p.value
}
# S1c has covariates; the natural Welch analogue is the group coefficient of
# the covariate model with HC2 heteroskedasticity-consistent standard errors
# (sandwich::vcovHC). sandwich is NOT available in the suite's pinned
# environment (Setup.ps1 installs lmPerm only; verified absent in the
# reference R 3.6.3 environment, 2026-12-24), so the S1c Welch tally is the
# raw two-group Welch contrast on y, ignoring covariates. It references the
# raw MARGINAL group contrast only — whose null is false by construction
# in s1c (the covariate distributions differ by group and the covariates
# affect y) — and is NOT covariate-adjusted. Amendment A3: this tally is
# DESCRIPTIVE ONLY for s1c; the aggregator never scores it as a
# calibration reference and never computes an excess against it. The s1c
# calibration reference is the adjusted OLS group-coefficient test
# (param_p_s1c).
welch_p_s1c <- welch_p_group_only

param_p_group_only <- function(d) {
  pf <- summary(lm(y ~ group, data = d))$fstatistic
  pf(pf[1], pf[2], pf[3], lower.tail = FALSE)
}

gen_s1a <- function() data.frame(y = c(rnorm(N_A, 0, 1.5), rnorm(N_TOT - N_A, 0, 1.0)), group = GRP)
gen_s1b <- function() data.frame(y = c(rnorm(N_A, 0, 1.0), rnorm(N_TOT - N_A, 0, 1.5)), group = GRP)
gen_s1c <- function() {
  cv <- gen_covariates()
  y <- 0.30 * cv$age_z + 0.40 * cv$fem + 0.25 * cv$educ_z + 0.25 * cv$inc_z +
       rnorm(N_TOT, 0, 0.85)
  data.frame(y = y, group = GRP, age = cv$age, fem = cv$fem,
             educ = cv$educ, band = cv$band)
}
gen_s1d <- function() {
  u <- rnorm(length(unique(FAM_ID)), 0, SD_FAM)
  data.frame(y = u[FAM_ID] + rnorm(N_TOT, 0, 1), group = GRP)
}
gen_null <- function() data.frame(y = rnorm(N_TOT), group = GRP)

param_p_s1c <- function(d) {
  d$g01 <- as.integer(d$group == "A")
  s <- summary(lm(y ~ g01 + age + fem + educ + band, data = d))$coefficients
  unname(s["g01", 4])
}

## ---------- S4 chunk ------------------------------------------------------
# Amended design (2026-12-24, REGISTRATION.md amendments A1 + A2): S4 now implements
# correction-audit T5(b) as originally registered. Each chunk runs `reps`
# replicates at EACH of rho in {0.3, 0.45, 0.6}; every replicate is tested by
# BOTH procedures: (a) the paper's procedure (aovp defaults, Ca = 0.1) and
# (b) an honest permutation test (plus-one counting, fixed 5,000 independent
# label permutations, pooled two-sample t statistic). Sparse arms plant
# d = 0.65 on the first floor(0.1 * m) outcomes. One output row per
# (rho, procedure); `reps` in each row is the replicate count for that cell.

S4_RHOS <- c(0.3, 0.45, 0.6)
S4_B <- 5000L

# Honest permutation p-values for every column of Y (subjects x outcomes)
# against the fixed group split (first N_A rows = group A). Amendment A2
# (2026-12-24) supersedes A1's joint scheme: EACH outcome gets its own
# independently drawn set of B label permutations (one
# replicate(B, sample.int(n, n1)) call per outcome, in column order, and no
# other RNG use in this function — the brute-force test in tests/ consumes
# the RNG stream identically and must match exactly). Permuted group-A sums
# are computed per outcome by direct indexing (the n1 x B matrix of permuted
# group-A values), avoiding a dense B x n permutation matrix. Plus-one
# counting: p = (1 + #{|t_perm| >= |t_obs|}) / (B + 1), minimum p = 1/(B+1).
# For fixed group sizes and total variation, |pooled t| ranks partitions
# in precisely the same order as the absolute group contrast (including
# constant responses; every partition ties). Center first to avoid
# catastrophic cancellation in squared sums from large level offsets.
honest_perm_p <- function(Y, B = S4_B) {
  vapply(seq_len(ncol(Y)), function(j)
    (1 + perm_exceed_count(Y[,j],B)) / (B+1), numeric(1))
}

run_chunk_s4 <- function(arm_id, chunk, reps) {
  seed0 <- arm_row(arm_id)$seed0
  rstart <- (chunk - 1) * reps + 1
  m <- if (grepl("f51", arm_id)) 51L else 68L
  sparse <- grepl("sparse", arm_id)
  n_planted <- if (sparse) floor(0.1 * m) else 0L
  n_null <- m - n_planted
  procs <- c("aovp", "honest")
  acc <- list()
  for (rho in S4_RHOS) for (pr in procs)
    acc[[paste(rho, pr)]] <- c(fwer = 0L, false = 0L, planted = 0L, total = 0L)
  t0 <- proc.time()[3]
  for (r in rstart:(rstart + reps - 1)) {
    set.seed(seed0 + r)
    for (rho in S4_RHOS) {
      sq_rho <- sqrt(rho); sq_1mrho <- sqrt(1 - rho)
      u <- rnorm(N_TOT)
      Y <- sq_rho * u + sq_1mrho * matrix(rnorm(N_TOT * m), nrow = N_TOT, ncol = m)
      if (n_planted > 0)
        Y[seq_len(N_A), seq_len(n_planted)] <- Y[seq_len(N_A), seq_len(n_planted)] + 0.65
      p_aovp <- numeric(m)
      for (j in seq_len(m)) {
        d <- data.frame(y = Y[, j], group = GRP)
        p_aovp[j] <- run_aovp(y ~ group, d, 0.1)
      }
      p_list <- list(aovp = p_aovp, honest = honest_perm_p(Y))
      for (pr in procs) {
        pa <- p.adjust(p_list[[pr]], method = "holm")
        sig <- pa < .05
        false_holm <- if (n_planted > 0) sum(sig[(n_planted + 1):m]) else sum(sig)
        a <- acc[[paste(rho, pr)]]
        if (false_holm > 0) a["fwer"] <- a["fwer"] + 1L
        a["false"] <- a["false"] + false_holm
        if (n_planted > 0) a["planted"] <- a["planted"] + sum(sig[seq_len(n_planted)])
        a["total"] <- a["total"] + sum(sig)
        acc[[paste(rho, pr)]] <- a
      }
    }
  }
  el <- round(proc.time()[3] - t0, 1)
  rows <- lapply(names(acc), function(k) {
    parts <- strsplit(k, " ", fixed = TRUE)[[1]]
    a <- acc[[k]]
    data.frame(scenario = arm_id, chunk = chunk, rstart = rstart, reps = reps,
               elapsed_s = el, suite_version = SUITE_VERSION,
               rho = as.numeric(parts[1]), procedure = parts[2],
               fwer_reps = unname(a["fwer"]), false_holm_sum = unname(a["false"]),
               planted_disc_sum = unname(a["planted"]),
               total_disc_sum = unname(a["total"]),
               n_null = n_null, n_planted = n_planted,
               stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

## ---------- S5 chunk ------------------------------------------------------
S5_MEASURES <- c("subcort_gm_icv", "cort_wm_icv", "thalamus_l_icv",
                 "caudate_l_icv", "caudate_r_icv", "choroid_l_icv",
                 "mean_thickness", "total_area")

# Paired-reference design (amendment A3): the first S5_PAIRED_PER_CHUNK
# replicates of every s5 chunk are PAIRED — on the SAME 56/335 assignment
# that aovp just tested, an independent-uniform-permutation reference
# (B = 5000, plus-one counting, mean-difference statistic) is also run,
# and the four-way outcome (both reject / aovp only / reference only /
# neither) is tallied at .05 and .001. At the registered scale (100
# chunks) this gives the registered 100,000 paired splits per eligible
# measure; that total is PROVISIONAL pending the blinded timing pilot
# (REGISTRATION.md A3). Which replicates are paired is fixed by position
# (first in chunk), independent of any outcome. The reference's
# permutation draws use their own dedicated stream (S5_PAIR_SEED0 block,
# 8811xxxxx — disjoint from every other stream; asserted in tests):
# seed = S5_PAIR_SEED0 + (r-1)*8 + (measure_index-1), set immediately
# before that measure's reference draws. RNG consumption order within a
# replicate is frozen as implemented here: per measure, in S5_MEASURES
# order — assignment draw (main stream), aovp, then (paired replicates
# only) the seeded reference draws.
S5_PAIR_SEED0 <- 881100001L
S5_PAIRED_PER_CHUNK <- 1000L
S5_PAIR_B <- 5000L

# Independent-uniform-permutation reference p for one assigned split:
# v holds the 391 selected values in assignment order (first N_A = group
# A). Mean-difference statistic; plus-one counting. Draws B independent
# uniform N_A-subsets of positions (the caller seeds the stream).
s5_ref_p <- function(v, B = S5_PAIR_B) (1 + perm_exceed_count(v,B))/(B+1)

# Keep the historical stream authoritative. A seeded reference must not
# perturb subsequent historical splits or tests, even on an error.
with_reference_seed <- function(seed, expr) {
  had <- exists(".Random.seed", envir=.GlobalEnv, inherits=FALSE)
  saved <- if (had) get(".Random.seed",envir=.GlobalEnv) else NULL
  on.exit(if(had) assign(".Random.seed",saved,envir=.GlobalEnv)
          else if(exists(".Random.seed",envir=.GlobalEnv,inherits=FALSE))
            rm(".Random.seed",envir=.GlobalEnv),add=TRUE)
  set.seed(seed)
  force(expr)
}

# Schema and eligibility are checked before using a private cache.
validate_measures <- function(df, require_eligible=TRUE) {
  if (!is.data.frame(df) || nrow(df)==0L ||
      !identical(names(df),c("subject",S5_MEASURES))) stop("invalid S5 cache schema")
  ids <- as.character(df$subject)
  if (anyNA(ids) || any(!nzchar(trimws(ids))) || any(ids!=trimws(ids)) || anyDuplicated(ids))
    stop("invalid or duplicate S5 subject keys")
  for (mn in S5_MEASURES) {
    v <- df[[mn]]
    # read.csv can infer logical when a complete column is NA.
    if (is.logical(v)&&all(is.na(v))) v <- as.numeric(v)
    if (!is.numeric(v)||any(is.nan(v))||any(!is.na(v)&(!is.finite(v)|v<0)))
      stop("invalid numeric measure: ",mn)
    df[[mn]] <- v
  }
  if (require_eligible && !any(vapply(df[S5_MEASURES],function(v) sum(!is.na(v))>=N_TOT,logical(1))))
    stop("no eligible S5 measure has 391 subjects")
  df
}

read_measures <- function(path, require_eligible=TRUE) {
  widths<-count.fields(path,sep=",",quote='"',comment.char="",blank.lines.skip=TRUE)
  if(length(widths)<2L||anyNA(widths)||any(widths!=9L))stop("malformed S5 cache row width")
  validate_measures(read.csv(path,stringsAsFactors=FALSE,check.names=FALSE,
    colClasses=c("character",rep("numeric",length(S5_MEASURES)))),require_eligible)
}

# measures: data.frame with a subject column and one column per measure
# (NA allowed). Returns one row per testable measure.
run_chunk_s5 <- function(arm_id, chunk, reps, measures, paired_per_chunk=S5_PAIRED_PER_CHUNK, timing_callback=NULL) {
  measures <- validate_measures(measures)
  if (!is.numeric(paired_per_chunk)||length(paired_per_chunk)!=1||!is.finite(paired_per_chunk)||paired_per_chunk!=floor(paired_per_chunk)||paired_per_chunk<0||paired_per_chunk>S5_PAIRED_PER_CHUNK) stop("invalid paired test budget")
  seed0 <- arm_row(arm_id)$seed0
  rstart <- (chunk - 1) * reps + 1
  acc <- list()
  for (mn in S5_MEASURES) {
    v <- measures[[mn]]
    ok <- !is.na(v)
    acc[[mn]] <- list(n = sum(ok), pool = v[ok], d05 = 0L, d001 = 0L, dzero = 0L,
                      paired_n = 0L,
                      b05 = 0L, a05 = 0L, r05 = 0L, n05 = 0L,
                      b001 = 0L, a001 = 0L, r001 = 0L, n001 = 0L)
  }
  n_paired <- min(reps, paired_per_chunk)
  t0 <- proc.time()[3]
  pair_elapsed <- if(n_paired==0L) 0 else NA_real_
  for (r in rstart:(rstart + reps - 1)) {
    set.seed(seed0 + r)
    paired <- (r - rstart + 1) <= n_paired
    for (j in seq_along(S5_MEASURES)) {
      mn <- S5_MEASURES[j]
      a <- acc[[mn]]
      if (a$n < N_TOT) next
      idx <- sample(a$n, N_TOT)             # first 56 drawn = group A
      vals <- a$pool[idx]
      d <- data.frame(y = vals, group = GRP)
      p <- run_aovp(y ~ group, d, 0.1)
      if (p < .05) a$d05 <- a$d05 + 1L
      if (p < .001) a$d001 <- a$d001 + 1L
      if (p == 0) a$dzero <- a$dzero + 1L
      if (paired) {
        p_ref <- with_reference_seed(S5_PAIR_SEED0 + (r - 1) * length(S5_MEASURES) + (j - 1),
                                     s5_ref_p(vals))
        a$paired_n <- a$paired_n + 1L
        ra <- p < .05; rr <- p_ref < .05
        if (ra && rr) a$b05 <- a$b05 + 1L else if (ra) a$a05 <- a$a05 + 1L
        else if (rr) a$r05 <- a$r05 + 1L else a$n05 <- a$n05 + 1L
        ra <- p < .001; rr <- p_ref < .001
        if (ra && rr) a$b001 <- a$b001 + 1L else if (ra) a$a001 <- a$a001 + 1L
        else if (rr) a$r001 <- a$r001 + 1L else a$n001 <- a$n001 + 1L
      }
      acc[[mn]] <- a
    }
    if(r-rstart+1L==n_paired) pair_elapsed<-proc.time()[3]-t0
  }
  elapsed<-proc.time()[3]-t0
  if(!is.null(timing_callback))timing_callback(c(paired_s=unname(pair_elapsed),remainder_s=max(0,elapsed-pair_elapsed),total_s=unname(elapsed)))
  el <- round(elapsed, 1)
  rows <- lapply(S5_MEASURES, function(mn) {
    a <- acc[[mn]]
    data.frame(scenario = arm_id, chunk = chunk, rstart = rstart, reps = reps,
               elapsed_s = el, suite_version = SUITE_VERSION,
               measure = mn, n_subj = a$n,
               d05 = a$d05, d001 = a$d001, dzero = a$dzero,
               paired_n = a$paired_n,
               pr05_both = a$b05, pr05_aovp_only = a$a05,
               pr05_ref_only = a$r05, pr05_neither = a$n05,
               pr001_both = a$b001, pr001_aovp_only = a$a001,
               pr001_ref_only = a$r001, pr001_neither = a$n001,
               stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

## ---------- M1 mechanism experiment (amendment A3) -------------------------
# Per replicate, ONE ideal-null dataset (N = 391, groups 56/335, standard
# normal) is generated and FIVE p-values are computed on that same dataset:
#   (i)   aovp defaults (perm="Prob", Ca = 0.1, maxIter = 5000)   [prefix a]
#   (ii)  aovp with Ca = 0.001                                    [prefix b]
#   (iii) independent uniform permutations, fixed B = 5000, raw b/B
#         counting                                                [prefix c]
#   (iv)  independent uniform permutations, fixed B = 5000,
#         plus-one counting (b+1)/(B+1)                           [prefix e]
#   (v)   parametric pooled F                                     [prefix f]
# (iii) and (iv) share the SAME permutation draws (one exceedance count
# b, two counting rules), so (iii) vs (iv) isolates the counting rule
# exactly. Registered contrasts (REGISTRATION.md A3): (iii) vs (iv)
# isolates counting; (iii)/(iv) vs (i)/(ii) reflects the historical
# sampler's dependence + adaptive stopping JOINTLY; (i) vs (ii) is the
# stopping-tolerance sensitivity. Swap-chain dependence ALONE is not
# isolated — this build contains no swap-chain tracer (stated limitation).
# Paired discordance between (i) and (iv) is tallied at .05 and .001
# (pb/pi/pv/pn = both / (i) only / (iv) only / neither).
# RNG consumption order per replicate is frozen as implemented: seed,
# rnorm outcome, aovp (i), aovp (ii), then the (iii)/(iv) permutation
# draws, then (v) (no RNG).
M1_B <- 5000L

# Exceedance count for one outcome vector under independent uniform
# permutations: pooled two-sample t statistic, B draws of a uniform
# N_A-subset (same construction as honest_perm_p, single column).
perm_exceed_count <- function(y, B = M1_B) {
  n <- length(y); n1 <- N_A
  if (n<=n1 || any(!is.finite(y)) || length(B)!=1 || !is.finite(B) ||
      B!=floor(B) || B<1) stop("invalid independent permutation arguments")
  y <- y-y[1]
  if (any(!is.finite(y))) stop("nonfinite centered response")
  tot <- sum(y)
  obs <- abs(n*sum(y[seq_len(n1)])-n1*tot)
  perm_idx <- replicate(B, sample.int(n,n1))
  perm <- abs(n*colSums(matrix(y[perm_idx],nrow=n1))-n1*tot)
  sum(perm>=obs)
}

run_chunk_m1 <- function(arm_id, chunk, reps) {
  seed0 <- arm_row(arm_id)$seed0
  rstart <- (chunk - 1) * reps + 1
  acc <- list(a = integer(5), b = integer(5), c = integer(5),
              e = integer(5), f = integer(5))
  pb05 <- 0L; pi05 <- 0L; pv05 <- 0L; pn05 <- 0L
  pb001 <- 0L; pi001 <- 0L; pv001 <- 0L; pn001 <- 0L
  t0 <- proc.time()[3]
  for (r in rstart:(rstart + reps - 1)) {
    set.seed(seed0 + r)
    d <- data.frame(y = rnorm(N_TOT), group = GRP)
    p_i <- run_aovp(y ~ group, d, 0.1)
    p_ii <- run_aovp(y ~ group, d, 0.001)
    b <- perm_exceed_count(d$y)
    p_iii <- b / M1_B
    p_iv <- (b + 1) / (M1_B + 1)
    p_v <- param_p_group_only(d)
    acc$a <- tally5(p_i, acc$a); acc$b <- tally5(p_ii, acc$b)
    acc$c <- tally5(p_iii, acc$c); acc$e <- tally5(p_iv, acc$e)
    acc$f <- tally5(p_v, acc$f)
    ra <- p_i < .05; rv <- p_iv < .05
    if (ra && rv) pb05 <- pb05 + 1L else if (ra) pi05 <- pi05 + 1L
    else if (rv) pv05 <- pv05 + 1L else pn05 <- pn05 + 1L
    ra <- p_i < .001; rv <- p_iv < .001
    if (ra && rv) pb001 <- pb001 + 1L else if (ra) pi001 <- pi001 + 1L
    else if (rv) pv001 <- pv001 + 1L else pn001 <- pn001 + 1L
  }
  el <- round(proc.time()[3] - t0, 1)
  out <- data.frame(scenario = arm_id, chunk = chunk, rstart = rstart,
                    reps = reps, elapsed_s = el, suite_version = SUITE_VERSION,
                    stringsAsFactors = FALSE)
  for (p in c("a", "b", "c", "e", "f")) {
    v <- acc[[p]]
    out[[paste0(p, "05")]] <- v[1]; out[[paste0(p, "001")]] <- v[2]
    out[[paste0(p, "51")]] <- v[3]; out[[paste0(p, "68")]] <- v[4]
    out[[paste0(p, "zero")]] <- v[5]
  }
  out$pb05 <- pb05; out$pi05 <- pi05; out$pv05 <- pv05; out$pn05 <- pn05
  out$pb001 <- pb001; out$pi001 <- pi001; out$pv001 <- pv001; out$pn001 <- pn001
  out
}

## ---------- dispatch ------------------------------------------------------
run_chunk <- function(arm_id, chunk, reps, measures = NULL) {
  switch(arm_id,
    s1a = run_chunk_3method(arm_id, chunk, reps, gen_s1a, y ~ group, param_p_group_only),
    s1b = run_chunk_3method(arm_id, chunk, reps, gen_s1b, y ~ group, param_p_group_only),
    s1c = run_chunk_3method(arm_id, chunk, reps, gen_s1c,
                            y ~ group + age + fem + educ + band, param_p_s1c,
                            welch_p = welch_p_s1c),
    s1d = run_chunk_3method(arm_id, chunk, reps, gen_s1d, y ~ group, param_p_group_only,
                            oracle_p = oracle_p_s1d),
    s2_x1    = run_chunk_3method(arm_id, chunk, reps, function() { d <- gen_null(); d }, y ~ group, param_p_group_only),
    s2_x001  = run_chunk_3method(arm_id, chunk, reps, function() { d <- gen_null(); d$y <- d$y * 0.01; d }, y ~ group, param_p_group_only),
    s2_x0001 = run_chunk_3method(arm_id, chunk, reps, function() { d <- gen_null(); d$y <- d$y * 0.001; d }, y ~ group, param_p_group_only),
    s2_x1000 = run_chunk_3method(arm_id, chunk, reps, function() { d <- gen_null(); d$y <- d$y * 1000; d }, y ~ group, param_p_group_only),
    s3_d03 = run_chunk_3method(arm_id, chunk, reps, function() data.frame(y = c(rnorm(N_A, 0.3, 1), rnorm(N_TOT - N_A, 0, 1)), group = GRP), y ~ group, param_p_group_only),
    s3_d05 = run_chunk_3method(arm_id, chunk, reps, function() data.frame(y = c(rnorm(N_A, 0.5, 1), rnorm(N_TOT - N_A, 0, 1)), group = GRP), y ~ group, param_p_group_only),
    s3_d08 = run_chunk_3method(arm_id, chunk, reps, function() data.frame(y = c(rnorm(N_A, 0.8, 1), rnorm(N_TOT - N_A, 0, 1)), group = GRP), y ~ group, param_p_group_only),
    s4_f51_null    = run_chunk_s4(arm_id, chunk, reps),
    s4_f51_sparse  = run_chunk_s4(arm_id, chunk, reps),
    s4_f68a_null   = run_chunk_s4(arm_id, chunk, reps),
    s4_f68a_sparse = run_chunk_s4(arm_id, chunk, reps),
    s4_f68b_null   = run_chunk_s4(arm_id, chunk, reps),
    s4_f68b_sparse = run_chunk_s4(arm_id, chunk, reps),
    s5_real = {
      if (is.null(measures)) stop("s5_real chunk requires the measures table")
      run_chunk_s5(arm_id, chunk, reps, measures)
    },
    m1_mech = run_chunk_m1(arm_id, chunk, reps),
    stop("no runner for arm: ", arm_id))
}
