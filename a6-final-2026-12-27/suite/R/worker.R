# Worker: runs an assigned list of chunks for the HCP secondary suite.
# Usage: Rscript worker.R <suite_root> <worker_id> <jobs_csv>
# jobs_csv columns: scenario, chunk, reps
# Each finished chunk is written to <suite_root>/work/chunks/<scenario>__c%04d.csv
#
# Amendment A3 (chunk integrity contract, R/validate.R):
#  - A chunk whose CSV already exists is skipped ONLY if it passes the
#    strict validator. An existing but INVALID file is a named failure
#    (counted, logged, exit status 1): it is never silently skipped and
#    never overwritten — it is preserved for investigation and the run
#    reports it until a human removes it deliberately.
#  - A finished chunk is published via publish_chunk_csv(): the data is
#    validated, written to a unique temp file, re-read and re-validated
#    from disk, then renamed into place. Publishing refuses to overwrite.
# Progress and errors go to <suite_root>/work/logs/worker-<id>.log
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 4) stop("usage: worker.R <suite_root> <worker_id> <jobs_csv> <active-lease>")
suite_root <- args[1]; worker_id <- args[2]; jobs_csv <- args[3]; lease <- args[4]
if(!grepl("^[0-9]+$",worker_id)) stop("invalid worker identity")

r_dir <- file.path(suite_root, "R")
source(file.path(r_dir, "common.R"))
source(file.path(r_dir, "chunk-lib.R"))
source(file.path(r_dir, "validate.R"))
source(file.path(r_dir, "provenance.R"))
assert_live_worker(suite_root,lease,worker_id,jobs_csv)
run_id <- verify_production_run(suite_root)
plan <- canonical_plan(suite_root,run_id)
jobs <- read.csv(jobs_csv,stringsAsFactors=FALSE,check.names=FALSE)
validate_jobs(jobs,plan)
rlib <- Sys.getenv("A4_RLIB")
if (!nzchar(rlib)) stop("missing launcher-pinned library")
.libPaths(c(rlib,.Library))
library(lmPerm)
if (as.character(getRversion())!="3.6.3" || as.character(packageVersion("lmPerm"))!="2.1.0" ||
    normalizePath(find.package("lmPerm")) != normalizePath(file.path(rlib,"lmPerm")) ||
    !identical(RNGkind(),c("Mersenne-Twister","Inversion","Rejection"))) stop("worker runtime does not match registered environment")
if(verify_runtime(suite_root)!=run_id)stop("runtime run identity mismatch")

work_dir <- file.path(suite_root, "work")
chunk_dir <- file.path(work_dir, "chunks")
log_dir <- file.path(work_dir, "logs")
dir.create(chunk_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(log_dir, recursive = TRUE, showWarnings = FALSE)
log_file <- file.path(log_dir, sprintf("worker-%s.log", worker_id))
log_msg <- function(...) {
  line <- sprintf("[%s] worker %s: %s", format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
                  worker_id, paste0(...))
  cat(line, "\n"); cat(line, "\n", file = log_file, append = TRUE)
  flush.console()
}

measures <- NULL
if (any(jobs$scenario == "s5_real")) {
  mfile <- file.path(work_dir, "measures.csv")
  if (!file.exists(mfile)) stop("s5 job assigned but work/measures.csv is missing")
  measures <- read_measures(mfile)
}

log_msg("START jobs=", nrow(jobs))
done <- 0L; skipped <- 0L; failed <- 0L
for (i in seq_len(nrow(jobs))) {
  assert_live_worker(suite_root,lease,worker_id,jobs_csv)
  sc <- jobs$scenario[i]; ch <- jobs$chunk[i]; reps <- jobs$reps[i]
  out <- file.path(chunk_dir, chunk_filename(sc, ch))
  if (file.exists(out)) {
    v <- validate_chunk_file(out, sc, ch, plan)
    if (v$ok) {
      skipped <- skipped + 1L
      log_msg("SKIP ", sc, " chunk ", ch, " (already present and valid)")
    } else {
      failed <- failed + 1L
      log_msg("ERROR ", sc, " chunk ", ch,
              ": existing file is INVALID and will not be overwritten or skipped: ",
              paste(v$errors, collapse = "; "),
              " — remove the file deliberately to re-run this chunk")
    }
    next
  }
  ok <- tryCatch({
    df <- run_chunk(sc, ch, reps, measures)
    assert_live_worker(suite_root,lease,worker_id,jobs_csv)
    # Revalidate immutable identity before every publication; this also
    # catches changes to the private cache after this worker read it.
    if (verify_production_run(suite_root)!=run_id) stop("run identity changed")
    df$run_id <- run_id
    publish_chunk_csv(df, out, sc, ch, plan, before_publish=function()assert_live_worker(suite_root,lease,worker_id,jobs_csv))
    TRUE
  }, error = function(e) {
    log_msg("ERROR ", sc, " chunk ", ch, ": ", conditionMessage(e))
    FALSE
  })
  if (ok) { done <- done + 1L; log_msg("DONE ", sc, " chunk ", ch) } else { failed <- failed + 1L }
}
log_msg("FINISH done=", done, " skipped=", skipped, " failed=", failed)
if (failed > 0) quit(status = 1)
