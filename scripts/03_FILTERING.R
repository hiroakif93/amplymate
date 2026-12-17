# %% CONFIGS
source(file.path(Sys.getenv("SCRIPT_PATH"), "progress.R"))
script_started <- progress_start("03_FILTERING")
FILTER_AND_TRIM <- jsonlite::fromJSON(Sys.getenv("FILTER_AND_TRIM"))

library(dada2)
library(stringr)

INPUT <- Sys.getenv("TRIMMING")
OUTPUT <- Sys.getenv("QUALITY_CONTROL")
THREADS <- Sys.getenv("THREADS") |> as.integer()
EVAL_FILT <- Sys.getenv("EVAL_FILT")

reset_dir <- function(path) {
  if (dir.exists(path)) unlink(path, recursive = TRUE, force = TRUE)
  dir.create(path, recursive = TRUE, showWarnings = FALSE)
}

reset_dir(OUTPUT)
reset_dir(EVAL_FILT)
## -- Set random seeds (for reproduction)
ran.seed <- 1234
set.seed(ran.seed)

## -- Filtering
patterns <- c("_fwd_TRIM_.*.fastq.gz", "_rev_TRIM_.*.fastq.gz")
file_names <- lapply(patterns, function(pattern) {
  sort(list.files(INPUT, pattern = pattern, full.names = TRUE))
})

## -- Path to output directory
filtered_file <- lapply(file_names, \(x)str_replace_all(x, INPUT, OUTPUT) |> str_replace_all("_TRIM", "_FILT"))

## -- Filtering process
file_args <- list(fwd = file_names[[1]], filt = filtered_file[[1]])
if (length(file_names[[2]]) > 0) {
  file_args$rev <- file_names[[2]]
  file_args$filt.rev <- filtered_file[[2]]
}
step_started <- Sys.time()
out <- do.call(filterAndTrim, c(file_args, FILTER_AND_TRIM))
progress_done("filterAndTrim", step_started)

progress_system2(
  "fastqc",
  args = c(paste0(OUTPUT, "/*FILT*gz"), "--quiet", "-t", THREADS)
)

step_started <- Sys.time()
source(file.path(Sys.getenv("SCRIPT_PATH"), "length_distribution.R"))
progress_done("length_distribution", step_started)

progress_system2(
  "multiqc",
  args = c(
    "--outdir", EVAL_FILT, "--clean-up",
    "--ignore-samples", "unmatch*", OUTPUT
  )
)

progress_system2(
  "seqkit",
  args = c(
    "stats", paste0(OUTPUT, "/*FILT*gz"),
    "-T", "-o", paste0(EVAL_FILT, "/seqkit.tsv")
  )
)
progress_done("03_FILTERING", script_started, indent = "")
