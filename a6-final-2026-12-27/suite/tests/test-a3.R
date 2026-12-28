# Amendment A3 tests: seed ledger, S1d oracle vs brute-force covariance,
# the chunk validator (incl. the deliberately malformed-file reproduction and
# era rejection), publish integrity, mechanism-arm invariants, S5 paired
# tallies, and aggregator refusal behaviour on invalid/incomplete sets.
# Usage: Rscript tests/test-a3.R
ca <- commandArgs(trailingOnly = FALSE)
file_arg <- sub("^--file=", "", ca[grepl("^--file=", ca)])
suite_root <- normalizePath(file.path(dirname(normalizePath(file_arg)), ".."))
r_dir <- file.path(suite_root, "R")
source(file.path(r_dir, "common.R"))
suppressMessages(library(lmPerm))
source(file.path(r_dir, "chunk-lib.R"))
source(file.path(r_dir, "validate.R"))
rscript <- file.path(R.home("bin"), "Rscript")

fail <- function(...) { cat("FAIL:", ..., "\n"); quit(status = 1) }
pass <- function(...) cat("PASS:", ..., "\n")

## ---- version identity ------------------------------------------------------
ver_file <- trimws(readLines(file.path(suite_root, "VERSION"))[1])
if (ver_file != SUITE_VERSION) fail("VERSION file ", ver_file, " != SUITE_VERSION ", SUITE_VERSION)
pass("VERSION file == SUITE_VERSION (", SUITE_VERSION, ")")

## ---- scenarios.json agrees with MANIFEST ----------------------------------
tmp_json <- tempfile(fileext = ".json")
write_scenarios_json(tmp_json)
a <- paste(readLines(tmp_json), collapse = "\n")
b <- paste(readLines(file.path(suite_root, "scenarios.json")), collapse = "\n")
if (a != b) fail("scenarios.json does not match write_scenarios_json(MANIFEST)")
pass("scenarios.json matches MANIFEST + profiles")

## ---- seed ledger: every stream disjoint ------------------------------------
ranges <- list()
for (i in seq_len(nrow(MANIFEST))) {
  ranges[[MANIFEST$id[i]]] <- c(MANIFEST$seed0[i] + 1, MANIFEST$seed0[i] + MANIFEST$total_reps[i])
}
ranges[["smoke"]] <- c(991002, 992001)
ranges[["s1d_family_map"]] <- c(FAMILY_SEED, FAMILY_SEED)
ranges[["s5_paired"]] <- c(S5_PAIR_SEED0,
                           S5_PAIR_SEED0 + (1000000 - 1) * length(S5_MEASURES) +
                             (length(S5_MEASURES) - 1))
nm <- names(ranges)
for (i in seq_along(ranges)) for (j in seq_along(ranges)) {
  if (j <= i) next
  x <- ranges[[i]]; y <- ranges[[j]]
  if (x[1] <= y[2] && y[1] <= x[2])
    fail("seed streams overlap: ", nm[i], " [", x[1], ",", x[2], "] vs ",
         nm[j], " [", y[1], ",", y[2], "]")
}
pass("seed ledger: all ", length(ranges), " streams pairwise disjoint (incl. family map and S5 pairing)")

## ---- S1d oracle vs brute-force full covariance ------------------------------
n <- N_TOT
Sig <- matrix(0, n, n)
for (i in 1:n) Sig[i, ] <- (3 / 7) * as.numeric(FAM_ID == FAM_ID[i])
diag(Sig) <- diag(Sig) + 1
vf_bf <- as.numeric(t(S1D_W) %*% Sig %*% S1D_W)
if (abs(vf_bf - S1D_VF) > 1e-10) fail("S1D_VF grouped ", S1D_VF, " vs brute force ", vf_bf)
set.seed(31337)
for (k in 1:5) {
  d <- gen_s1d()
  z <- sum(S1D_W * d$y) / sqrt(vf_bf)
  p_bf <- 2 * pnorm(-abs(z))
  if (abs(p_bf - oracle_p_s1d(d)) > 1e-10)
    fail("oracle p mismatch on dataset ", k, ": ", oracle_p_s1d(d), " vs ", p_bf)
}
pass("S1d oracle == brute-force full-covariance contrast (< 1e-10, vf and 5 datasets)")

## ---- validator: accepts genuine chunks --------------------------------------
mini <- data.frame(id = c("s2_x1", "s4_f51_null", "s5_real", "m1_mech"),
                   suite = c("S2", "S4", "S5", "M1"),
                   total_reps = c(25, 250, 10, 25),
                   chunk_reps = c(25, 250, 10, 25),
                   stringsAsFactors = FALSE)
d <- run_chunk("s2_x1", 1, 25)
v <- validate_chunk_df(d, "s2_x1", 1, mini)
if (!v$ok) fail("validator rejected a genuine s2_x1 chunk: ", paste(v$errors, collapse = "; "))
pass("validator accepts a genuine s2_x1 chunk")

