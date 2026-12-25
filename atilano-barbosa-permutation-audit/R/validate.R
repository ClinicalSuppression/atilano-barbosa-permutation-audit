# Chunk validation contract — amendment A3 (REGISTRATION.md).
#
# ONE strict validator for chunk CSVs, used by:
#   - R/worker.R        (resume-skip only when valid; publish only validated)
#   - R/aggregate.R     (no verdicts for an arm unless its chunk set is
#                        complete and fully valid)
#   - SuiteCommon.psm1  (Get-SuiteProgress mirrors this contract in
#                        PowerShell from the same profiles in
#                        scenarios.json; both implementations are tested
#                        against the same fixtures)
#
# A chunk is valid iff ALL of these hold:
#   * filename is exactly "<arm>__c%04d.csv" for an expected chunk index;
#   * every row's `suite_version` equals SUITE_VERSION (era binding: chunk
#     files from any other suite version — e.g. A1/A2-era files, which lack
#     the column entirely — are rejected, never pooled);
#   * every row's scenario/chunk/rstart/reps match the plan exactly
#     (rstart = (chunk-1)*chunkReps + 1; reps = the planned chunk width,
#     or the remainder for a final partial chunk);
#   * the profile-specific row set is exact (S4: exactly the 3 rho x 2
#     procedure cells; S5: exactly the 8 registered measures; others:
#     exactly 1 row);
#   * every tally is a finite integer in range, with the nesting
#     count(.05) >= count(.001) >= count(.05/51) >= count(.05/68) >=
#     count(==0) >= 0 and no count above reps (profile-specific bounds
#     for S4/S5/mechanism tallies are checked too);
#   * elapsed_s is a single finite number >= 0, identical on all rows.
#
# A chunk DIRECTORY is complete for an arm iff every expected chunk file
# is present and valid, and no unexpected .csv file is present. Abandoned
# temp files ("*.tmp.*") are ignored everywhere: they are not chunks.

## ---------- plan ----------------------------------------------------------

# The production plan, derived from MANIFEST. aggregate.R may substitute a
# miniature plan (tests only) via a CSV with columns id,total_reps,
# chunk_reps; chunk CONTENT identity (scenario, version, cells) is always
# checked against the arm's registered profile regardless of the plan.
suite_plan <- function() {
  data.frame(id = MANIFEST$id, suite = MANIFEST$suite,
             total_reps = MANIFEST$total_reps,
             chunk_reps = MANIFEST$chunk_reps,
             stringsAsFactors = FALSE)
}

# The plan a run actually uses. Run-Suite.ps1 writes work/plan.csv from
# its scenario plan (which reflects config: S5 scale, S5 mode/skip) at
# every launch; worker.R and aggregate.R prefer it when present, so the
# validator always checks against the plan the launcher used — including
# miniature plans in tests. Falls back to the MANIFEST plan.
load_run_plan <- function(suite_root) {
  p <- file.path(suite_root, "work", "plan.csv")
  if (file.exists(p)) {
    ov <- read.csv(p, stringsAsFactors = FALSE)
    return(data.frame(id = ov$id,
                      suite = MANIFEST$suite[match(ov$id, MANIFEST$id)],
                      total_reps = ov$total_reps, chunk_reps = ov$chunk_reps,
                      stringsAsFactors = FALSE))
  }
  suite_plan()
}

plan_row <- function(plan, arm_id) {
  r <- plan[plan$id == arm_id, ]
  if (nrow(r) != 1) stop("arm not in plan: ", arm_id)
  r
}

plan_n_chunks <- function(plan, arm_id) {
  r <- plan_row(plan, arm_id)
  if (r$total_reps == 0) return(0L)
  as.integer(ceiling(r$total_reps / r$chunk_reps))
}

plan_chunk_reps <- function(plan, arm_id, chunk) {
  r <- plan_row(plan, arm_id)
  as.integer(min(r$chunk_reps, r$total_reps - (chunk - 1) * r$chunk_reps))
}

chunk_filename <- function(arm_id, chunk) sprintf("%s__c%04d.csv", arm_id, chunk)

## ---------- scalar helpers -------------------------------------------------

.is_count <- function(x, lo, hi) {
  is.numeric(x) && length(x) == 1 && is.finite(x) &&
    x == floor(x) && x >= lo && x <= hi
}

