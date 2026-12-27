# Aggregator: pool chunk CSVs into RESULTS-PC.md with Wilson 95%
# intervals and verdicts against REGISTRATION.md's decision rules.
# Usage: Rscript aggregate.R <suite_root> [plan_override.csv]
#
# A6 supersedes A3 partial-arm reporting: every enabled arm must be
# complete and valid before any pooled rates or scientific verdicts appear.
# A failed production aggregate retires stale RESULTS-PC.md and writes only
# AGGREGATION-STATUS.md with status and file-level reasons. It exits 1.
# A successful aggregate writes RESULTS-PC.md, then exits 0.
# The optional plan_override.csv (columns id,total_reps,chunk_reps)
# exists for the test suite's miniature plans; production runs never
# pass it.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: aggregate.R <suite_root> [plan_override.csv]")
suite_root <- args[1]
ca <- commandArgs(trailingOnly = FALSE)
file_arg <- sub("^--file=", "", ca[grepl("^--file=", ca)])
r_dir <- if (length(file_arg) > 0) dirname(normalizePath(file_arg)) else file.path(suite_root, "R")
fixture <- length(args)==3 && args[2]=="--synthetic-fixture"
out_path <- file.path(suite_root,if(fixture) "RESULTS-FIXTURE.md" else "RESULTS-PC.md")
# Retire obsolete success before any sourced script can fail.
status_path <- if(fixture) out_path else file.path(suite_root,"AGGREGATION-STATUS.md")
for(path in unique(c(out_path,status_path))) {
  if(file.exists(path)&&!file.rename(path,tempfile(".previous-report.",tmpdir=suite_root)))
    stop("cannot invalidate stale report")
}
source(file.path(r_dir, "common.R"))
source(file.path(r_dir, "chunk-lib.R"))   # S5_MEASURES (definitions only)
source(file.path(r_dir, "validate.R"))
source(file.path(r_dir,"provenance.R"))

# Fixtures cannot write the production report or establish a scientific verdict.
fixture <- length(args)==3 && args[2]=="--synthetic-fixture"
out_path <- file.path(suite_root,if(fixture) "RESULTS-FIXTURE.md" else "RESULTS-PC.md")
atomic_report <- function(lines, destination=out_path) {
  tmp <- tempfile(".report.tmp.",tmpdir=suite_root)
  on.exit(unlink(tmp),add=TRUE)
  writeLines(lines,tmp)
  # Move aside a previous canonical report first (including on Windows);
  # a failed replacement cannot masquerade as a current success.
  if (file.exists(destination)) {
    prior <- tempfile(".previous-report.",tmpdir=suite_root)
    if (!file.rename(destination,prior)) stop("cannot retire previous report")
  }
  if (!file.rename(tmp,destination)) stop("atomic report replacement failed")
}
failures <- character(0)
run_id <- if(fixture) "SYNTHETIC-FIXTURE" else ""
plan <- tryCatch({
  if(fixture) {
    ov <- read.csv(args[3],stringsAsFactors=FALSE,check.names=FALSE)
    if (!identical(names(ov),c("id","total_reps","chunk_reps"))||anyDuplicated(ov$id)||
        anyNA(ov)||!all(ov$id %in% MANIFEST$id)||any(ov$chunk_reps<=0)||
        any(ov$total_reps<=0)||any(ov$total_reps%%ov$chunk_reps!=0))
      stop("invalid synthetic fixture plan")
    data.frame(id=ov$id,suite=MANIFEST$suite[match(ov$id,MANIFEST$id)],
      total_reps=ov$total_reps,chunk_reps=ov$chunk_reps,stringsAsFactors=FALSE)
  } else {
    if(length(args)!=1) stop("production does not permit a plan override")
    if(!identical(normalizePath(r_dir),normalizePath(file.path(suite_root,"R"))))stop("executing source differs from verified root")
    run_id <- verify_runtime(suite_root)
    canonical_plan(suite_root,run_id)
  }
},error=function(e){
  # Never retain a stale success or emit values from an invalid manifest.
  atomic_report(c("# INTEGRITY FAILURE — no verdict",if(fixture) "SYNTHETIC FIXTURE ONLY" else "PRODUCTION INVALID",
                  conditionMessage(e)),status_path)
  quit(status=1)
})
chunk_dir <- file.path(suite_root,"work","chunks")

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
# Fail before any pooling, primary-reference statistics, or local-arm verdicts.
# Status reports carry only operational counts and named missing/invalid files.
if(length(failures)>0) {
  label <- if(integrity_ok) "INCOMPLETE" else "INVALID / INTEGRITY FAILURE"
  problems <- unlist(lapply(plan$id,function(a)val[[a]]$problems),use.names=FALSE)
  atomic_report(c(paste0("# ",label," — no scientific output"),
    if(fixture) "SYNTHETIC FIXTURE ONLY" else paste0("Production run ID: ",run_id),
    failures,problems),status_path)
  cat("AGGREGATION INCOMPLETE OR INVALID — exit 1. See ",status_path,"\n",sep="")
  quit(status=1)
}