## ---- validator: the deliberately malformed one-row S4 file ---------------------------
malformed_fixture <- data.frame(scenario = "wrong", chunk = 99, rstart = 1, reps = 10000,
                    elapsed_s = 1, suite_version = SUITE_VERSION,
                    rho = 0.3, procedure = "aovp", fwer_reps = 1000,
                    false_holm_sum = 51, planted_disc_sum = 0,
                    total_disc_sum = 51, n_null = 51, n_planted = 0)
v <- validate_chunk_df(malformed_fixture, "s4_f51_null", 1, mini)
if (v$ok) fail("validator ACCEPTED the deliberately malformed S4 row")
pass("validator rejects the deliberately malformed one-row S4 file (", length(v$errors), " errors)")

## ---- validator: era rejection (A2-era chunk: no suite_version / old version)
old <- d; old$suite_version <- NULL
v <- validate_chunk_df(old, "s2_x1", 1, mini)
if (v$ok) fail("validator accepted a chunk with no suite_version column")
old2 <- d; old2$suite_version <- "1.1.0"
v <- validate_chunk_df(old2, "s2_x1", 1, mini)
if (v$ok) fail("validator accepted a suite_version 1.1.0 chunk")
pass("validator rejects pre-A3 era chunks (missing / 1.1.0 suite_version)")

## ---- validator: wrong rstart, broken nesting, missing S4 cell ----------------
bad <- d; bad$rstart <- 2
if (validate_chunk_df(bad, "s2_x1", 1, mini)$ok) fail("validator accepted wrong rstart")
bad <- d; bad$d001 <- bad$d05 + 1
if (validate_chunk_df(bad, "s2_x1", 1, mini)$ok) fail("validator accepted broken tally nesting")
s4 <- run_chunk("s4_f51_null", 1, 3)   # genuine 6-row chunk, reps=3
mini4 <- data.frame(id = "s4_f51_null", suite = "S4", total_reps = 3,
                    chunk_reps = 3, stringsAsFactors = FALSE)
if (!validate_chunk_df(s4, "s4_f51_null", 1, mini4)$ok)
  fail("validator rejected a genuine s4 chunk")
if (validate_chunk_df(s4[-1, ], "s4_f51_null", 1, mini4)$ok)
  fail("validator accepted an s4 chunk with a missing cell")
pass("validator rejects wrong rstart / broken nesting / missing S4 cell; accepts genuine S4 chunk")

## ---- publish: validates, refuses overwrite ----------------------------------
pdir <- tempfile("pub-"); dir.create(pdir)
ppath <- file.path(pdir, "s2_x1__c0001.csv")
publish_chunk_csv(d, ppath, "s2_x1", 1, mini)
if (!file.exists(ppath)) fail("publish did not create the chunk file")
err <- tryCatch({ publish_chunk_csv(d, ppath, "s2_x1", 1, mini); FALSE },
                error = function(e) TRUE)
if (!err) fail("publish overwrote an existing chunk file")
badpath <- file.path(pdir, "s2_x1__c0002.csv")
err <- tryCatch({ publish_chunk_csv(bad, badpath, "s2_x1", 1, mini); FALSE },
                error = function(e) TRUE)
if (!err || file.exists(badpath)) fail("publish accepted an invalid chunk")
pass("publish validates, writes once, refuses overwrite and invalid data")

## ---- validator: complete miniature directory --------------------------------
val <- validate_chunk_dir(pdir, mini[mini$id == "s2_x1", ])
if (val[["s2_x1"]]$status != "complete")
  fail("validate_chunk_dir did not call the single valid chunk complete: ",
       val[["s2_x1"]]$status)
pass("validate_chunk_dir: complete miniature plan accepted")

## ---- mechanism arm invariants -------------------------------------------------
m <- run_chunk("m1_mech", 1, 25)
if (nrow(m) != 1) fail("m1 chunk: expected 1 row")
for (lvl in c("05", "001")) {
  s <- m[[paste0("pb", lvl)]] + m[[paste0("pi", lvl)]] +
       m[[paste0("pv", lvl)]] + m[[paste0("pn", lvl)]]
  if (s != 25) fail("m1 discordance at ", lvl, " sums to ", s, " != 25")
  if (m[[paste0("pb", lvl)]] + m[[paste0("pi", lvl)]] != m[[paste0("a", lvl)]])
    fail("m1 discordance margins != method (i) at ", lvl)
  if (m[[paste0("pb", lvl)]] + m[[paste0("pv", lvl)]] != m[[paste0("e", lvl)]])
    fail("m1 discordance margins != method (iv) at ", lvl)
}
m2 <- run_chunk("m1_mech", 1, 25)
if (!identical(m$a05, m2$a05) || !identical(m$pb05, m2$pb05))
  fail("m1 chunk not deterministic")