# Check one 5-tally set (prefix p): columns p05,p001,p51,p68,pzero.
.check_tally5 <- function(df, p, reps, errs) {
  cols <- paste0(p, c("05", "001", "51", "68", "zero"))
  for (cl in cols) if (!cl %in% names(df)) return(c(errs, paste0("missing column ", cl)))
  v <- suppressWarnings(as.numeric(c(df[[cols[1]]], df[[cols[2]]], df[[cols[3]]],
                                     df[[cols[4]]], df[[cols[5]]])))
  if (any(!is.finite(v)) || any(v != floor(v)) || any(v < 0) || any(v > reps))
    return(c(errs, paste0("tally ", p, ": counts must be integers in [0, reps]")))
  if (!(v[1] >= v[2] && v[2] >= v[3] && v[3] >= v[4] && v[5] <= v[4]))
    return(c(errs, paste0("tally ", p, ": nesting 05>=001>=51>=68>=zero violated (",
                          paste(v, collapse = ","), ")")))
  errs
}

## ---------- per-chunk validation ------------------------------------------

# Validate an already-read chunk data.frame. Returns
# list(ok = logical, errors = character()).
validate_chunk_df <- function(df, arm_id, chunk, plan = suite_plan()) {
  errs <- character(0)
  pr <- plan_row(plan, arm_id)
  reps <- plan_chunk_reps(plan, arm_id, chunk)
  rstart <- (chunk - 1) * pr$chunk_reps + 1
  profile <- arm_profile(arm_id)

  if (!is.data.frame(df) || nrow(df) == 0) return(list(ok = FALSE, errors = "no rows"))
  if (!"suite_version" %in% names(df))
    return(list(ok = FALSE, errors = paste0(
      "missing suite_version column (pre-A3 chunk file; era mismatch)")))
  if (any(as.character(df$suite_version) != SUITE_VERSION))
    return(list(ok = FALSE, errors = paste0(
      "suite_version is not ", SUITE_VERSION, " (era mismatch)")))
  for (cl in c("scenario", "chunk", "rstart", "reps", "elapsed_s"))
    if (!cl %in% names(df)) errs <- c(errs, paste0("missing column ", cl))
  if (length(errs)) return(list(ok = FALSE, errors = errs))
  if (any(df$scenario != arm_id)) errs <- c(errs, "scenario column does not match arm")
  if (any(df$chunk != chunk)) errs <- c(errs, "chunk column does not match filename")
  if (any(df$rstart != rstart)) errs <- c(errs, sprintf("rstart must be %d", rstart))
  if (any(df$reps != reps)) errs <- c(errs, sprintf("reps must be %d", reps))
  el <- suppressWarnings(as.numeric(df$elapsed_s))
  if (any(!is.finite(el)) || any(el < 0) || length(unique(el)) != 1)
    errs <- c(errs, "elapsed_s must be one finite number >= 0, identical on all rows")
  if (length(errs)) return(list(ok = FALSE, errors = errs))

  if (profile %in% c("tally5x5", "tally5x5_oracle")) {
    if (nrow(df) != 1) errs <- c(errs, "expected exactly 1 row")
    for (p in c("d", "t", "p", "w")) errs <- .check_tally5(df, p, reps, errs)
    if (profile == "tally5x5_oracle") errs <- .check_tally5(df, "o", reps, errs)
  } else if (profile == "s4cells") {
    for (cl in c("rho", "procedure", "fwer_reps", "false_holm_sum",
                 "planted_disc_sum", "total_disc_sum", "n_null", "n_planted"))
      if (!cl %in% names(df)) errs <- c(errs, paste0("missing column ", cl))
    if (length(errs)) return(list(ok = FALSE, errors = errs))
    m <- if (grepl("f51", arm_id)) 51L else 68L
    n_planted <- if (grepl("sparse", arm_id)) as.integer(floor(0.1 * m)) else 0L
    n_null <- m - n_planted
    if (nrow(df) != 6) {
      errs <- c(errs, "expected exactly 6 rows (3 rho x 2 procedures)")
    } else {
      keys <- paste(df$rho, df$procedure)
      want <- paste(rep(c(0.3, 0.45, 0.6), each = 2), rep(c("aovp", "honest"), 3))
      if (!setequal(keys, want) || anyDuplicated(keys))
        errs <- c(errs, "rho x procedure cells are not exactly {0.3,0.45,0.6} x {aovp,honest}")
      for (i in seq_len(nrow(df))) {
        if (!.is_count(df$fwer_reps[i], 0, reps))
          errs <- c(errs, sprintf("row %d: fwer_reps out of [0, reps]", i))
        if (!.is_count(df$false_holm_sum[i], 0, reps * n_null))
          errs <- c(errs, sprintf("row %d: false_holm_sum out of range", i))
        if (!.is_count(df$planted_disc_sum[i], 0, reps * n_planted))
          errs <- c(errs, sprintf("row %d: planted_disc_sum out of range", i))
        if (!isTRUE(df$total_disc_sum[i] == df$false_holm_sum[i] + df$planted_disc_sum[i]))
          errs <- c(errs, sprintf("row %d: total_disc_sum != false + planted", i))
        if (!isTRUE(df$n_null[i] == n_null) || !isTRUE(df$n_planted[i] == n_planted))
          errs <- c(errs, sprintf("row %d: n_null/n_planted do not match the arm", i))
      }
    }
  } else if (profile == "s5measures") {
    for (cl in c("measure", "n_subj", "d05", "d001", "dzero", "paired_n",
                 "pr05_both", "pr05_aovp_only", "pr05_ref_only", "pr05_neither",
                 "pr001_both", "pr001_aovp_only", "pr001_ref_only", "pr001_neither"))
      if (!cl %in% names(df)) errs <- c(errs, paste0("missing column ", cl))
    if (length(errs)) return(list(ok = FALSE, errors = errs))
    if (nrow(df) != length(S5_MEASURES) || !setequal(df$measure, S5_MEASURES) ||
        anyDuplicated(df$measure)) {
      errs <- c(errs, "expected exactly one row per registered S5 measure (8 rows)")
    } else {
      for (i in seq_len(nrow(df))) {
        if (!.is_count(df$n_subj[i], 0, .Machine$integer.max))
          errs <- c(errs, sprintf("row %d: n_subj invalid", i))
        d05 <- df$d05[i]; d001 <- df$d001[i]; dz <- df$dzero[i]
        if (!.is_count(d05, 0, reps) || !.is_count(d001, 0, reps) ||
            !.is_count(dz, 0, reps) || !(dz <= d001 && d001 <= d05))
          errs <- c(errs, sprintf("row %d: S5 counts violate 0<=zero<=001<=05<=reps", i))
        if (isTRUE(df$n_subj[i] < N_TOT) && !(d05 == 0 && d001 == 0 && dz == 0))
          errs <- c(errs, sprintf("row %d: pool below %d but counts are nonzero", i, N_TOT))
        # Paired-reference tallies (amendment A3): four-way counts at .05
        # and .001 over the paired subset; margins must be consistent.
        pn <- df$paired_n[i]
        b5 <- df$pr05_both[i]; a5 <- df$pr05_aovp_only[i]
        r5 <- df$pr05_ref_only[i]; n5 <- df$pr05_neither[i]
        b1 <- df$pr001_both[i]; a1 <- df$pr001_aovp_only[i]
        r1 <- df$pr001_ref_only[i]; n1 <- df$pr001_neither[i]
        if (!.is_count(pn, 0, reps))
          errs <- c(errs, sprintf("row %d: paired_n out of [0, reps]", i))
        four <- c(b5, a5, r5, n5, b1, a1, r1, n1)
        if (any(!is.finite(suppressWarnings(as.numeric(four)))) ||
            any(as.numeric(four) != floor(as.numeric(four))) || any(as.numeric(four) < 0))
          errs <- c(errs, sprintf("row %d: paired four-way counts must be integers >= 0", i))
        if (isTRUE(b5 + a5 + r5 + n5 != pn) || isTRUE(b1 + a1 + r1 + n1 != pn))
          errs <- c(errs, sprintf("row %d: paired four-way counts do not sum to paired_n", i))
        if (isTRUE(b5 + a5 > d05) || isTRUE(b1 + a1 > d001))
          errs <- c(errs, sprintf("row %d: paired aovp rejections exceed the chunk's aovp totals", i))
        if (isTRUE(b1 > b5) || isTRUE(b1 + r1 > b5 + r5))
          errs <- c(errs, sprintf("row %d: paired .001 margins exceed .05 margins", i))
        if (isTRUE(df$n_subj[i] < N_TOT) && isTRUE(pn != 0))
          errs <- c(errs, sprintf("row %d: pool below %d but paired_n is nonzero", i, N_TOT))
      }
    }
  } else if (profile == "mech") {
    for (cl in c("pb05", "pi05", "pv05", "pn05", "pb001", "pi001", "pv001", "pn001"))
      if (!cl %in% names(df)) errs <- c(errs, paste0("missing column ", cl))
    if (length(errs)) return(list(ok = FALSE, errors = errs))
    if (nrow(df) != 1) errs <- c(errs, "expected exactly 1 row")
    for (p in c("a", "b", "c", "e", "f")) errs <- .check_tally5(df, p, reps, errs)
    for (lvl in c("05", "001")) {
      pb <- df[[paste0("pb", lvl)]]; pi <- df[[paste0("pi", lvl)]]
      pv <- df[[paste0("pv", lvl)]]; pn <- df[[paste0("pn", lvl)]]
      a_ct <- df[[paste0("a", lvl)]]; e_ct <- df[[paste0("e", lvl)]]
      if (!isTRUE(pb + pi + pv + pn == reps))
        errs <- c(errs, paste0("paired discordance at .", lvl, " does not sum to reps"))
      if (!isTRUE(pb + pi == a_ct))
        errs <- c(errs, paste0("paired discordance at .", lvl, ": both + (i)-only != method (i) rejections"))
      if (!isTRUE(pb + pv == e_ct))
        errs <- c(errs, paste0("paired discordance at .", lvl, ": both + (iv)-only != method (iv) rejections"))
    }
  }
  list(ok = length(errs) == 0, errors = errs)
}

