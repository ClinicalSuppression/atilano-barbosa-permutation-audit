# FreeSurfer .stats parsing for the S5 real-data arm.
# Written against the FreeSurfer 6/7 aseg.stats and aparc.stats formats:
#  - "# Measure <Token>, ..., <value>, <unit>" header lines (aseg has an
#    extra abbreviation field; in both formats the value is the field just
#    before the unit).
#  - aseg body rows: Index SegId NVoxels Volume_mm3 StructName norms...
#  - aparc body rows: StructName NumVert SurfArea GrayVol ThickAvg ...

# Parse the "# Measure" header lines of a stats file into a named numeric
# vector (token -> value). Returns empty named numeric if file unreadable.
fs_header_measures <- function(path) {
  lines <- readLines(path, warn = FALSE)
  out <- numeric(0)
  for (ln in lines) {
    if (!grepl("^# Measure ", ln)) next
    body <- sub("^# Measure ", "", ln)
    f <- trimws(strsplit(body, ",", fixed = TRUE)[[1]])
    if (length(f) < 3) next
    val <- suppressWarnings(as.numeric(f[length(f) - 1]))
    if (!is.finite(val)||val<0) next
    unit <- f[length(f)]
    expected <- if(f[1]=="ThickAvg") c("mm") else if(f[1]=="SurfArea") c("mm^2","mm2") else
      if(f[1] %in% c("EstimatedTotalIntraCranialVol","SubCortGrayVol","SubCortGray",
         "CerebralWhiteMatterVol","CorticalWhiteMatterVol","CorticalWhiteMatter",
         "lhCerebralWhiteMatterVol","rhCerebralWhiteMatterVol","lhCorticalWhiteMatterVol",
         "rhCorticalWhiteMatterVol","lhCorticalWhiteMatter","rhCorticalWhiteMatter")) c("mm^3","mm3") else NULL
    if (!is.null(expected)&&!unit %in% expected) stop("unexpected unit in registered measure ",f[1])
    if (f[1] %in% names(out)) out[f[1]] <- NA_real_ else out[f[1]] <- val
  }
  out
}

# Parse aseg body rows into data.frame(name, volume).
fs_aseg_rows <- function(path) {
  lines <- readLines(path, warn = FALSE)
  rows <- list()
  for (ln in lines) {
    if (grepl("^#", ln) || !nzchar(trimws(ln))) next
    f <- strsplit(trimws(ln), "\\s+")[[1]]
    if (length(f) < 5) next
    vol <- suppressWarnings(as.numeric(f[4]))
    if (!is.finite(vol) || vol < 0 || grepl("^[0-9.]+$", f[5])) next
    rows[[length(rows) + 1]] <- data.frame(name = f[5], volume = vol,
                                           stringsAsFactors = FALSE)
  }
  if (length(rows) == 0) return(data.frame(name = character(0),
                                           volume = numeric(0)))
  do.call(rbind, rows)
}

# Parse aparc body rows into data.frame(name, surf_area, thick_avg).
fs_aparc_rows <- function(path) {
  lines <- readLines(path, warn = FALSE)
  rows <- list()
  for (ln in lines) {
    if (grepl("^#", ln) || !nzchar(trimws(ln))) next
    f <- strsplit(trimws(ln), "\\s+")[[1]]
    if (length(f) < 5) next
    sa <- suppressWarnings(as.numeric(f[3]))
    ta <- suppressWarnings(as.numeric(f[5]))
    if (!is.finite(sa) || !is.finite(ta) || sa <= 0 || ta <= 0) next
    rows[[length(rows) + 1]] <- data.frame(name = f[1], surf_area = sa,
                                           thick_avg = ta,
                                           stringsAsFactors = FALSE)
  }
  if (length(rows) == 0) return(data.frame(name = character(0),
                                           surf_area = numeric(0),
                                           thick_avg = numeric(0)))
  do.call(rbind, rows)
}

pick_measure <- function(measures, candidates) {
  for (cand in candidates) if (cand %in% names(measures)) return(unname(measures[cand]))
  NA_real_
}

pick_struct <- function(rows, candidates) {
  i<-which(rows$name %in% candidates)
  if(length(i)!=1L)return(NA_real_)
  rows$volume[i]
}

# Case-insensitive variant: real HCP aseg.stats spells the choroid plexus
# row "Left-choroid-plexus" (lowercase c/p), not "Left-Choroid-Plexus".
pick_struct_ci <- function(rows, candidates) {
  lowered <- tolower(rows$name)
  i<-which(lowered %in% tolower(candidates))
  if(length(i)!=1L)return(NA_real_)
  rows$volume[i]
}

SUBCORT_STRUCTS <- c("Thalamus", "Caudate", "Putamen", "Pallidum",
                     "Hippocampus", "Amygdala", "Accumbens-area", "VentralDC")
# Amendment A3: the fallback row-sum is returned ONLY when the COMPLETE
# registered structure set (all 8 structures x 2 hemispheres, accepting
# the "-Proper" spellings) is present. The pre-A3 version returned a
# partial sum whenever at least one structure was found — a silently
# wrong "total" (prior regression finding §1/§2: one caudate row alone returned 4,000
# as the total subcortical volume). Any missing structure -> NA.
subcort_sum <- function(rows) {
  tot <- 0
  for (side in c("Left-", "Right-")) for (s in SUBCORT_STRUCTS) {
    v <- pick_struct(rows, c(paste0(side, s),
                             paste0(side, s, "-Proper")))
    if (is.na(v)) return(NA_real_)
    tot <- tot + v
  }
  tot
}