if (!validate_chunk_df(m, "m1_mech", 1, mini)$ok)
  fail("validator rejected a genuine m1 chunk")
pass("mechanism miniature: discordance sums + margins + determinism + validation")

## ---- S5 paired tallies ---------------------------------------------------------
set.seed(7)
fake <- data.frame(subject = sprintf("S%04d", 1:400))
for (mn in S5_MEASURES) fake[[mn]] <- rnorm(400, 0.05, 0.01)
s5 <- run_chunk("s5_real", 1, 10, fake)
if (any(s5$paired_n != 10)) fail("s5 paired_n != reps for miniature chunk")
for (i in seq_len(nrow(s5))) {
  s <- s5$pr05_both[i] + s5$pr05_aovp_only[i] + s5$pr05_ref_only[i] + s5$pr05_neither[i]
  if (s != 10) fail("s5 paired four-way at .05 sums to ", s, " for ", s5$measure[i])
  if (s5$pr05_both[i] + s5$pr05_aovp_only[i] > s5$d05[i])
    fail("s5 paired aovp rejections exceed total for ", s5$measure[i])
}
s5b <- run_chunk("s5_real", 1, 10, fake)
if (!identical(s5$pr05_both, s5b$pr05_both) || !identical(s5$d05, s5b$d05))
  fail("s5 paired chunk not deterministic")
if (!validate_chunk_df(s5, "s5_real", 1, mini)$ok)
  fail("validator rejected a genuine s5 paired chunk")
pass("S5 paired miniature: paired_n, four-way sums, margins, determinism, validation")

## ---- aggregator refusal behaviour ----------------------------------------------
agg_root <- tempfile("agg-a3-"); dir.create(agg_root)
dir.create(file.path(agg_root, "R"))
file.copy(list.files(r_dir, full.names = TRUE), file.path(agg_root, "R"))
cdir <- file.path(agg_root, "work", "chunks"); dir.create(cdir, recursive = TRUE)
aplan <- data.frame(id = c("s2_x1", "s4_f51_null"),
                    total_reps = c(10000, 250), chunk_reps = c(10000, 250))
aplan_path <- file.path(agg_root, "plan.csv")
write.csv(aplan, aplan_path, row.names = FALSE)
good2 <- data.frame(scenario = "s2_x1", chunk = 1, rstart = 1, reps = 10000,
                    elapsed_s = 90, suite_version = SUITE_VERSION,
                    d05 = 770, d001 = 90, d51 = 90, d68 = 85, dzero = 70,
                    t05 = 670, t001 = 88, t51 = 88, t68 = 84, tzero = 68,
                    p05 = 496, p001 = 10, p51 = 10, p68 = 8, pzero = 0,
                    w05 = 500, w001 = 11, w51 = 11, w68 = 9, wzero = 0)
write.csv(good2, file.path(cdir, "s2_x1__c0001.csv"), row.names = FALSE)
run_agg <- function() {
  out <- system2(rscript, c(shQuote(file.path(agg_root, "R", "aggregate.R")),
                            shQuote(agg_root), "--synthetic-fixture", shQuote(aplan_path)),
                 stdout = TRUE, stderr = TRUE)
  st <- attr(out, "status"); if (is.null(st)) st <- 0
  list(status = st,
       res = if (file.exists(file.path(agg_root, "RESULTS-FIXTURE.md")))
         paste(readLines(file.path(agg_root, "RESULTS-FIXTURE.md")), collapse = "\n") else "")
}
# (a) the deliberately malformed file as the s4 chunk -> exit 1, no verdicts anywhere.
write.csv(malformed_fixture, file.path(cdir, "s4_f51_null__c0001.csv"), row.names = FALSE)
r <- run_agg()
if (r$status == 0) fail("aggregator exited 0 with the deliberately malformed S4 file present")
if (grepl("Verdict", r$res, fixed = TRUE)) fail("aggregator issued a verdict despite an invalid arm")
if (!grepl("INVALID", r$res, fixed = TRUE)) fail("aggregator did not name the invalid arm")
pass("aggregator refuses verdicts and exits 1 on the deliberately malformed file")
# (b) s4 chunk missing entirely -> exit 1, INCOMPLETE, no verdicts.
unlink(file.path(cdir, "s4_f51_null__c0001.csv"))
r <- run_agg()
if (r$status == 0) fail("aggregator exited 0 on an incomplete plan")
if (!grepl("INCOMPLETE", r$res, fixed = TRUE)) fail("incomplete arm not marked INCOMPLETE")
if (grepl("Verdict", r$res, fixed = TRUE)) fail("aggregator issued a verdict for an incomplete run")
pass("aggregator exits 1 with no verdicts on an incomplete plan")

cat("ALL A3 TESTS PASSED\n")
