# Aggregator: pool chunk CSVs into RESULTS-PC.md with Wilson 95%
# intervals and verdicts against REGISTRATION.md's decision rules.
# Usage: Rscript aggregate.R <suite_root> [plan_override.csv]
#
# Amendment A3 (chunk integrity contract, R/validate.R):
#  - Every arm's chunk set is validated BEFORE anything is pooled. An arm
#    gets verdicts ONLY when its chunk set is complete and fully valid.
#    Incomplete arms are reported as INTERIM pooled counts with NO
#    verdicts; invalid arms are reported with the named, file-level
#    problems and NO pooled data. Unexpected .csv files in the chunk
#    directory are a global integrity failure (no verdicts anywhere).
#  - If work/run-manifest.json exists, its suite_version / amendment must
#    match this code, or aggregation fails (era binding).
#  - Exit status is 0 only when every planned arm is complete and valid;
#    otherwise RESULTS-PC.md is still written (with the causes named)
#    and the exit status is 1.
#  - Verdict language (A3): a rate is "above nominal", "below nominal",
#    or "inconclusive" (interval includes the nominal rate). The pre-A3
#    word "cleared" is not used: an interval including nominal does not
#    prove calibration.
# The optional plan_override.csv (columns id,total_reps,chunk_reps)
# exists for the test suite's miniature plans; production runs never
# pass it.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: aggregate.R <suite_root> [plan_override.csv]")
suite_root <- args[1]
ca <- commandArgs(trailingOnly = FALSE)
file_arg <- sub("^--file=", "", ca[grepl("^--file=", ca)])
r_dir <- if (length(file_arg) > 0) dirname(normalizePath(file_arg)) else file.path(suite_root, "R")
source(file.path(r_dir, "common.R"))
source(file.path(r_dir, "chunk-lib.R"))   # S5_MEASURES (definitions only)
source(file.path(r_dir, "validate.R"))

plan <- load_run_plan(suite_root)
if (length(args) >= 2) {
  ov <- read.csv(args[2], stringsAsFactors = FALSE)
  plan <- data.frame(id = ov$id, suite = MANIFEST$suite[match(ov$id, MANIFEST$id)],
                     total_reps = ov$total_reps, chunk_reps = ov$chunk_reps,
                     stringsAsFactors = FALSE)
}

chunk_dir <- file.path(suite_root, "work", "chunks")
out_path <- file.path(suite_root, "RESULTS-PC.md")

failures <- character(0)

## ---- era / manifest check -------------------------------------------------
manifest_path <- file.path(suite_root, "work", "run-manifest.json")
if (file.exists(manifest_path)) {
  mtxt <- paste(readLines(manifest_path, warn = FALSE), collapse = "\n")
  grab <- function(key) {
    m <- regmatches(mtxt, regexec(sprintf('"%s"\\s*:\\s*"([^"]+)"', key), mtxt))[[1]]
    if (length(m) == 2) m[2] else NA_character_
  }
  mv <- grab("suite_version"); ma <- grab("amendment")
  if (is.na(mv) || mv != SUITE_VERSION || is.na(ma) || ma != SUITE_AMENDMENT) {
    failures <- c(failures, sprintf(
      "work/run-manifest.json records suite_version=%s amendment=%s, but this code is %s/%s — refusing to aggregate across eras",
      ifelse(is.na(mv), "?", mv), ifelse(is.na(ma), "?", ma),
      SUITE_VERSION, SUITE_AMENDMENT))
  }
}

## ---- validate everything before pooling anything --------------------------
val <- validate_chunk_dir(chunk_dir, plan)
if (length(val$unexpected) > 0) {
  failures <- c(failures, paste0("unexpected chunk file(s) in work/chunks: ",
                                 paste(val$unexpected, collapse = ", ")))
}
for (arm in plan$id) {
  st <- val[[arm]]$status
  if (st == "invalid")
    failures <- c(failures, paste0(arm, ": ", paste(val[[arm]]$problems, collapse = " | ")))
  else if (st == "incomplete")
    failures <- c(failures, paste0(arm, ": incomplete (",
                                   val[[arm]]$valid_chunks, " of ",
                                   val[[arm]]$n_chunks, " chunks valid)"))
}
integrity_ok <- length(val$unexpected) == 0 &&
  !any(vapply(plan$id, function(a) val[[a]]$status == "invalid", logical(1)))

