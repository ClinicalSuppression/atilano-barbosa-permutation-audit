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

# A4: exact schema prevents surplus columns (including participant identifiers).
chunk_columns <- function(profile, bound = FALSE) {
  base <- c("scenario","chunk","rstart","reps","elapsed_s","suite_version")
  tally <- function(prefix) unlist(lapply(prefix, function(p) paste0(p,c("05","001","51","68","zero"))), use.names=FALSE)
  extra <- switch(profile,
    tally5x5=tally(c("d","t","p","w")),
    tally5x5_oracle=tally(c("d","t","p","w","o")),
    s4cells=c("rho","procedure","fwer_reps","false_holm_sum","planted_disc_sum","total_disc_sum","n_null","n_planted"),
    s5measures=c("measure","n_subj","d05","d001","dzero","paired_n",
      unlist(lapply(c("05","001"), function(q) paste0("pr",q,"_",c("both","aovp_only","ref_only","neither"))),use.names=FALSE)),
    mech=c(tally(c("a","b","c","e","f")), "pb05","pi05","pv05","pn05","pb001","pi001","pv001","pn001"),
    stop("unknown profile"))
  c(base,extra,if(bound) "run_id")
}

paired_nested <- function(b5,a5,r5,b1,a1,r1) {
  b1 <= b5 && b1+a1 <= b5+a5 && b1+r1 <= b5+r5 &&
    b1+a1+r1 <= b5+a5+r5
}

# Canonical S4 cell keys are exact integer indices, not formatted doubles.
s4_cell_keys <- function(df) {
  ri <- vapply(df$rho,function(r) {
    k<-which(r==c(.3,.45,.6));if(length(k)==1L) k else NA_integer_
  },integer(1))
  pi<-match(df$procedure,c("aovp","honest"))
  if(anyNA(ri)||anyNA(pi))return(rep(NA_integer_,nrow(df)))
  as.integer(2L*(ri-1L)+pi)
}
s4_pooled_ok <- function(df,expected_reps,expected_chunks) {
  if(is.null(df))return(expected_reps==0&&expected_chunks==0)
  keys<-s4_cell_keys(df)
  if(anyNA(keys)||length(keys)!=6L*expected_chunks)return(FALSE)
  all(vapply(seq_len(6L),function(k) {
    z<-df[keys==k,,drop=FALSE]
    nrow(z)==expected_chunks&&!anyDuplicated(z$chunk)&&sum(z$reps)==expected_reps
  },logical(1)))
}
## ---------- per-chunk validation ------------------------------------------

