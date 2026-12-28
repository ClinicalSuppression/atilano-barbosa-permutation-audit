# Test aggregate.R on fabricated chunk CSVs with known counts, using a
# genuinely COMPLETE miniature plan (amendment A3: the aggregator only
# issues verdicts for complete, valid chunk sets, so the old partial-set
# fixture is replaced by a complete miniature plan passed as the plan
# override; incomplete/invalid behaviour is tested in test-a3.R).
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

VER <- "1.4.1"
mk3 <- function(scenario, chunk, rstart, reps, d05, w05 = 500) data.frame(
  scenario = scenario, chunk = chunk, rstart = rstart, reps = reps, elapsed_s = 90,
  suite_version = VER,
  d05 = d05, d001 = 90, d51 = 90, d68 = 85, dzero = 70,
  t05 = d05 - 100, t001 = 88, t51 = 88, t68 = 84, tzero = 68,
  p05 = 496, p001 = 10, p51 = 10, p68 = 8, pzero = 0,
  w05 = w05, w001 = 11, w51 = 11, w68 = 9, wzero = 0)
# s1c: one chunk of 10,000 (complete under the miniature plan). Its raw
# Welch tally (2,100) must be reported as descriptive only.
write.csv(mk3("s1c", 1, 1, 10000, 800, w05 = 2100),
          file.path(cdir, "s1c__c0001.csv"), row.names = FALSE)
# s2_x1: two chunks of 10,000 (rstart 1 and 10001 — the pre-A3 fixture
# wrongly repeated rstart=1 for chunk 2).
write.csv(mk3("s2_x1", 1, 1, 10000, 770), file.path(cdir, "s2_x1__c0001.csv"), row.names = FALSE)
write.csv(mk3("s2_x1", 2, 10001, 10000, 771), file.path(cdir, "s2_x1__c0002.csv"), row.names = FALSE)

s4 <- data.frame(scenario = "s4_f51_null", chunk = rep(1:2, each = 6),
                 rstart = rep(c(1, 251), each = 6),
                 reps = 250, elapsed_s = 150, suite_version = VER,
                 rho = rep(rep(c(0.3, 0.45, 0.6), each = 2), 2),
                 procedure = rep(c("aovp", "honest"), 6),
                 fwer_reps = c(20, 2, 21, 3, 22, 2, 20, 3, 21, 2, 22, 3),
                 false_holm_sum = c(25, 2, 26, 3, 27, 2, 25, 3, 26, 2, 27, 3),
                 planted_disc_sum = 0,
                 total_disc_sum = c(25, 2, 26, 3, 27, 2, 25, 3, 26, 2, 27, 3),
                 n_null = 51, n_planted = 0)
write.csv(s4[1:6, ], file.path(cdir, "s4_f51_null__c0001.csv"), row.names = FALSE)
write.csv(s4[7:12, ], file.path(cdir, "s4_f51_null__c0002.csv"), row.names = FALSE)

meas <- c("subcort_gm_icv", "cort_wm_icv", "thalamus_l_icv", "caudate_l_icv",
          "caudate_r_icv", "choroid_l_icv", "mean_thickness", "total_area")
s5 <- data.frame(scenario = "s5_real", chunk = 1, rstart = 1, reps = 10000,
                 elapsed_s = 700, suite_version = VER,
                 measure = meas,
                 n_subj = c(500, 500, 500, 500, 500, 500, 100, 500),
                 d05 = c(800, 510, 505, 498, 502, 499, 0, 501),
                 d001 = c(95, 12, 11, 10, 12, 11, 0, 10),
                 dzero = c(80, 9, 8, 8, 9, 8, 0, 8),
                 paired_n = c(1000, 1000, 1000, 1000, 1000, 1000, 0, 1000),
                 pr05_both = c(60, 40, 41, 39, 40, 40, 0, 40),
                 pr05_aovp_only = c(20, 11, 10, 11, 10, 11, 0, 11),
                 pr05_ref_only = c(15, 10, 11, 10, 11, 10, 0, 10),
                 pr05_neither = c(905, 939, 938, 940, 939, 939, 0, 939),
                 pr001_both = c(5, 1, 1, 1, 1, 1, 0, 1),
                 pr001_aovp_only = c(4, 1, 0, 1, 0, 1, 0, 0),
                 pr001_ref_only = c(3, 0, 1, 0, 1, 0, 0, 1),
                 pr001_neither = c(988, 998, 998, 998, 998, 998, 0, 998))
write.csv(s5, file.path(cdir, "s5_real__c0001.csv"), row.names = FALSE)