read_valid_chunks <- function(arm_id) {
  nch <- plan_n_chunks(plan, arm_id)
  if (nch == 0) return(NULL)
  fs <- file.path(chunk_dir, chunk_filename(arm_id, seq_len(nch)))
  fs <- fs[file.exists(fs)]
  if (length(fs) == 0) return(NULL)
  # Only files that individually validate are ever pooled.
  keep <- vapply(seq_along(fs), function(i)
    validate_chunk_file(fs[i], arm_id, i, plan)$ok, logical(1))
  if (!any(keep)) return(NULL)
  do.call(rbind, lapply(fs[keep], function(x) read.csv(x, stringsAsFactors = FALSE)))
}

L <- character(0)
add <- function(...) L <<- c(L, paste0(...))
add("# Atilano-Barbosa Permutation Audit — results")
add("")
add(sprintf("Suite version %s (amendment %s). Design and decision rules: REGISTRATION.md (original registration plus amendments A1, A2, A3).",
            SUITE_VERSION, SUITE_AMENDMENT))
add(sprintf("Primary-run reference (%s): aovp default %s at nominal .05, %s at nominal .001, %d literal zeros.",
            PRIMARY_RUN_REFERENCE$source,
            fmt_pct(PRIMARY_RUN_REFERENCE$aovp_default_05),
            fmt_pct(PRIMARY_RUN_REFERENCE$aovp_default_001),
            PRIMARY_RUN_REFERENCE$aovp_default_zeros))
if (!integrity_ok) {
  add("")
  add("**INTEGRITY FAILURE — no verdicts are issued for this run.** Causes:")
  for (f in failures) add("- ", f)
}
add("")

# Toggled per arm section: nominal-verdict tags are printed only for
# complete, integrity-clean arms (interim output carries no verdicts).
rate_verdicts_on <- FALSE
rate_line <- function(label, x, n, nominal = NULL) {
  if (n == 0) { add("- ", label, ": no data"); return(invisible(NULL)) }
  ci <- wilson(x, n)
  s <- sprintf("- %s: %d/%d = %s (Wilson 95%% CI [%s, %s])",
               label, x, n, fmt_pct(x / n), fmt_pct(ci[1]), fmt_pct(ci[2]))
  if (!is.null(nominal) && rate_verdicts_on) {
    verdict <- if (ci[1] > nominal) "above nominal"
               else if (ci[2] < nominal) "below nominal"
               else "inconclusive (CI includes nominal)"
    s <- paste0(s, " — ", verdict)
  }
  add(s)
}

arm_header <- function(arm) {
  st <- val[[arm]]$status
  add("## ", arm)
  if (st == "invalid") {
    add("INVALID chunk set — no data pooled, no verdict. Problems:")
    for (p in val[[arm]]$problems) add("- ", p)
    add("")
    return("invalid")
  }
  if (st == "incomplete") {
    add(sprintf("INCOMPLETE — %d of %d chunks valid. Pooled counts below are INTERIM and carry no verdict.",
                val[[arm]]$valid_chunks, val[[arm]]$n_chunks))
    for (p in val[[arm]]$problems) add("- ", p)
  }
  st
}

