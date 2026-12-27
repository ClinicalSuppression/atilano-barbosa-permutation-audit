# S5 prep: assemble per-subject FreeSurfer measures from the HCP data path.
# Usage: Rscript prep-s5.R <hcp_path> <out_csv> <log_file>
# Writes out_csv with columns subject + the 8 registered measures (NA where a
# measure cannot be assembled for that subject) and logs what happened.
# Exit status: 0 = at least one subject parsed; 2 = nothing parsed (the suite
# then skips S5 and says why). Individual missing measures never fail prep.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 3) stop("usage: prep-s5.R <hcp_path> <out_csv> <log_file>")
hcp_path <- args[1]; out_csv <- args[2]; log_file <- args[3]

# Locate this script's own directory via the --file argument.
ca <- commandArgs(trailingOnly = FALSE)
file_arg <- sub("^--file=", "", ca[grepl("^--file=", ca)])
r_dir <- if (length(file_arg) > 0) dirname(normalizePath(file_arg)) else file.path(suite_root, "R")
source(file.path(r_dir, "parse-fs.R"))
source(file.path(r_dir, "common.R"))
source(file.path(r_dir, "chunk-lib.R"))   # for S5_MEASURES order

log_msg <- function(...) {
  line <- sprintf("[%s] prep-s5: %s", format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
                  paste0(...))
  cat(line, "\n"); cat(line, "\n", file = log_file, append = TRUE)
  flush.console()
}

if (!dir.exists(hcp_path)) {
  log_msg("HCP path does not exist: ", hcp_path)
  quit(status = 2)
}
subjects <- list.dirs(hcp_path, full.names = TRUE, recursive = FALSE)
subjects <- sort(subjects[basename(subjects) != ""],method="radix")
log_msg("scanning ", length(subjects), " subject directories under ", hcp_path)

rows <- list(); n_nostats <- 0L
for (sd in subjects) {
  subj <- basename(sd)
  stats_dir <- fs_find_stats_dir(sd, subj)
  if (is.na(stats_dir)) { n_nostats <- n_nostats + 1L; next }
  # Unexpected parse errors are corruption, not optional absence.
  m <- fs_subject_measures(stats_dir)
  rows[[length(rows) + 1]] <- data.frame(subject = subj, as.list(m),
                                         stringsAsFactors = FALSE,
                                         check.names = FALSE)
}
if (length(rows) == 0) {
  log_msg("no subject could be parsed (", n_nostats, " without usable stats)")
  stop("existing input directory has no usable subject stats")
}
df <- do.call(rbind, rows)
# Align measure columns to the registered names/order.
df <- df[, c("subject", S5_MEASURES)]
dir.create(dirname(out_csv), recursive = TRUE, showWarnings = FALSE)
# Fixture mode permits tiny synthetic parser tests only. Production requires
# at least one eligible pool and no existing destination.
fixture <- length(args)==4 && args[4]=="--synthetic-fixture"
df <- validate_measures(df,require_eligible=FALSE)
if (!fixture && !any(vapply(df[S5_MEASURES],function(v) sum(!is.na(v))>=N_TOT,logical(1)))) {
  log_msg("no registered measure has an eligible pool")
  stop("existing input directory contains no eligible measure")
}
if (file.exists(out_csv)) stop("refusing to overwrite existing S5 cache")
tmp <- tempfile(pattern=".measures.tmp.",tmpdir=dirname(out_csv))
write.csv(df,tmp,row.names=FALSE)
back<-read_measures(tmp,require_eligible=!fixture)
if(!identical(as.character(df$subject),back$subject)||!isTRUE(all.equal(df[S5_MEASURES],back[S5_MEASURES],tolerance=1e-14,check.attributes=FALSE))){
  unlink(tmp);stop("serialized cache differs from parsed rows")
}
if (!file.link(tmp,out_csv)) { unlink(tmp); stop("unable to publish S5 cache without replacement") }
unlink(tmp)
log_msg("parsed ", nrow(df), " subjects (", n_nostats, " skipped: no usable stats)")
for (mn in S5_MEASURES) {
  log_msg("measure ", mn, ": ", sum(!is.na(df[[mn]])), " subjects with complete data",
          if (sum(!is.na(df[[mn]])) < 391) "  <-- below 391, will be skipped in S5" else "")
}
