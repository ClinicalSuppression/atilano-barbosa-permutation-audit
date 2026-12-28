# Build a synthetic HCP-style FreeSurfer tree with known values, for testing
# prep-s5.R and parse-fs.R. Usage: Rscript make-synthetic-fs.R <root>
# Layout: <root>/<subj>/T1w/<subj>/stats/{aseg.stats, lh.aparc.stats, rh.aparc.stats}
# SUBJ1: complete, header-measure path. SUBJ2: no SubCortGrayVol header
# (row-sum fallback), no choroid row, lh aparc only. SUBJ3: no stats at all.
args <- commandArgs(trailingOnly = TRUE)
root <- args[1]

aseg_header <- function(etiv, subcort, wm) c(
  "# Title Segmentation Statistics",
  "# generating_program mri_segstats",
  sprintf("# Measure EstimatedTotalIntraCranialVol, eTIV, Estimated Total Intracranial Volume, %.6f, mm^3", etiv),
  sprintf("# Measure BrainSegVol, BrainSeg, Brain Segmentation Volume, %.6f, mm^3", etiv * 0.8),
  if (!is.na(subcort)) sprintf("# Measure SubCortGrayVol, SubCortGray, Subcortical Gray Matter Volume, %.6f, mm^3", subcort),
  if (!is.na(wm)) sprintf("# Measure CerebralWhiteMatterVol, WhiteMatter, Total cerebral white matter volume, %.6f, mm^3", wm),
  "# ColHeaders Index SegId NVoxels Volume_mm3 StructName normMean normStdDev normMin normMax normRange")

aseg_row <- function(idx, segid, vol, name)
  sprintf("%3d %3d %8d %9.1f %-24s 100.0000 30.0000 0.0000 255.0000 255.0000",
          idx, segid, as.integer(vol * 2), vol, name)

aparc_file <- function(thick, area) c(
  "# Title Desikan-Killiany Atlas Statistics",
  "# generating_program mris_anatomical_stats",
  sprintf("# Measure NumVert, Number of Vertices, %d, unitless", as.integer(area / 0.7)),
  sprintf("# Measure SurfArea, Surface Area, %.6f, mm^2", area),
  sprintf("# Measure GrayVol, Gray Matter Volume, %.6f, mm^3", area * thick),
  sprintf("# Measure ThickAvg, Average Thickness, %.6f, mm", thick),
  sprintf("# Measure ThickStd, Standard Deviation of Thickness, 0.600000, mm"),
  "# ColHeaders StructName NumVert SurfArea GrayVol ThickAvg ThickStd ThickMin ThickMax MeanCurv GausCurv FoldInd CurvInd",
  sprintf("bankssts %8d %8.1f %9.1f %6.3f 0.500 0.000 4.000 0.100 0.010 5 0.500",
          1000, area / 90, area * thick / 90, thick))

write_subj <- function(subj, files) {
  d <- file.path(root, subj, "T1w", subj, "stats")
  dir.create(d, recursive = TRUE, showWarnings = FALSE)
  for (nm in names(files)) writeLines(files[[nm]], file.path(d, nm))
}

## SUBJ1 — complete
rows1 <- list(
  aseg_row(1, 4, 5000, "Left-Lateral-Ventricle"),
  aseg_row(2, 10, 8000, "Left-Thalamus"),
  aseg_row(3, 11, 4000, "Left-Caudate"),
  aseg_row(4, 50, 4200, "Right-Caudate"),
  aseg_row(5, 31, 200, "Left-Choroid-Plexus"),
  aseg_row(6, 49, 8100, "Right-Thalamus"))
write_subj("SUBJ1", list(
  "aseg.stats" = c(aseg_header(1500000, 60000, 450000), unlist(rows1)),
  "lh.aparc.stats" = aparc_file(2.5, 90000),
  "rh.aparc.stats" = aparc_file(2.7, 95000)))

## SUBJ2 — fallback subcortical sum; no choroid; lh aparc only
structs <- list(
  c("Left-Thalamus", 7000), c("Right-Thalamus", 7100),
  c("Left-Caudate", 3800), c("Right-Caudate", 3900),
  c("Left-Putamen", 5000), c("Right-Putamen", 5100),
  c("Left-Pallidum", 1800), c("Right-Pallidum", 1750),
  c("Left-Hippocampus", 4100), c("Right-Hippocampus", 4200),
  c("Left-Amygdala", 1600), c("Right-Amygdala", 1650),
  c("Left-Accumbens-area", 600), c("Right-Accumbens-area", 620),
  c("Left-VentralDC", 3800), c("Right-VentralDC", 3900))
rows2 <- mapply(function(s, i) aseg_row(i, 10 + i, as.numeric(s[2]), s[1]),
                structs, seq_along(structs))
write_subj("SUBJ2", list(
  "aseg.stats" = c(aseg_header(1400000, NA, 430000), rows2),
  "lh.aparc.stats" = aparc_file(2.4, 88000)))

## SUBJ4 — fallback path (no SubCortGrayVol header) with an INCOMPLETE
## structure set (Right-VentralDC missing). Amendment A3: subcort_sum
## must return NA here, not a partial total. Both aparc files complete.
pairs4 <- list(c("Left-Thalamus", 7000), c("Right-Thalamus", 7100),
  c("Left-Caudate", 3800), c("Right-Caudate", 3900),
  c("Left-Putamen", 5000), c("Right-Putamen", 5100),
  c("Left-Pallidum", 1800), c("Right-Pallidum", 1750),
  c("Left-Hippocampus", 4100), c("Right-Hippocampus", 4200),
  c("Left-Amygdala", 1600), c("Right-Amygdala", 1650),
  c("Left-Accumbens-area", 600), c("Right-Accumbens-area", 620),
  c("Left-VentralDC", 3800))   # Right-VentralDC deliberately absent
rows4 <- mapply(function(s, i) aseg_row(i, 10 + i, as.numeric(s[2]), s[1]),
                pairs4, seq_along(pairs4))
write_subj("SUBJ4", list(
  "aseg.stats" = c(aseg_header(1400000, NA, 430000), rows4),
  "lh.aparc.stats" = aparc_file(2.4, 88000),
  "rh.aparc.stats" = aparc_file(2.6, 92000)))

## SUBJ3 — directory exists, no stats
dir.create(file.path(root, "SUBJ3", "T1w", "SUBJ3"), recursive = TRUE,
           showWarnings = FALSE)
cat("synthetic tree written under ", root, "\n", sep = "")
cat("SUBJ2 expected subcortical sum:", sum(vapply(structs, function(s) as.numeric(s[2]), numeric(1))), "\n")