## ---- S1-S3 (three/four-method chunks) ------------------------------------
for (arm in plan$id[plan$suite %in% c("S1", "S2", "S3")]) {
  st <- arm_header(arm)
  if (st == "invalid") next
  rate_verdicts_on <<- (st == "complete" && integrity_ok)
  d <- read_valid_chunks(arm)
  if (is.null(d)) { add("No valid chunks present — arm not run."); add(""); next }
  n <- sum(d$reps)
  planned <- plan_row(plan, arm)$total_reps
  add(sprintf("Replicates pooled: %d of %d planned.", n, planned))
  rate_line("aovp default (published) p<.05", sum(d$d05), n, .05)
  rate_line("aovp default p<.001", sum(d$d001), n, .001)
  add(sprintf("- aovp default literal zeros: %d (%s)", sum(d$dzero), fmt_pct(sum(d$dzero) / n)))
  rate_line("aovp Ca=0.001 p<.05", sum(d$t05), n, .05)
  rate_line("aovp Ca=0.001 p<.001", sum(d$t001), n, .001)
  add(sprintf("- aovp Ca=0.001 literal zeros: %d (%s)", sum(d$tzero), fmt_pct(sum(d$tzero) / n)))
  if (arm == "s1d") {
    # A3: the known-covariance oracle is s1d's valid reference. Pooled-F
    # and Welch both assume independent subjects and are reported as
    # independence diagnostics only.
    rate_line("known-covariance oracle (valid reference) p<.05", sum(d$o05), n, .05)
    rate_line("known-covariance oracle (valid reference) p<.001", sum(d$o001), n, .001)
    excess <- sum(d$d05) / n - sum(d$o05) / n
    add(sprintf("- Paired excess of aovp default over the oracle at .05: %+.2f points", 100 * excess))
    rate_line("pooled-F parametric (independence diagnostic) p<.05", sum(d$p05), n, .05)
    rate_line("Welch (independence diagnostic) p<.05", sum(d$w05), n, .05)
  } else {
    rate_line("parametric reference p<.05", sum(d$p05), n, .05)
    rate_line("parametric reference p<.001", sum(d$p001), n, .001)
    excess <- sum(d$d05) / n - sum(d$p05) / n
    add(sprintf("- Paired excess of aovp default over parametric at .05: %+.2f points", 100 * excess))
    if (arm == "s1c") {
      # A3: s1c's w-tally is the RAW marginal Welch contrast. Its null is
      # false by construction in this DGP, so it is descriptive only:
      # reported, never scored, never an excess.
      rate_line("raw Welch marginal contrast (descriptive only — not a calibration reference; its null is false by construction in s1c) p<.05",
                sum(d$w05), n)
      rate_line("raw Welch marginal contrast (descriptive only) p<.001", sum(d$w001), n)
    } else {
      rate_line("Welch reference p<.05", sum(d$w05), n, .05)
      rate_line("Welch reference p<.001", sum(d$w001), n, .001)
      wexcess <- sum(d$d05) / n - sum(d$w05) / n
      add(sprintf("- Paired excess of aovp default over Welch at .05: %+.2f points", 100 * wexcess))
    }
  }
  if (st == "complete" && integrity_ok) {
    suite <- plan_row(plan, arm)$suite
    if (suite == "S1") {
      ci <- wilson(sum(d$d05), n)
      add(if (ci[1] > .05) "**Verdict (S1 rule): above nominal at .05 — the published procedure manufactures signal in this scenario.**"
          else if (ci[2] < .05) "**Verdict (S1 rule): below nominal at .05.**"
          else "**Verdict (S1 rule): inconclusive at .05 (Wilson interval includes .05).**")
    }
    if (suite == "S3") {
      pow_d <- sum(d$d05) / n; pow_p <- sum(d$p05) / n
      add(sprintf("- Power at .05: aovp default %s vs parametric %s (difference %+.2f points); power minus the primary-run null rate (%s, sourced in R/common.R PRIMARY_RUN_REFERENCE): %s",
                  fmt_pct(pow_d, 2), fmt_pct(pow_p, 2), 100 * (pow_d - pow_p),
                  fmt_pct(PRIMARY_RUN_REFERENCE$aovp_default_05, 2),
                  fmt_pct(pow_d - PRIMARY_RUN_REFERENCE$aovp_default_05, 2)))
      add(if (pow_d >= pow_p - 0.02) "**Verdict (S3 rule): power not materially degraded** (within 2 points of parametric)."
          else "**Verdict (S3 rule): power materially degraded** (more than 2 points below parametric).")
    }
  }
  add("")
}