# Validate one chunk FILE (name + contents). Never throws.
validate_chunk_file <- function(path, arm_id, chunk, plan = suite_plan()) {
  want <- chunk_filename(arm_id, chunk)
  if (basename(path) != want)
    return(list(ok = FALSE, errors = paste0("filename is not ", want)))
  df <- tryCatch(read.csv(path, stringsAsFactors = FALSE),
                 error = function(e) NULL)
  if (is.null(df)) return(list(ok = FALSE, errors = "unreadable CSV"))
  validate_chunk_df(df, arm_id, chunk, plan)
}

## ---------- publish --------------------------------------------------------

# Publish a finished chunk: validate the data.frame, write to a unique
# temp file in the chunk directory, RE-READ the temp file and validate
# what actually landed on disk, then rename into place. Refuses if the
# destination already exists (published chunks are immutable; an invalid
# existing file is preserved for investigation and reported, never
# silently overwritten or skipped).
publish_chunk_csv <- function(df, path, arm_id, chunk, plan = suite_plan()) {
  v <- validate_chunk_df(df, arm_id, chunk, plan)
  if (!v$ok) stop("chunk failed validation before publish: ",
                  paste(v$errors, collapse = "; "))
  if (file.exists(path)) stop("destination already exists: ", path)
  tmp <- sprintf("%s.tmp.%d.%d", path, Sys.getpid(),
                 sample.int(.Machine$integer.max, 1L))
  write.csv(df, tmp, row.names = FALSE)
  back <- tryCatch(read.csv(tmp, stringsAsFactors = FALSE), error = function(e) NULL)
  v2 <- if (is.null(back)) list(ok = FALSE, errors = "re-read of temp file failed")
        else validate_chunk_df(back, arm_id, chunk, plan)
  if (!v2$ok) { unlink(tmp); stop("published chunk failed re-read validation: ",
                                   paste(v2$errors, collapse = "; ")) }
  if (file.exists(path)) { unlink(tmp); stop("destination appeared during publish: ", path) }
  if (!file.rename(tmp, path)) { unlink(tmp); stop("could not rename ", tmp, " to ", path) }
  invisible(path)
}

