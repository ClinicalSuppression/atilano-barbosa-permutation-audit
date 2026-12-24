# Test aggregate.R on fabricated chunk CSVs with known counts.
# Usage: Rscript tests/test-aggregate.R
ca <- commandArgs(trailingOnly = FALSE)
file_arg <- sub("^--file=", "", ca[grepl("^--file=", ca)])
suite_root <- normalizePath(file.path(dirname(normalizePath(file_arg)), ".."))
rscript <- file.path(R.home("bin"), "Rscript")

fail <- function(...) { cat("FAIL:", ..., "\n"); quit(status = 1) }
pass <- function(...) cat("PASS:", ..., "\n")

tmp <- tempfile("agg-test-"); dir.create(tmp)
dir.create(file.path(tmp, "R"))
file.copy(list.files(file.path(suite_root, "R"), full.names = TRUE), file.path(tmp, "R"))
cdir <- file.path(tmp, "work", "chunks"); dir.create(cdir, recursive = TRUE)

mk3 <- function(scenario, chunk, reps, d05) data.frame(
  scenario = scenario, chunk = chunk, rstart = 1, reps = reps, elapsed_s = 90,
  d05 = d05, d001 = 90, d51 = 90, d68 = 85, dzero = 70,
  t05 = d05 - 100, t001 = 88, t51 = 88, t68 = 84, tzero = 68,
  p05 = 496, p001 = 10, p51 = 10, p68 = 8, pzero = 0,
  w05 = 500, w001 = 11, w51 = 11, w68 = 9, wzero = 0)
write.csv(mk3("s2_x1", 1, 10000, 770), file.path(cdir, "s2_x1__c0001.csv"), row.names = FALSE)
write.csv(mk3("s2_x1", 2, 10000, 771), file.path(cdir, "s2_x1__c0002.csv"), row.names = FALSE)

s4 <- data.frame(scenario = "s4_f51_null", chunk = rep(1:2, each = 6),
                 rstart = rep(c(1, 251), each = 6),
                 reps = 250, elapsed_s = 150,
                 rho = rep(rep(c(0.3, 0.45, 0.6), each = 2), 2),
                 procedure = rep(c("aovp", "honest"), 6),
                 fwer_reps = c(20, 2, 21, 3, 22, 2, 20, 3, 21, 2, 22, 3),
                 false_holm_sum = c(25, 2, 26, 3, 27, 2, 25, 3, 26, 2, 27, 3),
                 planted_disc_sum = 0,
                 total_disc_sum = c(25, 2, 26, 3, 27, 2, 25, 3, 26, 2, 27, 3),
                 n_null = 51, n_planted = 0)
write.csv(s4[1:6, ], file.path(cdir, "s4_f51_null__c0001.csv"), row.names = FALSE)
write.csv(s4[7:12, ], file.path(cdir, "s4_f51_null__c0002.csv"), row.names = FALSE)

s5 <- data.frame(scenario = "s5_real", chunk = 1, rstart = 1, reps = 10000,
                 elapsed_s = 700,
                 measure = c("subcort_gm_icv", "mean_thickness"),
                 n_subj = c(500, 100), d05 = c(800, 0), d001 = c(95, 0),
                 dzero = c(80, 0))
write.csv(s5, file.path(cdir, "s5_real__c0001.csv"), row.names = FALSE)

code <- system2(rscript, c(shQuote(file.path(tmp, "R", "aggregate.R")), shQuote(tmp)),
                stdout = TRUE, stderr = TRUE)
st <- attr(code, "status"); if (!is.null(st) && st != 0) fail("aggregate.R exit ", st)
res <- paste(readLines(file.path(tmp, "RESULTS-PC.md")), collapse = "\n")
# s2_x1: 1541/20000 = 7.7050%
if (!grepl("1541/20000 = 7.7050%", res, fixed = TRUE)) fail("s2_x1 pooled rate wrong")
pass("aggregator pooled rate (s2_x1 1541/20000 = 7.7050%)")
# Welch reference (amendment A2): 1000/20000 = 5.0000% pooled over both chunks
if (!grepl("Welch reference p<.05: 1000/20000 = 5.0000%", res, fixed = TRUE))
  fail("aggregator Welch rate wrong or missing")
pass("aggregator Welch reference rate (1000/20000 = 5.0000%)")
if (!grepl("INCOMPLETE", res, fixed = TRUE)) fail("incomplete arms not flagged")
if (!grepl("s1a", res, fixed = TRUE) || !grepl("arm not run", res, fixed = TRUE))
  fail("missing arm not reported")
# s4: FWER 42/500 = 8.4% -> excludes .05 from above -> FAILS verdict expected
if (!grepl("42/500 = 8.4000%", res, fixed = TRUE)) fail("s4 FWER pooled wrong")
if (!grepl("Holm FAILS", res, fixed = TRUE)) fail("s4 verdict wrong for FWER 8.4%")
pass("aggregator S4 FWER + verdict")
# s5: pool-500 measure gets a rate; pool-100 measure marked skipped
if (!grepl("800/10000 = 8.0000%", res, fixed = TRUE)) fail("s5 pooled rate wrong")
if (!grepl("Skipped: pool below 391", res, fixed = TRUE)) fail("s5 small pool not marked skipped")
pass("aggregator S5 per-measure rates + skip marking")
cat("ALL AGGREGATOR TESTS PASSED\n")