# Pool exactly the in-memory validated snapshot, not re-opened files.
read_valid_chunks <- function(arm_id) if(integrity_ok) val[[arm_id]]$data else NULL

L <- character(0)
add <- function(...) L <<- c(L, paste0(...))
add("# Atilano-Barbosa Permutation Audit — results")
add(if(fixture) "**SYNTHETIC FIXTURE ONLY — no scientific verdict.**" else paste0("Production run ID: ",run_id))
add("Wilson intervals are pointwise Monte Carlo intervals conditional on the simulated design, not participant-population inference.")
add("")
add(sprintf("Suite version %s (amendment %s). Design and decision rules: REGISTRATION.md (original registration plus amendments A1, A2, A3, A4, A5, proposed A6).",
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
  if (!is.null(nominal) && rate_verdicts_on && !fixture) {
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
  rate_verdicts_on <<- (st == "complete" && integrity_ok && !fixture)
  if(startsWith(arm,"s3_")) rate_verdicts_on <- FALSE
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
    plabel <- if(arm %in% c("s1a","s1b")) "pooled-F (unequal-variance diagnostic)" else "parametric reference"
    nom05 <- if(arm %in% c("s1a","s1b")||startsWith(arm,"s3_")) NULL else .05
    nom001 <- if(is.null(nom05)) NULL else .001
    rate_line(paste0(plabel," p<.05"), sum(d$p05), n, nom05)
    rate_line(paste0(plabel," p<.001"), sum(d$p001), n, nom001)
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
  if (st == "complete" && integrity_ok && !fixture) {
    suite <- plan_row(plan, arm)$suite
    if (suite == "S1") {
      ci <- wilson(sum(d$d05), n)
      add(if (ci[1] > .05) "**Verdict (S1 rule): above nominal at .05 — rejection rate above nominal under this simulated null.**"
          else if (ci[2] < .05) "**Verdict (S1 rule): below nominal at .05.**"
          else "**Verdict (S1 rule): inconclusive at .05 (Wilson interval includes .05).**")
    }
    if (suite == "S3") {
      pow_d <- sum(d$d05) / n; pow_p <- sum(d$p05) / n
      add(sprintf("- Power at .05: aovp default %s vs parametric %s (difference %+.2f points); power minus the primary-run null rate (%s, sourced in R/common.R PRIMARY_RUN_REFERENCE): %s",
                  fmt_pct(pow_d, 2), fmt_pct(pow_p, 2), 100 * (pow_d - pow_p),
                  fmt_pct(PRIMARY_RUN_REFERENCE$aovp_default_05, 2),
                  fmt_pct(pow_d - PRIMARY_RUN_REFERENCE$aovp_default_05, 2)))
      add(if (pow_d >= pow_p - 0.02) "**Registered per-d descriptive point comparison:** power no more than 2 points below; this does not establish noninferiority."
          else "**Registered per-d descriptive point comparison:** power more than 2 points below comparator; no noninferiority claim.")
    }
  }
  add("")
}

## ---- S2 cross-scale verdict ----------------------------------------------
s2_ids <- c("s2_x1", "s2_x001", "s2_x0001", "s2_x1000")
if (all(s2_ids %in% plan$id)) {
  add("## S2 cross-scale verdict")
  s2_all_complete <- all(vapply(s2_ids, function(a) val[[a]]$status == "complete", logical(1)))
  if (!s2_all_complete || !integrity_ok || fixture) {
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
                  if (overlap) "intervals overlap: no registered difference demonstrated; not evidence of invariance"
                  else "**intervals do not overlap: rescaling matters at this scale**"))
    }
  }
  add("")
}

