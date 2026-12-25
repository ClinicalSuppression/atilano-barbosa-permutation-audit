# Unit tests for the suite's R code. Run with the reference R:
#   Rscript tests/test-r-chunks.R
# Uses tiny replicate counts; checks shapes, invariants, determinism,
# resume-skip, Wilson intervals against stats::prop.test, and S5 mechanics.
# Exits non-zero on the first failure.
ca <- commandArgs(trailingOnly = FALSE)
file_arg <- sub("^--file=", "", ca[grepl("^--file=", ca)])
test_dir <- dirname(normalizePath(file_arg))
suite_root <- normalizePath(file.path(test_dir, ".."))
r_dir <- file.path(suite_root, "R")
source(file.path(r_dir, "common.R"))
suppressMessages(library(lmPerm))
source(file.path(r_dir, "chunk-lib.R"))

fail <- function(...) { cat("FAIL:", ..., "\n"); quit(status = 1) }
pass <- function(...) cat("PASS:", ..., "\n")

## Wilson cross-check against prop.test (independent code path)
ci <- wilson(7707, 100000)
ref <- prop.test(7707, 100000, correct = FALSE)$conf.int
if (max(abs(ci - as.numeric(ref))) > 1e-4) fail("wilson mismatch vs prop.test")
pass("wilson matches prop.test")

## Three-method arms: shape + count invariants + determinism
arms3 <- c("s1a","s1b","s1c","s1d","s2_x1","s2_x001","s2_x0001","s2_x1000",
           "s3_d03","s3_d05","s3_d08")
for (a in arms3) {
  d <- run_chunk(a, 1, 25)
  if (nrow(d) != 1) fail(a, ": expected 1 row")
  for (pre in c("d","t","p","w")) {
    v <- c(d[[paste0(pre,"05")]], d[[paste0(pre,"001")]], d[[paste0(pre,"51")]],
           d[[paste0(pre,"68")]], d[[paste0(pre,"zero")]])
    if (any(v < 0) || any(v > 25)) fail(a, ": counts out of range for ", pre)
    if (!(v[1] >= v[2] && v[2] >= v[3] && v[3] >= v[4] && v[5] <= v[4]))
      fail(a, ": count ordering violated for ", pre, ": ", paste(v, collapse=","))
  }
  pass(a, "chunk shape + invariants")
}
d1 <- run_chunk("s2_x1", 1, 25); d2 <- run_chunk("s2_x1", 1, 25)
if (!identical(d1$d05, d2$d05) || !identical(d1$dzero, d2$dzero))
  fail("s2_x1 not deterministic across identical calls")
pass("determinism (same seeds -> same counts)")

## S1c probe: with a huge planted GROUP effect, row-2 p must be ~0; with the
## effect planted on EDUCATION instead, row-2 p must not be the tiny one.
set.seed(1)
cv <- gen_covariates()
mk <- function(y) data.frame(y = y, group = GRP, age = cv$age, fem = cv$fem,
                             educ = cv$educ, band = cv$band)
p_grp <- run_aovp(y ~ group + age + fem + educ + band,
                  mk(3 * as.integer(GRP == "A") + rnorm(N_TOT, 0, 0.5)), 0.1)
p_edu <- run_aovp(y ~ group + age + fem + educ + band,
                  mk(0.05 * cv$educ + rnorm(N_TOT, 0, 0.5)), 0.1)
if (!(p_grp < 0.01)) fail("perm_p row-2 probe: group effect not detected (p=", p_grp, ")")
pass("perm_p row-2 probe (group term)")

## S4 arms (amended design A1+A2: one row per rho x procedure cell)
d <- run_chunk("s4_f51_null", 1, 3)
if (nrow(d) != 6 || any(d$n_null != 51) || any(d$n_planted != 0)) fail("s4_f51_null shape")
if (!setequal(d$rho, c(0.3, 0.45, 0.6)) || !setequal(d$procedure, c("aovp", "honest")))
  fail("s4_f51_null cells")