# Assemble the 8 registered S5 measures for one subject's stats directory.
# Returns a named numeric vector; NA for anything that cannot be assembled.
fs_subject_measures <- function(stats_dir) {
  res <- c(subcort_gm_icv = NA_real_, cort_wm_icv = NA_real_,
           thalamus_l_icv = NA_real_, caudate_l_icv = NA_real_,
           caudate_r_icv = NA_real_, choroid_l_icv = NA_real_,
           mean_thickness = NA_real_, total_area = NA_real_)
  aseg <- file.path(stats_dir, "aseg.stats")
  if (file.exists(aseg)) {
    hm <- fs_header_measures(aseg)
    rows <- fs_aseg_rows(aseg)
    icv <- pick_measure(hm, "EstimatedTotalIntraCranialVol")
    if (!is.na(icv) && icv > 0) {
      sg <- pick_measure(hm, c("SubCortGrayVol", "SubCortGray"))
      if (is.na(sg)) sg <- subcort_sum(rows)
      # Real HCP aseg.stats uses the CorticalWhiteMatter* spellings (the
      # header key is the first "# Measure" field: "CorticalWhiteMatter");
      # older/synthetic files use CerebralWhiteMatterVol. Accept all.
      wm <- pick_measure(hm, c("CerebralWhiteMatterVol", "CorticalWhiteMatterVol",
                               "CorticalWhiteMatter"))
      if (is.na(wm)) {
        l <- pick_measure(hm, c("lhCerebralWhiteMatterVol", "lhCorticalWhiteMatterVol",
                                "lhCorticalWhiteMatter"))
        r <- pick_measure(hm, c("rhCerebralWhiteMatterVol", "rhCorticalWhiteMatterVol",
                                "rhCorticalWhiteMatter"))
        if (!is.na(l) && !is.na(r)) wm <- l + r
      }
      res["subcort_gm_icv"] <- sg / icv
      res["cort_wm_icv"] <- wm / icv
      res["thalamus_l_icv"] <- pick_struct(rows, c("Left-Thalamus", "Left-Thalamus-Proper")) / icv
      res["caudate_l_icv"] <- pick_struct(rows, "Left-Caudate") / icv
      res["caudate_r_icv"] <- pick_struct(rows, "Right-Caudate") / icv
      res["choroid_l_icv"] <- pick_struct_ci(rows, "Left-Choroid-Plexus") / icv
    }
  }
  th <- numeric(0); ar <- numeric(0)
  for (hemi in c("lh", "rh")) {
    f <- file.path(stats_dir, sprintf("%s.aparc.stats", hemi))
    if (file.exists(f)) {
      hm <- fs_header_measures(f)
      ta <- pick_measure(hm, "ThickAvg")
      sa <- pick_measure(hm, "SurfArea")
      # Whole-hemisphere ThickAvg is a different estimand from an
      # area-weighted average of regional thicknesses; require the header.
      # A complete canonical Desikan-Killiany atlas can supply area only.
      if (is.na(sa)) {
        rows <- fs_aparc_rows(f)
        dk <- c("bankssts","caudalanteriorcingulate","caudalmiddlefrontal",
          "cuneus","entorhinal","fusiform","inferiorparietal","inferiortemporal",
          "isthmuscingulate","lateraloccipital","lateralorbitofrontal","lingual",
          "medialorbitofrontal","middletemporal","parahippocampal","paracentral",
          "parsopercularis","parsorbitalis","parstriangularis","pericalcarine",
          "postcentral","posteriorcingulate","precentral","precuneus",
          "rostralanteriorcingulate","rostralmiddlefrontal","superiorfrontal",
          "superiorparietal","superiortemporal","supramarginal","frontalpole",
          "temporalpole","transversetemporal","insula")
        if (length(rows$name)==length(dk) && !anyDuplicated(rows$name) &&
            setequal(rows$name,dk) && all(is.finite(rows$surf_area)&rows$surf_area>0))
          sa <- sum(rows$surf_area)
      }
      if (is.finite(ta)&&ta>0) th <- c(th, ta)
      if (is.finite(sa)&&sa>0) ar <- c(ar, sa)
    }
  }
  if (length(th) == 2) res["mean_thickness"] <- mean(th)
  if (length(ar) == 2) res["total_area"] <- sum(ar)
  res
}

# Locate a subject's stats directory under the HCP layout variants.
fs_find_stats_dir <- function(subject_dir, subject) {
  cands <- c(file.path(subject_dir, "T1w", subject, "stats"),
             file.path(subject_dir, "stats"),
             file.path(subject_dir, "T1w", "stats"),
             file.path(subject_dir, "T1w", subject))
  for (cd in cands) if (dir.exists(cd) && any(file.exists(file.path(cd,c("aseg.stats","lh.aparc.stats","rh.aparc.stats"))))) return(cd)
  NA_character_
}