## ---- S2 cross-scale verdict ----------------------------------------------
s2_ids <- c("s2_x1", "s2_x001", "s2_x0001", "s2_x1000")
if (all(s2_ids %in% plan$id)) {
  add("## S2 cross-scale verdict")
  s2_all_complete <- all(vapply(s2_ids, function(a) val[[a]]$status == "complete", logical(1)))
  if (!s2_all_complete || !integrity_ok) {
    add("Not all S2 arms are complete and valid — cross-scale verdict not computed.")
  } else {
    s2_cis <- lapply(s2_ids, function(a) { d <- read_valid_chunks(a); wilson(sum(d$d05), sum(d$reps)) })
    s2_rates <- lapply(s2_ids, function(a) { d <- read_valid_chunks(a); sum(d$d05) / sum(d$reps) })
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
}

## ---- S4 -------------------------------------------------------------------
for (arm in plan$id[plan$suite == "S4"]) {
  st <- arm_header(arm)
  if (st == "invalid") next
  rate_verdicts_on <<- (st == "complete" && integrity_ok)
  d <- read_valid_chunks(arm)
  if (is.null(d)) { add("No valid chunks present — arm not run."); add(""); next }
  planned <- plan_row(plan, arm)$total_reps
  add(sprintf("Family size %d, null outcomes %d, planted outcomes %d. Each cell below pools its own replicates (%d planned per cell).",
              d$n_null[1] + d$n_planted[1], d$n_null[1], d$n_planted[1], planned))
  for (rho in sort(unique(d$rho))) {
    for (pr in c("aovp", "honest")) {
      g <- d[d$rho == rho & d$procedure == pr, ]
      if (nrow(g) == 0) next
      n <- sum(g$reps)
      lbl <- sprintf("rho = %s, procedure = %s", format(rho), pr)
      add(sprintf("### %s — %d of %d replicates", lbl, n, planned))
      if (d$n_planted[1] == 0) {
        rate_line("Family-wise error rate (Holm)", sum(g$fwer_reps), n, .05)
        if (st == "complete" && integrity_ok) {
          ci <- wilson(sum(g$fwer_reps), n)
          add(if (ci[1] > .05) "**Verdict (S4 rule): Holm FAILS to control FWER with this procedure's p-values** (interval excludes .05 from above)."
              else if (ci[2] < .05) "**Verdict (S4 rule): FWER below nominal at this precision** (interval lies entirely below .05)."
              else "**Verdict (S4 rule): inconclusive at this precision** (interval includes .05; not proof of exact calibration).")
        }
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
if ("s5_real" %in% plan$id) {
  st <- arm_header("s5_real")
  rate_verdicts_on <<- (st == "complete" && integrity_ok)
  if (st != "invalid") {
    d5 <- read_valid_chunks("s5_real")
    if (is.null(d5)) {
      add("No valid chunks present — arm not run (or skipped; see work/logs/prep-s5.log and work/s5-status.txt).")
    } else {
      add("Caveat (registered): group labels are random by construction, so the null is true for every split; any excess rejection is a property of the procedure on real, non-normal measurements.")
      add("Paired reference (amendment A3): on a preselected subset of splits (first 1,000 replicates of each chunk; 100,000 per measure at the registered scale — PROVISIONAL pending the blinded timing pilot), the same assignment is also tested by an independent-uniform-permutation reference (B = 5000, plus-one, mean-difference statistic). Participant-level measurements never leave the machine that holds the HCP data; only these aggregate counts are reported.")
      for (mn in unique(d5$measure)) {
        dd <- d5[d5$measure == mn, ]
        n <- sum(dd$reps)
        add(sprintf("### %s (pool n=%d, splits pooled %d)", mn, dd$n_subj[1], n))
        if (dd$n_subj[1] < 391) { add("- Skipped: pool below 391 subjects."); next }
        rate_line("aovp default p<.05", sum(dd$d05), n, .05)
        rate_line("aovp default p<.001", sum(dd$d001), n, .001)
        add(sprintf("- Literal zeros: %d (%s)", sum(dd$dzero), fmt_pct(sum(dd$dzero) / n)))
        pn <- sum(dd$paired_n)
        if (pn > 0) {
          b5 <- sum(dd$pr05_both); a5 <- sum(dd$pr05_aovp_only)
          r5 <- sum(dd$pr05_ref_only); n5 <- sum(dd$pr05_neither)
          b1 <- sum(dd$pr001_both); a1 <- sum(dd$pr001_aovp_only)
          r1 <- sum(dd$pr001_ref_only); n1 <- sum(dd$pr001_neither)
          add(sprintf("- Paired subset: %d splits. At .05 — both reject %d, aovp only %d, reference only %d, neither %d; aovp rate %s vs reference rate %s on the SAME splits (paired difference %+.2f points).",
                      pn, b5, a5, r5, n5, fmt_pct((b5 + a5) / pn), fmt_pct((b5 + r5) / pn),
                      100 * (a5 - r5) / pn))
          add(sprintf("- Paired subset at .001 — both reject %d, aovp only %d, reference only %d, neither %d.",
                      b1, a1, r1, n1))
        }
        if (st == "complete" && integrity_ok) {
          ci <- wilson(sum(dd$d05), n)
          add(if (ci[1] > .05) "**Verdict (S5 rule): above nominal at .05 — manufactures signal on this measure.**"
              else if (ci[2] < .05) "**Verdict (S5 rule): below nominal at .05 for this measure.**"
              else "**Verdict (S5 rule): inconclusive at .05 for this measure (interval includes .05).**")
        }
      }
    }
  }
  add("")
}

## ---- M1 mechanism experiment ------------------------------------------------
if ("m1_mech" %in% plan$id) {
  st <- arm_header("m1_mech")
  rate_verdicts_on <<- (st == "complete" && integrity_ok)
  if (st != "invalid") {
    d <- read_valid_chunks("m1_mech")
    if (is.null(d)) {
      add("No valid chunks present — arm not run.")
    } else {
      n <- sum(d$reps)
      add(sprintf("Replicates pooled: %d of %d planned. Five methods on IDENTICAL datasets per replicate (REGISTRATION.md A3).", n, plan_row(plan, "m1_mech")$total_reps))
      add("Contrasts: (iii) vs (iv) isolates the counting rule (same draws); (iii)/(iv) vs (i)/(ii) reflects sampler dependence + adaptive stopping jointly; (i) vs (ii) is the stopping-tolerance sensitivity. Swap-chain dependence alone is NOT isolated (no chain tracer in this build).")
      methods <- list(
        a = "(i) aovp defaults (Ca = 0.1)",
        b = "(ii) aovp Ca = 0.001",
        c = "(iii) independent permutations, raw b/B",
        e = "(iv) independent permutations, plus-one",
        f = "(v) parametric pooled F")
      for (p in names(methods)) {
        rate_line(sprintf("%s p<.05", methods[[p]]), sum(d[[paste0(p, "05")]]), n, .05)
        rate_line(sprintf("%s p<.001", methods[[p]]), sum(d[[paste0(p, "001")]]), n, .001)
        add(sprintf("- %s literal zeros: %d (%s)", methods[[p]],
                    sum(d[[paste0(p, "zero")]]), fmt_pct(sum(d[[paste0(p, "zero")]]) / n)))
      }
      add(sprintf("- Paired discordance (i) vs (iv) at .05: both reject %d, (i) only %d, (iv) only %d, neither %d.",
                  sum(d$pb05), sum(d$pi05), sum(d$pv05), sum(d$pn05)))
      add(sprintf("- Paired discordance (i) vs (iv) at .001: both reject %d, (i) only %d, (iv) only %d, neither %d.",
                  sum(d$pb001), sum(d$pi001), sum(d$pv001), sum(d$pn001)))
    }
  }
  add("")
}

add("Per REGISTRATION.md: no result in this suite counts false findings in the original paper or implies intent.")

writeLines(L, out_path)
cat("Wrote ", out_path, "\n", sep = "")
if (length(failures) > 0) {
  cat("AGGREGATION INCOMPLETE OR INVALID — exit 1. Causes:\n")
  for (f in failures) cat("- ", f, "\n", sep = "")
  quit(status = 1)
}
cat("All planned arms complete and valid.\n")