## ---- S4 -------------------------------------------------------------------
for (arm in plan$id[plan$suite == "S4"]) {
  st <- arm_header(arm)
  if (st == "invalid") next
  rate_verdicts_on <<- (st == "complete" && integrity_ok && !fixture)
  d <- read_valid_chunks(arm)
  if (is.null(d)) { add("No valid chunks present — arm not run."); add(""); next }
  planned <- plan_row(plan, arm)$total_reps
  add(sprintf("Family size %d, null outcomes %d, planted outcomes %d. Each cell below pools its own replicates (%d planned per cell).",
              d$n_null[1] + d$n_planted[1], d$n_null[1], d$n_planted[1], planned))
  for (rho in c(.3,.45,.6)) {
    for (pr in c("aovp", "honest")) {
      g <- d[d$rho == rho & d$procedure == pr, ]
      if (nrow(g) != val[[arm]]$valid_chunks || sum(g$reps) != val[[arm]]$valid_reps) stop("S4 pooled denominator mismatch")
      n <- sum(g$reps)
      lbl <- sprintf("rho = %s, procedure = %s", format(rho), pr)
      add(sprintf("### %s — %d of %d replicates", lbl, n, planned))
      if (d$n_planted[1] == 0) {
        rate_line("Family-wise error rate (Holm)", sum(g$fwer_reps), n, .05)
        if (st == "complete" && integrity_ok && !fixture) {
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

# Conservative simultaneous 95% difference bound: each exclusive
# proportion gets a 97.5% Wilson interval; union bound covers both.
paired_line <- function(label,u,v,n) {
  if(n<=0)return(invisible(NULL))
  # Clopper-Pearson binomial marginal intervals (97.5% each) give a
  # conservative simultaneous 95% bound without zero-width Wald intervals.
  a<-binom.test(u,n,conf.level=.975)$conf.int
  b<-binom.test(v,n,conf.level=.975)$conf.int
  add(sprintf("- %s paired difference %+.3f points; conservative 95%% bound [%+.3f,%+.3f] points.",
       label,100*(u-v)/n,100*(a[1]-b[2]),100*(a[2]-b[1])))
}

## ---- S5 -------------------------------------------------------------------
if ("s5_real" %in% plan$id) {
  st <- arm_header("s5_real")
  rate_verdicts_on <<- (st == "complete" && integrity_ok && !fixture)
  if (st != "invalid") {
    d5 <- read_valid_chunks("s5_real")
    if (is.null(d5)) {
      if(!integrity_ok)add("S5 results suppressed because run integrity failed.")
      else if(plan_row(plan,"s5_real")$total_reps==0){
        if(file.exists(file.path(suite_root,"work","s5-skipped.txt")))add("S5 optional skip: private input absent.")
        else add("S5 disabled; no participant measurements accessed.")
      }else add("S5 incomplete: no valid chunks yet.")
    } else {
      add("Caveat (registered): group labels are random by construction, so the null is true for every split; any excess rejection is a property of the procedure on real, non-normal measurements.")
      add("Paired reference (amendment A3): on a preselected subset of splits (first 1,000 replicates of each chunk; 100,000 per measure at the registered scale — PROVISIONAL pending the blinded timing pilot), the same assignment is also tested by an independent-uniform-permutation reference (B = 5000, plus-one, mean-difference statistic). Participant-level measurements never leave the machine that holds the HCP data; only these aggregate counts are reported.")
      for (mn in unique(d5$measure)) {
        dd <- d5[d5$measure == mn, ]
        n <- sum(dd$reps)
        if(nrow(dd)!=val[["s5_real"]]$valid_chunks || n!=val[["s5_real"]]$valid_reps)stop("S5 pooled denominator mismatch")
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
          paired_line("S5 .05 aovp minus reference",a5,r5,pn)
          paired_line("S5 .001 aovp minus reference",a1,r1,pn)
          add(sprintf("- Paired subset at .001 — both reject %d, aovp only %d, reference only %d, neither %d.",
                      b1, a1, r1, n1))
        }
        if (st == "complete" && integrity_ok && !fixture) {
          ci <- wilson(sum(dd$d05), n)
          add(if (ci[1] > .05) "**Verdict (S5 rule): above nominal at .05 — rejection rate above nominal under randomized labels.**"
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
  rate_verdicts_on <<- (st == "complete" && integrity_ok && !fixture)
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
      add("Raw and plus-one counting necessarily give identical rejection counts at strict .05 and .001 with B=5000. These cutoffs cannot explain historical inflation by counting alone.")
      add(sprintf("- First-step Holm thresholds (not whole-family FWER): .05/51 raw %d, plus-one %d, difference %d; .05/68 raw %d, plus-one %d, difference %d.",
        sum(d$c51),sum(d$e51),sum(d$c51-d$e51),sum(d$c68),sum(d$e68),sum(d$c68-d$e68)))
      paired_line("M1 .05 (i) minus (iv)",sum(d$pi05),sum(d$pv05),n)
      paired_line("M1 .001 (i) minus (iv)",sum(d$pi001),sum(d$pv001),n)
      add(sprintf("- Paired discordance (i) vs (iv) at .05: both reject %d, (i) only %d, (iv) only %d, neither %d.",
                  sum(d$pb05), sum(d$pi05), sum(d$pv05), sum(d$pn05)))
      add(sprintf("- Paired discordance (i) vs (iv) at .001: both reject %d, (i) only %d, (iv) only %d, neither %d.",
                  sum(d$pb001), sum(d$pi001), sum(d$pv001), sum(d$pn001)))
    }
  }
  add("")
}

add("Per REGISTRATION.md: no result in this suite counts false findings in the original paper or implies intent.")

if (!fixture) {
  final_id <- tryCatch(verify_production_run(suite_root),error=function(e) "")
  if (!identical(final_id,run_id) || (integrity_ok && !verify_chunk_inventory(chunk_dir,val$inventory))) {
    atomic_report(c("# INTEGRITY FAILURE — no scientific output","Run identity or sealed chunk inventory changed during aggregation"),status_path)
    quit(status=1)
  }
}
atomic_report(L)
cat("Wrote ", out_path, "\n", sep = "")
if (length(failures) > 0) {
  cat("AGGREGATION INCOMPLETE OR INVALID — exit 1. Causes:\n")
  for (f in failures) cat("- ", f, "\n", sep = "")
  quit(status = 1)
}
cat("All planned arms complete and valid.\n")
