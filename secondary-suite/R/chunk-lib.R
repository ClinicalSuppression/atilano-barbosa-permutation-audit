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
family_structure <- function() {
  set.seed(731399999)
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

## ---------- generic three-method chunk (S1, S2, S3) ----------------------
# gen(seed) must return a data.frame with columns y and group (factor A/B)
# plus any covariates the arm's formula needs. formula is the aovp/lm formula;
# param_p(data) returns the parametric reference p for the group term;
# welch_p(data) returns the Welch reference p (amendment A2, below).
run_chunk_3method <- function(arm_id, chunk, reps, gen, formula, param_p,
                              welch_p = welch_p_group_only) {
  seed0 <- arm_row(arm_id)$seed0
  rstart <- (chunk - 1) * reps + 1
  c1 <- integer(5); c2 <- integer(5); c3 <- integer(5); c4 <- integer(5)
  t0 <- proc.time()[3]
  for (r in rstart:(rstart + reps - 1)) {
    set.seed(seed0 + r)
    d <- gen()
    c1 <- tally5(run_aovp(formula, d, 0.1), c1)
    c2 <- tally5(run_aovp(formula, d, 0.001), c2)
    c3 <- tally5(param_p(d), c3)
    c4 <- tally5(welch_p(d), c4)
  }
  el <- round(proc.time()[3] - t0, 1)
  data.frame(scenario = arm_id, chunk = chunk, rstart = rstart, reps = reps,
             elapsed_s = el,
             d05 = c1[1], d001 = c1[2], d51 = c1[3], d68 = c1[4], dzero = c1[5],
             t05 = c2[1], t001 = c2[2], t51 = c2[3], t68 = c2[4], tzero = c2[5],
             p05 = c3[1], p001 = c3[2], p51 = c3[3], p68 = c3[4], pzero = c3[5],
             w05 = c4[1], w001 = c4[2], w51 = c4[3], w68 = c4[4], wzero = c4[5],
             stringsAsFactors = FALSE)
}

# Welch two-sample t-test p (unequal variances). Added as a fourth tally set
# by amendment A2: the pooled-F parametric reference assumes equal variances,
# which fails by design in the S1 stress scenarios (variance asymmetry,
# family dependence), so it is not a valid reference there; the Welch test is.
# The pooled-F tally is retained as a diagnostic contrast.
welch_p_group_only <- function(d) {
  t.test(y ~ group, data = d, var.equal = FALSE)$p.value
}
# S1c has covariates; the natural Welch analogue is the group coefficient of
# the covariate model with HC2 heteroskedasticity-consistent standard errors
# (sandwich::vcovHC). sandwich is NOT available in the suite's pinned
# environment (Setup.ps1 installs lmPerm only; verified absent in the
# reference R 3.6.3 environment, 2026-12-24), so the S1c Welch tally is the
# raw two-group Welch contrast on y, ignoring covariates. It references the
# raw group contrast only and is NOT covariate-adjusted (amendment A2).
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
honest_perm_p <- function(Y, B = S4_B) {
  n <- nrow(Y); n1 <- N_A; n2 <- n - n1
  idxA <- seq_len(n1)
  # Pooled two-sample t from group-A sums sA, sums of squares sA2, and the
  # outcome totals tot / tot2 (all scalars here; one outcome at a time).
  t_from_sums <- function(sA, sA2, tot, tot2) {
    mA <- sA / n1; mB <- (tot - sA) / n2
    ss <- (sA2 - n1 * mA^2) + ((tot2 - sA2) - n2 * mB^2)
    sp2 <- pmax(ss / (n - 2), .Machine$double.eps)
    (mA - mB) / sqrt(sp2 * (1 / n1 + 1 / n2))
  }
  p <- numeric(ncol(Y))
  for (j in seq_len(ncol(Y))) {
    y <- Y[, j]; y2 <- y * y
    tot <- sum(y); tot2 <- sum(y2)
    t_obs <- t_from_sums(sum(y[idxA]), sum(y2[idxA]), tot, tot2)
    perm_idx <- replicate(B, sample.int(n, n1))
    A <- matrix(y[perm_idx], nrow = n1)
    A2 <- matrix(y2[perm_idx], nrow = n1)
    t_perm <- t_from_sums(colSums(A), colSums(A2), tot, tot2)
    p[j] <- (1 + sum(abs(t_perm) >= abs(t_obs))) / (B + 1)
  }
  p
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
               elapsed_s = el, rho = as.numeric(parts[1]), procedure = parts[2],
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

# measures: data.frame with a subject column and one column per measure
# (NA allowed). Returns one row per testable measure.
run_chunk_s5 <- function(arm_id, chunk, reps, measures) {
  seed0 <- arm_row(arm_id)$seed0
  rstart <- (chunk - 1) * reps + 1
  acc <- list()
  for (mn in S5_MEASURES) {
    v <- measures[[mn]]
    ok <- !is.na(v)
    acc[[mn]] <- list(n = sum(ok), pool = v[ok], d05 = 0L, d001 = 0L, dzero = 0L)
  }
  t0 <- proc.time()[3]
  for (r in rstart:(rstart + reps - 1)) {
    set.seed(seed0 + r)
    for (mn in S5_MEASURES) {
      a <- acc[[mn]]
      if (a$n < N_TOT) next
      idx <- sample(a$n, N_TOT)             # first 56 drawn = group A
      d <- data.frame(y = a$pool[idx], group = GRP)
      p <- run_aovp(y ~ group, d, 0.1)
      if (p < .05) a$d05 <- a$d05 + 1L
      if (p < .001) a$d001 <- a$d001 + 1L
      if (p == 0) a$dzero <- a$dzero + 1L
      acc[[mn]] <- a
    }
  }
  el <- round(proc.time()[3] - t0, 1)
  rows <- lapply(S5_MEASURES, function(mn) {
    a <- acc[[mn]]
    data.frame(scenario = arm_id, chunk = chunk, rstart = rstart, reps = reps,
               elapsed_s = el, measure = mn, n_subj = a$n,
               d05 = a$d05, d001 = a$d001, dzero = a$dzero,
               stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

## ---------- dispatch ------------------------------------------------------
run_chunk <- function(arm_id, chunk, reps, measures = NULL) {
  switch(arm_id,
    s1a = run_chunk_3method(arm_id, chunk, reps, gen_s1a, y ~ group, param_p_group_only),
    s1b = run_chunk_3method(arm_id, chunk, reps, gen_s1b, y ~ group, param_p_group_only),
    s1c = run_chunk_3method(arm_id, chunk, reps, gen_s1c,
                            y ~ group + age + fem + educ + band, param_p_s1c,
                            welch_p = welch_p_s1c),
    s1d = run_chunk_3method(arm_id, chunk, reps, gen_s1d, y ~ group, param_p_group_only),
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
    stop("no runner for arm: ", arm_id))
}