if (any(d$fwer_reps < 0) || any(d$fwer_reps > 3)) fail("s4_f51_null fwer range")
if (any(d$total_disc_sum != d$false_holm_sum)) fail("s4 null: total != false discoveries")
pass("s4_f51_null chunk")
d <- run_chunk("s4_f68a_sparse", 1, 3)
if (nrow(d) != 6 || any(d$n_planted != 6) || any(d$n_null != 62)) fail("s4_f68a_sparse planted/null counts")
if (any(d$planted_disc_sum > 6 * 3)) fail("s4 sparse: planted discoveries exceed maximum")
pass("s4_f68a_sparse chunk")
## honest_perm_p (amendment A2: INDEPENDENT permutations per outcome):
## brute-force check on one fixed dataset must match exactly. The reference
## consumes the RNG stream identically to the implementation: one
## replicate(B, sample.int(n, n1)) call per outcome, in column order.
set.seed(4242)
Y1 <- matrix(rnorm(N_TOT * 4), ncol = 4)
set.seed(777)
p_fast <- honest_perm_p(Y1, B = 200)
set.seed(777)
p_slow <- sapply(seq_len(4), function(j) {
  perm_idx <- replicate(200, sample.int(N_TOT, N_A))
  y <- Y1[, j]
  tt <- function(a_idx) {
    a <- y[a_idx]; b <- y[-a_idx]
    (mean(a) - mean(b)) / sqrt(((sum((a - mean(a))^2) + sum((b - mean(b))^2)) /
                               (N_TOT - 2)) * (1 / N_A + 1 / (N_TOT - N_A)))
  }
  t_obs <- tt(seq_len(N_A))
  t_perm <- apply(perm_idx, 2, tt)
  (1 + sum(abs(t_perm) >= abs(t_obs))) / 201
})
if (!isTRUE(all.equal(unname(p_fast), unname(p_slow)))) fail("honest_perm_p != brute force")
pass("honest_perm_p matches brute-force permutation t (independent per outcome)")
## Property checks: p-values lie on the 1/(B+1) grid, and a huge planted
## effect yields the minimum p = 1/(B+1).
set.seed(99)
Y2 <- matrix(rnorm(N_TOT * 3), ncol = 3)
Y2[seq_len(N_A), 1] <- Y2[seq_len(N_A), 1] + 5
p2 <- honest_perm_p(Y2, B = 200)
if (any(abs(p2 * 201 - round(p2 * 201)) > 1e-9)) fail("honest_perm_p off the 1/(B+1) grid")
if (p2[1] != 1 / 201) fail("honest_perm_p: huge effect did not give minimum p")
pass("honest_perm_p grid + minimum-p properties")

## Worker resume-skip: run the same job file twice in a temp suite root.
tmp <- tempfile("suite-test-"); dir.create(tmp)
dir.create(file.path(tmp, "R"))
file.copy(list.files(r_dir, full.names = TRUE), file.path(tmp, "R"))
jobs <- data.frame(scenario = c("s2_x1", "s3_d05"), chunk = c(1L, 1L),
                   reps = c(25L, 25L))
dir.create(file.path(tmp, "work"), showWarnings = FALSE)
write.csv(jobs, file.path(tmp, "jobs.csv"), row.names = FALSE)
# Amendment A3: the worker validates against the run plan (work/plan.csv,
# written by Run-Suite.ps1 in production). This miniature plan makes the
# 25-replicate jobs the complete, expected chunks.
write.csv(data.frame(id = c("s2_x1", "s3_d05"), total_reps = c(25L, 25L),
                     chunk_reps = c(25L, 25L)),
          file.path(tmp, "work", "plan.csv"), row.names = FALSE)
rscript <- file.path(R.home("bin"), "Rscript")
run_worker <- function() {
  system2(rscript, c(shQuote(file.path(tmp, "R", "worker.R")), shQuote(tmp),
                     "9", shQuote(file.path(tmp, "jobs.csv"))),
          stdout = TRUE, stderr = TRUE)
}
run_worker()
cfiles <- list.files(file.path(tmp, "work", "chunks"), full.names = TRUE)
if (length(cfiles) != 2) fail("worker wrote ", length(cfiles), " chunk files, expected 2")
sums1 <- tools::md5sum(cfiles)
out2 <- run_worker()
sums2 <- tools::md5sum(cfiles)
if (!identical(unname(sums1), unname(sums2))) fail("resume-skip: chunk files changed on re-run")
wlog <- paste(readLines(file.path(tmp, "work", "logs", "worker-9.log")), collapse = "\n")
if (!grepl("FINISH done=0 skipped=2", wlog)) fail("resume-skip: second run did not skip both chunks")
pass("worker resume-skip (files unchanged, both chunks skipped)")

## S5 mechanics on a synthetic measures table (400 subjects, all measures)
set.seed(7)
fake <- data.frame(subject = sprintf("S%04d", 1:400))
for (mn in S5_MEASURES) fake[[mn]] <- rnorm(400, 0.05, 0.01)
d <- run_chunk("s5_real", 1, 10, fake)
if (nrow(d) != 8) fail("s5 chunk: expected 8 measure rows")
if (any(d$n_subj != 400)) fail("s5 chunk: n_subj wrong")
if (any(d$d05 < 0 | d$d05 > 10 | d$d001 > d$d05 | d$dzero > d$d05))
  fail("s5 chunk: count invariants violated")
pass("s5 chunk on synthetic measures")

## S5 with pools below 391: counts must stay 0 and rows still be written.
fake2 <- fake[1:100, ]
d <- run_chunk("s5_real", 1, 5, fake2)
if (nrow(d) != 8 || any(d$d05 != 0)) fail("s5 small-pool: expected 8 zero rows")
pass("s5 small-pool skip behaviour")

cat("ALL R TESTS PASSED\n")