m1 <- data.frame(scenario = "m1_mech", chunk = 1, rstart = 1, reps = 10000,
                 elapsed_s = 300, suite_version = VER,
                 a05 = 770, a001 = 91, a51 = 91, a68 = 88, azero = 76,
                 b05 = 620, b001 = 90, b51 = 90, b68 = 87, bzero = 74,
                 c05 = 498, c001 = 10, c51 = 10, c68 = 10, czero = 0,
                 e05 = 498, e001 = 10, e51 = 10, e68 = 9, ezero = 0,
                 f05 = 496, f001 = 10, f51 = 10, f68 = 8, fzero = 0,
                 pb05 = 480, pi05 = 290, pv05 = 18, pn05 = 9212,
                 pb001 = 9, pi001 = 82, pv001 = 1, pn001 = 9908)
write.csv(m1, file.path(cdir, "m1_mech__c0001.csv"), row.names = FALSE)

plan <- data.frame(id = c("s1c", "s2_x1", "s4_f51_null", "s5_real", "m1_mech"),
                   total_reps = c(10000, 20000, 500, 10000, 10000),
                   chunk_reps = c(10000, 10000, 250, 10000, 10000))
plan_path <- file.path(tmp, "mini-plan.csv")
write.csv(plan, plan_path, row.names = FALSE)

code <- system2(rscript, c(shQuote(file.path(tmp, "R", "aggregate.R")), shQuote(tmp), "--synthetic-fixture",
                           shQuote(plan_path)),
                stdout = TRUE, stderr = TRUE)
st <- attr(code, "status"); if (is.null(st)) st <- 0
if (st != 0) fail("aggregate.R on a complete valid miniature plan exited ", st,
                  ": ", paste(code, collapse = " | "))
pass("aggregator exits 0 on a complete valid miniature plan")
res <- paste(readLines(file.path(tmp, "RESULTS-FIXTURE.md")), collapse = "\n")
# s2_x1: 1541/20000 = 7.7050%
if (!grepl("1541/20000 = 7.7050%", res, fixed = TRUE)) fail("s2_x1 pooled rate wrong")
pass("aggregator pooled rate (s2_x1 1541/20000 = 7.7050%)")
# Welch reference (amendment A2): 1000/20000 = 5.0000% pooled over both chunks
if (!grepl("Welch reference p<.05: 1000/20000 = 5.0000%", res, fixed = TRUE))
  fail("aggregator Welch rate wrong or missing")
pass("aggregator Welch reference rate (1000/20000 = 5.0000%)")
# s4: rho=0.45 aovp cell FWER 42/500 = 8.4% -> excludes .05 from above -> FAILS
if (!grepl("42/500 = 8.4000%", res, fixed = TRUE)) fail("s4 FWER pooled wrong")
if (grepl("Holm FAILS", res, fixed=TRUE)||!grepl("SYNTHETIC FIXTURE ONLY",res,fixed=TRUE)) fail("fixture scientific verdict leaked")
pass("aggregator S4 FWER fixture without scientific verdict")
# s5: pool-500 measure gets a rate; pool-100 measure marked skipped; paired line
if (!grepl("800/10000 = 8.0000%", res, fixed = TRUE)) fail("s5 pooled rate wrong")
if (!grepl("Skipped: pool below 391", res, fixed = TRUE)) fail("s5 small pool not marked skipped")
if (!grepl("both reject 60, aovp only 20, reference only 15, neither 905", res, fixed = TRUE))
  fail("s5 paired four-way line wrong or missing")
pass("aggregator S5 per-measure rates + skip marking + paired line")
# m1: method rates + discordance
if (!grepl("(i) aovp defaults (Ca = 0.1) p<.05: 770/10000 = 7.7000%", res, fixed = TRUE))
  fail("m1 method (i) rate wrong or missing")
if (!grepl("both reject 480, (i) only 290, (iv) only 18, neither 9212", res, fixed = TRUE))
  fail("m1 discordance line wrong or missing")
pass("aggregator M1 method rates + paired discordance")
# s1c: raw Welch is descriptive only — no excess over Welch in its section,
# and the pre-A3 word "cleared" appears nowhere in the report.
sec <- sub("(?s).*## s1c\n", "", res, perl = TRUE)
sec <- sub("(?s)\n## .*", "", sec, perl = TRUE)
if (!grepl("descriptive only", sec, fixed = TRUE)) fail("s1c Welch not labelled descriptive only")
if (grepl("over Welch", sec, fixed = TRUE)) fail("s1c section computes an excess over Welch")
pass("aggregator s1c: raw Welch descriptive only, no excess")
if (grepl("cleared", res, fixed = TRUE)) fail("report still uses the word 'cleared'")
if (!grepl("Primary-run reference", res, fixed = TRUE) ||
    !grepl("permutation-test/confirmatory/RESULTS.md", res, fixed = TRUE))
  fail("primary-run reference not printed with its source")
agg_src <- paste(readLines(file.path(suite_root, "R", "aggregate.R")), collapse = "\n")
if (grepl("0.076707", agg_src, fixed = TRUE))
  fail("aggregate.R still hardcodes 0.076707 (must come from PRIMARY_RUN_REFERENCE)")
pass("aggregator verdict language (no 'cleared'; primary rate sourced, not hardcoded)")
cat("ALL AGGREGATOR TESTS PASSED\n")
