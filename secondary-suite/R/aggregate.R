# Aggregator: pool all chunk CSVs into RESULTS-PC.md with Wilson 95%
# intervals and verdicts against REGISTRATION.md's decision rules.
# Usage: Rscript aggregate.R <suite_root>
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: aggregate.R <suite_root>")
suite_root <- args[1]
ca <- commandArgs(trailingOnly = FALSE)
file_arg <- sub("^--file=", "", ca[grepl("^--file=", ca)])
r_dir <- if (length(file_arg) > 0) dirname(normalizePath(file_arg)) else file.path(suite_root, "R")
source(file.path(r_dir, "common.R"))

chunk_dir <- file.path(suite_root, "work", "chunks")
out_path <- file.path(suite_root, "RESULTS-PC.md")
files <- if (dir.exists(chunk_dir)) list.files(chunk_dir, pattern = "\\.csv$", full.names = TRUE) else character(0)

read_chunks <- function(arm_id) {
  f <- files[grepl(sprintf("^%s__c[0-9]+\\.csv$", arm_id), basename(files))]
  if (length(f) == 0) return(NULL)
  do.call(rbind, lapply(f, function(x) read.csv(x, stringsAsFactors = FALSE)))
}

L <- character(0)
add <- function(...) L <<- c(L, paste0(...))
add("# Secondary-suite results (PC run)")
add("")
add("Design and decision rules: REGISTRATION.md (frozen 2026-12-23, before any replicate ran).")
add("Primary-run reference (VM, 1,000,000 ideal-null replicates): aovp default 7.6707% at nominal .05, 0.9105% at nominal .001, 7,568 literal zeros.")
add("")

rate_line <- function(label, x, n, nominal = NULL) {
  if (n == 0) { add("- ", label, ": no data"); return(invisible(NULL)) }
  ci <- wilson(x, n)
  s <- sprintf("- %s: %d/%d = %s (Wilson 95%% CI [%s, %s])",
               label, x, n, fmt_pct(x / n), fmt_pct(ci[1]), fmt_pct(ci[2]))
  if (!is.null(nominal)) {
    verdict <- if (ci[1] > nominal) "EXCLUDES nominal from above"
               else if (ci[2] < nominal) "below nominal"
               else "includes nominal"
    s <- paste0(s, " — ", verdict)
  }
  add(s)
}

## ---- S1-S3 (three-method chunks) ----------------------------------------
for (arm in MANIFEST$id[MANIFEST$suite %in% c("S1", "S2", "S3")]) {
  d <- read_chunks(arm)
  add("## ", arm)
  if (is.null(d)) { add("No chunks present — arm not run."); add(""); next }
  n <- sum(d$reps)
  planned <- arm_row(arm)$total_reps
  add(sprintf("Replicates pooled: %d of %d planned (%d chunks).", n, planned, nrow(d)))
  if (n < planned) add("INCOMPLETE — interpret as interim only.")
  rate_line("aovp default (published) p<.05", sum(d$d05), n, .05)
  rate_line("aovp default p<.001", sum(d$d001), n, .001)
  add(sprintf("- aovp default literal zeros: %d (%s)", sum(d$dzero), fmt_pct(sum(d$dzero) / n)))
  rate_line("aovp Ca=0.001 p<.05", sum(d$t05), n, .05)
  rate_line("aovp Ca=0.001 p<.001", sum(d$t001), n, .001)
  add(sprintf("- aovp Ca=0.001 literal zeros: %d (%s)", sum(d$tzero), fmt_pct(sum(d$tzero) / n)))
  rate_line("parametric reference p<.05", sum(d$p05), n, .05)
  rate_line("parametric reference p<.001", sum(d$p001), n, .001)
  excess <- sum(d$d05) / n - sum(d$p05) / n
  add(sprintf("- Paired excess of aovp default over parametric at .05: %+.2f points", 100 * excess))
  # Welch reference (amendment A2): present only in chunks written after A2.
  if ("w05" %in% names(d)) {
    rate_line("Welch reference p<.05", sum(d$w05), n, .05)
    rate_line("Welch reference p<.001", sum(d$w001), n, .001)
    wexcess <- sum(d$d05) / n - sum(d$w05) / n
    add(sprintf("- Paired excess of aovp default over Welch at .05: %+.2f points", 100 * wexcess))
  } else {
    add("- Welch reference: not present (chunks predate amendment A2).")
  }
  suite <- arm_row(arm)$suite
  if (suite == "S1") {
    ci <- wilson(sum(d$d05), n)
    add(if (ci[1] > .05) "**Verdict (S1 rule): manufactures signal in this scenario** (Wilson interval excludes .05 from above)."
        else "**Verdict (S1 rule): cleared at .05** (Wilson interval includes .05).")
  }
  if (suite == "S3") {
    pow_d <- sum(d$d05) / n; pow_p <- sum(d$p05) / n
    add(sprintf("- Power at .05: aovp default %s vs parametric %s (difference %+.2f points); power minus primary-run null rate (7.6707%%): %s",
                fmt_pct(pow_d, 2), fmt_pct(pow_p, 2), 100 * (pow_d - pow_p),
                fmt_pct(pow_d - 0.076707, 2)))
    add(if (pow_d >= pow_p - 0.02) "**Verdict (S3 rule): power not materially degraded** (within 2 points of parametric)."
        else "**Verdict (S3 rule): power materially degraded** (more than 2 points below parametric).")
  }
  add("")
}

