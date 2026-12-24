# Common code for the HCP secondary suite (PC edition).
# Design frozen in ../REGISTRATION.md. Single source of truth for the arm
# manifest; scenarios.json is generated from this table (see bottom).

N_TOT <- 391L; N_A <- 56L
GRP <- factor(c(rep("A", N_A), rep("B", N_TOT - N_A)), levels = c("A", "B"))
CUTS <- c(.05, .001, .05/51, .05/68)

# Arm manifest: id, suite, total replicates, chunk size, frozen seed0.
MANIFEST <- data.frame(
  id = c("s1a","s1b","s1c","s1d",
         "s2_x1","s2_x001","s2_x0001","s2_x1000",
         "s3_d03","s3_d05","s3_d08",
         "s4_f51_null","s4_f51_sparse","s4_f68a_null","s4_f68a_sparse",
         "s4_f68b_null","s4_f68b_sparse","s5_real"),
  suite = c(rep("S1",4), rep("S2",4), rep("S3",3), rep("S4",6), "S5"),
  total_reps = c(rep(100000L,4), rep(100000L,4), rep(100000L,3),
                 rep(10000L,6), 1000000L),
  chunk_reps = c(rep(10000L,11), rep(250L,6), 10000L),
  seed0 = c(731000001,731100001,731200001,731300001,
            732000001,732100001,732200001,732300001,
            733000001,733100001,733200001,
            734000001,734100001,734200001,734300001,734400001,734500001,
            735000001),
  stringsAsFactors = FALSE)

arm_row <- function(id) {
  r <- MANIFEST[MANIFEST$id == id, ]
  if (nrow(r) != 1) stop("unknown arm: ", id)
  r
}

# Tally a p-value into the 5 primary counts: <.05, <.001, <.05/51, <.05/68, ==0.
tally5 <- function(p, acc) {
  for (j in seq_along(CUTS)) if (p < CUTS[j]) acc[j] <- acc[j] + 1L
  if (p == 0) acc[5] <- acc[5] + 1L
  acc
}

# Group-term permutation p from an aovp fit. Row 1 of fit$perm$P is the
# intercept; the group term is the first term in every formula in this suite,
# so its p is row 2 (verified by probe, REGISTRATION.md).
perm_p_group <- function(fit) fit$perm$P[2, 1]

run_aovp <- function(formula, data, ca) {
  invisible(capture.output(
    fit <- aovp(formula, data = data, perm = "Prob",
                maxIter = 5000, Ca = ca, nCycle = 1000)))
  perm_p_group(fit)
}

# Wilson 95% interval for x successes in n trials. Returns c(lo, hi).
wilson <- function(x, n, z = 1.959964) {
  if (n == 0) return(c(NA_real_, NA_real_))
  p <- x / n; den <- 1 + z^2 / n
  cen <- (p + z^2 / (2 * n)) / den
  half <- (z / den) * sqrt(p * (1 - p) / n + z^2 / (4 * n^2))
  c(max(0, cen - half), min(1, cen + half))
}

fmt_pct <- function(x, digits = 4) {
  if (is.na(x)) return("NA")
  sprintf(paste0("%.", digits, "f%%"), 100 * x)
}

# Atomic CSV write: write to temp file in the same directory, then rename.
write_csv_atomic <- function(df, path) {
  tmp <- paste0(path, ".tmp")
  write.csv(df, tmp, row.names = FALSE)
  if (!file.rename(tmp, path)) stop("could not rename ", tmp, " to ", path)
  invisible(path)
}

# Generate scenarios.json (consumed by the PowerShell progress tooling) from
# MANIFEST. Run once at build time; a build test asserts the two agree.
write_scenarios_json <- function(path) {
  rows <- sprintf('    {"id": "%s", "suite": "%s", "totalReps": %d, "chunkReps": %d}',
                  MANIFEST$id, MANIFEST$suite, MANIFEST$total_reps,
                  MANIFEST$chunk_reps)
  txt <- paste0("[\n", paste(rows, collapse = ",\n"), "\n]\n")
  cat(txt, file = path)
  invisible(path)
}