## ---------- whole-directory validation -------------------------------------

# Validate every planned arm against a chunk directory.
# Returns a list with one entry per arm:
#   list(status = "complete"|"incomplete"|"invalid",
#        valid_chunks, n_chunks, valid_reps,
#        problems = character()  (named, file-level causes))
# plus $unexpected: files in the directory that belong to no planned chunk.
validate_chunk_dir <- function(chunk_dir, plan = suite_plan()) {
  out <- list()
  expected <- character(0)
  all_files <- if (dir.exists(chunk_dir))
    list.files(chunk_dir, pattern = "\\.csv$", full.names = FALSE) else character(0)
  for (arm in plan$id) {
    nch <- plan_n_chunks(plan, arm)
    problems <- character(0); valid <- 0L; valid_reps <- 0L
    if (nch > 0) {
      for (ch in seq_len(nch)) {
        fn <- chunk_filename(arm, ch)
        expected <- c(expected, fn)
        p <- file.path(chunk_dir, fn)
        if (!file.exists(p)) { problems <- c(problems, paste0("MISSING ", fn)); next }
        v <- validate_chunk_file(p, arm, ch, plan)
        if (v$ok) {
          valid <- valid + 1L
          valid_reps <- valid_reps + plan_chunk_reps(plan, arm, ch)
        } else {
          problems <- c(problems, paste0("INVALID ", fn, ": ",
                                         paste(v$errors, collapse = "; ")))
        }
      }
    }
    status <- if (length(problems) == 0 && valid == nch) "complete"
              else if (any(startsWith(problems, "INVALID"))) "invalid"
              else "incomplete"
    out[[arm]] <- list(status = status, valid_chunks = valid, n_chunks = nch,
                       valid_reps = valid_reps, problems = problems)
  }
  out$unexpected <- setdiff(all_files, expected)
  out
}