## ---- S2 cross-scale verdict ----------------------------------------------
s2_ids <- c("s2_x1", "s2_x001", "s2_x0001", "s2_x1000")
s2_rates <- lapply(s2_ids, function(a) { d <- read_chunks(a); if (is.null(d)) NULL else sum(d$d05) / sum(d$reps) })
s2_cis <- lapply(s2_ids, function(a) { d <- read_chunks(a); if (is.null(d)) NULL else wilson(sum(d$d05), sum(d$reps)) })
add("## S2 cross-scale verdict")
if (any(vapply(s2_rates, is.null, logical(1)))) {
  add("Not all S2 arms are present — cross-scale verdict not computed.")
} else {
  ctrl <- s2_cis[[1]]
  for (i in 2:4) {
    overlap <- !(s2_cis[[i]][2] < ctrl[1] || s2_cis[[i]][1] > ctrl[2])
    add(sprintf("- %s vs x1 control: rate %s, CI [%s, %s] — %s",
                s2_ids[i], fmt_pct(s2_rates[[i]]), fmt_pct(s2_cis[[i]][1]),
                fmt_pct(s2_cis[[i]][2]),
                if (overlap) "intervals overlap: no registered difference"
                else "**intervals do not overlap: rescaling matters at this scale**"))
  }
}
add("")

## ---- S4 -------------------------------------------------------------------
# Amended design (REGISTRATION.md A1): each chunk contributes one row per
# (rho, procedure) cell, with `reps` = replicates in that cell. Pool per cell.
for (arm in MANIFEST$id[MANIFEST$suite == "S4"]) {
  d <- read_chunks(arm)
  add("## ", arm)
  if (is.null(d)) { add("No chunks present — arm not run."); add(""); next }
  if (!all(c("rho", "procedure") %in% names(d))) {
    add("Chunks predate amendment A1 (no rho/procedure columns) — arm must be re-run from scratch.")
    add(""); next
  }
  planned <- arm_row(arm)$total_reps
  n_chunks <- length(unique(d$chunk))
  add(sprintf("Family size %d, null outcomes %d, planted outcomes %d. %d chunks present; each cell below pools its own replicates (%d planned per cell).",
              d$n_null[1] + d$n_planted[1], d$n_null[1], d$n_planted[1], n_chunks, planned))
  for (rho in sort(unique(d$rho))) {
    for (pr in c("aovp", "honest")) {
      g <- d[d$rho == rho & d$procedure == pr, ]
      if (nrow(g) == 0) next
      n <- sum(g$reps)
      lbl <- sprintf("rho = %s, procedure = %s", format(rho), pr)
      add(sprintf("### %s — %d of %d replicates", lbl, n, planned))
      if (n < planned) add("INCOMPLETE — interpret as interim only.")
      if (d$n_planted[1] == 0) {
        rate_line("Family-wise error rate (Holm)", sum(g$fwer_reps), n, .05)
        ci <- wilson(sum(g$fwer_reps), n)
        add(if (ci[1] > .05) "**Verdict (S4 rule): Holm FAILS to control FWER with this procedure's p-values** (interval excludes .05 from above)."
            else "**Verdict (S4 rule): no evidence that Holm fails to control FWER at this precision** (interval includes or lies below .05; an interval straddling .05 is inconclusive, not proof of exact calibration).")
        add(sprintf("- Mean false Holm rejections per replicate: %.3f", sum(g$false_holm_sum) / n))
      } else {
        rate_line("Family-wise error rate on null outcomes (Holm)", sum(g$fwer_reps), n, .05)
        add(sprintf("- Mean discoveries among planted outcomes per replicate: %.2f of %d", sum(g$planted_disc_sum) / n, d$n_planted[1]))
        add(sprintf("- Mean total Holm discoveries per replicate: %.2f", sum(g$total_disc_sum) / n))
        add(sprintf("- Mean false Holm rejections per replicate: %.3f", sum(g$false_holm_sum) / n))
      }
    }
  }
  add("")
}

## ---- S5 -------------------------------------------------------------------
d5 <- read_chunks("s5_real")
add("## s5_real")
if (is.null(d5)) {
  add("No chunks present — arm not run (or skipped; see work/logs/prep-s5.log and work/s5-status.txt).")
} else {
  add("Caveat (registered): group labels are random by construction, so the null is true for every split; any excess rejection is a property of the procedure on real, non-normal measurements.")
  for (mn in unique(d5$measure)) {
    dd <- d5[d5$measure == mn, ]
    n <- sum(dd$reps)
    add(sprintf("### %s (pool n=%d, splits pooled %d)", mn, dd$n_subj[1], n))
    if (dd$n_subj[1] < 391) { add("- Skipped: pool below 391 subjects."); next }
    rate_line("aovp default p<.05", sum(dd$d05), n, .05)
    rate_line("aovp default p<.001", sum(dd$d001), n, .001)
    add(sprintf("- Literal zeros: %d (%s)", sum(dd$dzero), fmt_pct(sum(dd$dzero) / n)))
    ci <- wilson(sum(dd$d05), n)
    add(if (ci[1] > .05) "**Verdict (S5 rule): manufactures signal on this measure**."
        else "**Verdict (S5 rule): cleared at .05 for this measure**.")
  }
}
add("")
add("Per REGISTRATION.md: no result in this suite counts false findings in the original paper or implies intent.")

writeLines(L, out_path)
cat("Wrote ", out_path, " from ", length(files), " chunk files\n", sep = "")