# Validate an already-read chunk data.frame. Returns
# list(ok = logical, errors = character()).
validate_chunk_df <- function(df, arm_id, chunk, plan = suite_plan()) {
  errs <- character(0)
  pr <- plan_row(plan, arm_id)
  if (!.is_count(chunk,1,plan_n_chunks(plan,arm_id))) return(list(ok=FALSE,errors="chunk index outside plan"))
  reps <- plan_chunk_reps(plan, arm_id, chunk)
  rstart <- (chunk - 1) * pr$chunk_reps + 1
  profile <- arm_profile(arm_id)

  if (!is.data.frame(df) || nrow(df) == 0) return(list(ok = FALSE, errors = "no rows"))
  if (anyDuplicated(names(df)) || !setequal(names(df),chunk_columns(profile,"run_id" %in% names(plan))))
    return(list(ok=FALSE,errors="chunk columns differ from exact registered schema"))
  if (anyNA(df)) return(list(ok=FALSE,errors="missing or malformed chunk value"))
  if ("run_id" %in% names(plan) && any(as.character(df$run_id) != as.character(pr$run_id)))
    return(list(ok=FALSE,errors="run_id mismatch"))
  numeric_cols <- setdiff(names(df),c("scenario","suite_version","run_id","procedure","measure"))
  if (any(!vapply(df[numeric_cols],function(v) is.numeric(v)&&all(is.finite(v)),logical(1))))
    return(list(ok=FALSE,errors="invalid numeric chunk values"))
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
      keys <- s4_cell_keys(df)
      if (anyNA(keys) || !setequal(keys,seq_len(6L)) || anyDuplicated(keys))
        errs <- c(errs, "rho x procedure cells are not exactly {0.3,0.45,0.6} x {aovp,honest}")
      for (i in seq_len(nrow(df))) {
        if (!.is_count(df$fwer_reps[i], 0, reps))
          errs <- c(errs, sprintf("row %d: fwer_reps out of [0, reps]", i))
        if (!.is_count(df$false_holm_sum[i], 0, reps * n_null))
          errs <- c(errs, sprintf("row %d: false_holm_sum out of range", i))
        if (df$false_holm_sum[i] < df$fwer_reps[i] ||
            df$false_holm_sum[i] > df$fwer_reps[i] * n_null)
          errs <- c(errs, sprintf("row %d: FWER/false discovery invariant violated", i))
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
      pool<-attr(plan,"s5_pool_counts")
      if ("run_id" %in% names(plan)) {
        if(is.null(pool)||!identical(names(pool),S5_MEASURES)||
          !all(vapply(pool,.is_count,logical(1),lo=0,hi=.Machine$integer.max))||
          !any(pool>=N_TOT))return(list(ok=FALSE,errors="missing or invalid bound S5 pool counts"))
        if(any(df$n_subj!=unname(pool[df$measure])))return(list(ok=FALSE,errors="S5 pool counts contradict validated cache"))
      }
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
        expect_pn <- if (df$n_subj[i] >= N_TOT) min(reps,S5_PAIRED_PER_CHUNK) else 0L
        if (pn != expect_pn) errs <- c(errs,"paired_n does not equal registered count")
        if (d05-b5-a5 > reps-pn || d001-b1-a1 > d05-b5-a5)
          errs <- c(errs,"unpaired remainder violates denominator or nested margins")
        if (!paired_nested(b5,a5,r5,b1,a1,r1))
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
    if (nrow(df) != 1) return(list(ok=FALSE,errors=errs))
    if (!(df$c05==df$e05 && df$c001==df$e001 && df$c001==df$c51 &&
          df$e51==df$c68 && df$ezero==0 && df$e68>=df$czero))
      errs <- c(errs,"M1 shared-draw counting identities violated")
    if (!paired_nested(df$pb05,df$pi05,df$pv05,df$pb001,df$pi001,df$pv001))
      errs <- c(errs,"M1 paired thresholds not nested")
    for (lvl in c("05", "001")) {
      pb <- df[[paste0("pb", lvl)]]; pi <- df[[paste0("pi", lvl)]]
      pv <- df[[paste0("pv", lvl)]]; pn <- df[[paste0("pn", lvl)]]
      a_ct <- df[[paste0("a", lvl)]]; e_ct <- df[[paste0("e", lvl)]]
      if (!all(vapply(c(pb,pi,pv,pn),.is_count,logical(1),lo=0,hi=reps)))
        errs <- c(errs,"M1 paired cells must be nonnegative integers <= reps")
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

# A5: the scientific result bytes are sealed separately from the CSV.
# SHA-256 protects against accidental edits; the durable checkpoint inventory
# independently retains the receipts. This is not an adversarial signature.
chunk_sha256 <- function(path) {
  if(!file.exists(path))stop("missing hash input")
  exe<-unname(Sys.which("sha256sum"))
  if(nzchar(exe)) {
    x<-suppressWarnings(system2(exe,c("--",shQuote(path)),stdout=TRUE,stderr=TRUE))
    if(!is.null(attr(x,"status"))||length(x)!=1L)stop("SHA-256 command failed")
    h<-substr(x,1L,64L)
  } else {
    exe<-unname(Sys.which("certutil"))
    if(!nzchar(exe))stop("SHA-256 tool unavailable")
    x<-suppressWarnings(system2(exe,c("-hashfile",shQuote(path),"SHA256"),stdout=TRUE,stderr=TRUE))
    if(!is.null(attr(x,"status")))stop("SHA-256 command failed")
    x<-gsub("[[:space:]]","",x);h<-x[grepl("^[0-9a-fA-F]{64}$",x)]
  }
  if(length(h)!=1L||!grepl("^[0-9a-fA-F]{64}$",h))stop("invalid SHA-256 output")
  tolower(h)
}
receipt_path <- function(path) paste0(path,".sha256")
read_chunk_receipt <- function(path) {
  if(!file.exists(receipt_path(path)))stop("missing chunk receipt")
  h<-readLines(receipt_path(path),warn=FALSE)
  if(length(h)!=1L||!grepl("^[0-9a-f]{64}$",h))stop("invalid chunk receipt")
  h
}
snapshot_chunk <- function(path) {
  n<-file.info(path)$size
  if(length(n)!=1L||is.na(n)||n<=0||n>1024*1024)stop("invalid chunk byte size")
  b<-readBin(path,"raw",n=as.integer(n)+1L)
  if(length(b)!=n)stop("chunk size changed while reading")
  tmp<-tempfile("a5-snapshot-");writeBin(b,tmp)
  tmp
}

# Validate one chunk FILE (name + contents). Never throws.
validate_chunk_file <- function(path, arm_id, chunk, plan = suite_plan()) {
  want <- chunk_filename(arm_id, chunk)
  if (basename(path) != want)
    return(list(ok = FALSE, errors = paste0("filename is not ", want)))
  tmp<-NULL;hash<-NULL
  on.exit(if(!is.null(tmp))unlink(tmp),add=TRUE)
  df <- tryCatch({
    tmp<-snapshot_chunk(path)
    if("run_id" %in% names(plan)){
      hash<-chunk_sha256(tmp)
      if(!identical(hash,read_chunk_receipt(path)))stop("chunk checksum mismatch")
    }
    widths<-count.fields(tmp,sep=",",quote='"',comment.char="",blank.lines.skip=TRUE)
    if(length(widths)<2L||anyNA(widths)||any(widths!=widths[1]))stop("malformed row width")
    raw<-read.csv(tmp,stringsAsFactors=FALSE,check.names=FALSE,colClasses="character")
    numeric_cols<-setdiff(names(raw),c("scenario","suite_version","run_id","procedure","measure"))
    for(nm in numeric_cols){
      tok<-raw[[nm]]
      if(anyNA(tok))stop("missing numeric")
      if(nm=="rho"){
        if(any(!tok%in%c("0.3","0.45","0.6")))stop("noncanonical rho token")
      } else if(nm!="elapsed_s" && any(!grepl("^(0|[1-9][0-9]*)$",tok)))stop("noncanonical integer token")
      raw[[nm]]<-suppressWarnings(as.numeric(tok))
    }
    raw
  },error=function(e)e)
  if(inherits(df,"error"))return(list(ok=FALSE,errors="unreadable, unsealed or corrupt CSV"))
  v<-tryCatch(validate_chunk_df(df,arm_id,chunk,plan),error=function(e)list(ok=FALSE,errors=conditionMessage(e)))
  if(v$ok){v$data<-df;v$sha256<-hash}
  v
}

## ---------- publish --------------------------------------------------------

# Publish a finished chunk: validate the data.frame, write to a unique
# temp file in the chunk directory, RE-READ the temp file and validate
# what actually landed on disk, then rename into place. Refuses if the
# destination already exists (published chunks are immutable; an invalid
# existing file is preserved for investigation and reported, never
# silently overwritten or skipped).
publish_chunk_csv <- function(df, path, arm_id, chunk, plan = suite_plan(), before_publish=NULL) {
  v <- validate_chunk_df(df, arm_id, chunk, plan)
  if (!v$ok) stop("chunk failed validation before publish: ",
                  paste(v$errors, collapse = "; "))
  bound<-"run_id" %in% names(plan)
  if(file.exists(path)||(bound&&file.exists(receipt_path(path))))stop("destination or receipt already exists")
  tmp <- tempfile(pattern=paste0(basename(path),".tmp."),tmpdir=dirname(path))
  on.exit(unlink(tmp),add=TRUE)
  write.csv(df, tmp, row.names = FALSE)
  back <- tryCatch(read.csv(tmp, stringsAsFactors = FALSE, check.names=FALSE), error = function(e) NULL)
  v2 <- if (is.null(back)) list(ok = FALSE, errors = "re-read of temp file failed")
        else validate_chunk_df(back, arm_id, chunk, plan)
  if(!v2$ok)stop("published chunk failed re-read validation")
  same<-all(vapply(names(df),function(nm) {
    if(nm=="elapsed_s")return(isTRUE(all.equal(df[[nm]],back[[nm]],tolerance=1e-12,check.attributes=FALSE)))
    if(is.numeric(df[[nm]]))return(all(df[[nm]]==back[[nm]]))
    identical(as.character(df[[nm]]),as.character(back[[nm]]))
  },logical(1)))
  if(!same)stop("serialized result differs from intended row")
  rh<-NULL
  if(bound){
    rh<-tempfile("receipt.tmp.",tmpdir=dirname(path));on.exit(unlink(rh),add=TRUE)
    writeLines(chunk_sha256(tmp),rh,useBytes=TRUE)
  }
  if (file.exists(path)) { unlink(tmp); stop("destination appeared during publish: ", path) }
  # Hard link publishes an already validated same-directory file without
  # replacing an existing destination, including concurrent publishers.
  if(!is.null(before_publish))before_publish()
  if(!file.link(tmp,path))stop("atomic no-replacement publish failed")
  if(bound&&!file.link(rh,receipt_path(path)))stop("chunk not sealed; quarantine before resume")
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
  out <- list();inventory<-character(0)
  expected <- character(0)
  all_files <- if (dir.exists(chunk_dir))
    list.files(chunk_dir, pattern = "\\.csv$", full.names = FALSE, all.files=TRUE, ignore.case=TRUE) else character(0)
  for (arm in plan$id) {
    nch <- plan_n_chunks(plan, arm)
    problems <- character(0); valid <- 0L; valid_reps <- 0L; snapshots <- list(); pool <- NULL
    if (nch > 0) {
      for (ch in seq_len(nch)) {
        fn <- chunk_filename(arm, ch)
        expected <- c(expected, fn)
        p <- file.path(chunk_dir, fn)
        if (!file.exists(p)) { problems <- c(problems, paste0("MISSING ", fn)); next }
        v <- validate_chunk_file(p, arm, ch, plan)
        if (v$ok && arm=="s5_real") {
          psize <- setNames(v$data$n_subj,v$data$measure)[S5_MEASURES]
          if (!is.null(pool) && !identical(as.numeric(pool),as.numeric(psize)))
            v <- list(ok=FALSE,errors="S5 pool sizes changed across chunks")
          else pool <- psize
        }
        if (v$ok) {
          snapshots[[as.character(ch)]] <- v$data
          if(!is.null(v$sha256))inventory[fn]<-v$sha256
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
    data<-if(length(snapshots))do.call(rbind,snapshots) else NULL
    if(arm_profile(arm)=="s4cells"&&!s4_pooled_ok(data,valid_reps,valid)) {
      status<-"invalid";problems<-c(problems,"INVALID pooled S4 cell denominator");data<-NULL
    }
    out[[arm]]<-list(status=status,valid_chunks=valid,n_chunks=nch,
      valid_reps=valid_reps,problems=problems,data=data)
  }
  out$unexpected<-setdiff(all_files,expected)
  if("run_id" %in% names(plan)&&dir.exists(chunk_dir)) {
    receipts<-list.files(chunk_dir,pattern="\\.csv\\.sha256$",all.files=TRUE,ignore.case=TRUE)
    out$unexpected<-c(out$unexpected,setdiff(receipts,if(length(intersect(expected,all_files)))paste0(intersect(expected,all_files),".sha256") else character(0)))
  }
  out$inventory<-inventory
  out
}

# Verify the exact data inventory still matches the in-memory snapshot.
verify_chunk_inventory <- function(chunk_dir,inventory) {
  if(!dir.exists(chunk_dir)) return(length(inventory)==0L)
  files<-list.files(chunk_dir,pattern="\\.csv$",all.files=TRUE,ignore.case=TRUE)
  if(!setequal(files,names(inventory)))return(FALSE)
  receipts<-list.files(chunk_dir,pattern="\\.csv\\.sha256$",all.files=TRUE,ignore.case=TRUE)
  if(!setequal(receipts,if(length(files))paste0(files,".sha256") else character(0)))return(FALSE)
  isTRUE(tryCatch(all(vapply(files,function(fn){
    p<-file.path(chunk_dir,fn)
    identical(chunk_sha256(p),unname(inventory[fn]))&&identical(read_chunk_receipt(p),unname(inventory[fn]))
  },logical(1))),error=function(e)FALSE))
}
