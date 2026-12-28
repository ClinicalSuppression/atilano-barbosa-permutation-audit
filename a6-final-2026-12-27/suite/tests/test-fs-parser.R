# Test prep-s5.R + parse-fs.R against the synthetic tree from
# make-synthetic-fs.R, with hand-computed expected values.
# Usage: Rscript tests/test-fs-parser.R <synthetic_root>
args <- commandArgs(trailingOnly = TRUE)
root <- args[1]
ca <- commandArgs(trailingOnly = FALSE)
file_arg <- sub("^--file=", "", ca[grepl("^--file=", ca)])
suite_root <- normalizePath(file.path(dirname(normalizePath(file_arg)), ".."))
rscript <- file.path(R.home("bin"), "Rscript")

fail <- function(...) { cat("FAIL:", ..., "\n"); quit(status = 1) }
pass <- function(...) cat("PASS:", ..., "\n")
near <- function(a, b, tol = 1e-9) isTRUE(abs(a - b) < tol)

out_csv <- file.path(tempdir(), "measures-test.csv")
log_f <- file.path(tempdir(), "prep-test.log")
code <- system2(rscript, c(shQuote(file.path(suite_root, "R", "prep-s5.R")),
                           shQuote(root), shQuote(out_csv), shQuote(log_f), "--synthetic-fixture"))
if (code != 0) fail("prep-s5 exit code ", code)
if (!file.exists(out_csv)) fail("measures.csv not written")
df <- read.csv(out_csv, stringsAsFactors = FALSE)
if (nrow(df) != 3) fail("expected 3 parsed subjects, got ", nrow(df))
if (!setequal(df$subject, c("SUBJ1", "SUBJ2", "SUBJ4"))) fail("subject set wrong: ", paste(df$subject, collapse = ","))

s1 <- df[df$subject == "SUBJ1", ]
exp1 <- c(subcort_gm_icv = 60000/1500000, cort_wm_icv = 450000/1500000,
          thalamus_l_icv = 8000/1500000, caudate_l_icv = 4000/1500000,
          caudate_r_icv = 4200/1500000, choroid_l_icv = 200/1500000,
          mean_thickness = 2.6, total_area = 185000)
for (nm in names(exp1))
  if (!near(s1[[nm]], exp1[[nm]])) fail("SUBJ1 ", nm, ": got ", s1[[nm]], " expected ", exp1[[nm]])
pass("SUBJ1 all 8 measures exact (header path)")

s2 <- df[df$subject == "SUBJ2", ]
subcort2 <- 7000+7100+3800+3900+5000+5100+1800+1750+4100+4200+1600+1650+600+620+3800+3900
if (!near(s2$subcort_gm_icv, subcort2/1400000)) fail("SUBJ2 subcort fallback: got ", s2$subcort_gm_icv)
if (!near(s2$cort_wm_icv, 430000/1400000)) fail("SUBJ2 wm")
if (!near(s2$thalamus_l_icv, 7000/1400000)) fail("SUBJ2 thalamus")
if (!is.na(s2$choroid_l_icv)) fail("SUBJ2 choroid should be NA")
if (!is.na(s2$mean_thickness)) fail("SUBJ2 thickness should be NA (rh missing)")
if (!is.na(s2$total_area)) fail("SUBJ2 area should be NA (rh missing)")
pass("SUBJ2 fallback sum + per-measure NA behaviour")

## SUBJ4 (amendment A3): fallback structure set is INCOMPLETE
## (Right-VentralDC missing) -> subcortical total must be NA, never a
## partial sum. Other measures are unaffected.
s4 <- df[df$subject == "SUBJ4", ]
if (!is.na(s4$subcort_gm_icv)) fail("SUBJ4 subcort: partial sum returned instead of NA (got ", s4$subcort_gm_icv, ")")
if (!near(s4$cort_wm_icv, 430000/1400000)) fail("SUBJ4 wm")
if (!near(s4$mean_thickness, 2.5)) fail("SUBJ4 thickness")
pass("SUBJ4 incomplete fallback set -> NA subcortical total (A3)")

## Direct unit check of subcort_sum: a single caudate row (the exact
## case in the prior regression check) must give NA, and the complete set must sum.
source(file.path(suite_root, "R", "parse-fs.R"))
one <- data.frame(name = "Left-Caudate", volume = 4000, stringsAsFactors = FALSE)
if (!is.na(subcort_sum(one))) fail("subcort_sum(single row) must be NA")
full <- do.call(rbind, lapply(c("Left-", "Right-"), function(side)
  do.call(rbind, lapply(SUBCORT_STRUCTS, function(s)
    data.frame(name = paste0(side, s), volume = 100, stringsAsFactors = FALSE)))))
if (!near(subcort_sum(full), 1600)) fail("subcort_sum(complete set) must be 1600")
pass("subcort_sum unit checks (partial -> NA, complete -> exact sum)")

## Missing HCP path -> exit code 2, no crash
code <- system2(rscript, c(shQuote(file.path(suite_root, "R", "prep-s5.R")),
                           shQuote(file.path(root, "DOES-NOT-EXIST")),
                           shQuote(out_csv), shQuote(log_f)),
                stdout = TRUE, stderr = TRUE)
st <- attr(code, "status"); if (is.null(st)) st <- 0
if (st != 2) fail("prep-s5 on missing path: expected exit 2, got ", st)
pass("prep-s5 missing-path exit code 2")

cat("ALL FS PARSER TESTS PASSED\n")
