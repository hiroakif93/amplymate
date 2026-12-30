# %% CONFIGS
dir.create(Sys.getenv("SAVE_DIR"), recursive = TRUE, showWarnings = FALSE)
setwd(Sys.getenv("SAVE_DIR"))

library(dada2)
library(stringr)

FILTER_OPTIONS <- jsonlite::fromJSON(Sys.getenv("FILTER_OPTIONS", "{}"))

INPUT <- Sys.getenv("TRIMMING")
OUTPUT <- Sys.getenv("QUALITY_CONTROL")
THREADS <- Sys.getenv("THREADS") |> as.integer()
EVAL_FILT <- Sys.getenv("EVAL_FILT")

dir.create(OUTPUT)
dir.create(EVAL_FILT)
## -- Set random seeds (for reproduction)
ran.seed <- 1234
set.seed(ran.seed)

## -- Filtering
patterns <- c("_fwd_TRIM_.*.fastq.gz", "_rev_TRIM_.*.fastq.gz")
file_names <- lapply(patterns, function(pattern) {
  sort(list.files(INPUT, pattern = pattern, full.names = TRUE))
})
sample_names <- basename(file_names[[1]]) |> str_remove("_(fwd|rev)_TRIM.*")

## -- Path to output directory
filtered_file <- lapply(file_names, \(x)str_replace_all(x, INPUT, OUTPUT) |> str_replace_all("_TRIM", "_FILT"))

## -- Filtering process
paired <- length(file_names[[2]]) > 0
file_options <- list(fwd = file_names[[1]], filt = filtered_file[[1]])
if (paired) {
  file_options$rev <- file_names[[2]]
  file_options$filt.rev <- filtered_file[[2]]
}
fixed_options <- list(
  maxN = 0, rm.lowcomplex = 10, matchIDs = TRUE,
  rm.phix = TRUE, compress = TRUE, multithread = TRUE
)
filter_options <- c(FILTER_OPTIONS, fixed_options)
out <- do.call(dada2::filterAndTrim, c(file_options, filter_options))

system2(
  "fastqc",
  args = c(paste0(OUTPUT, "/*FILT*gz"), "--quiet", "-t", THREADS)
)

system2(
  "multiqc",
  args = c(
    "--outdir", EVAL_FILT, "--clean-up",
    "--ignore-samples", "unmatch*", OUTPUT
  )
)

system2(
  "seqkit",
  args = c(
    "stats", paste0(OUTPUT, "/*FILT*gz"),
    "-T", "-o", paste0(EVAL_FILT, "/seqkit.tsv")
  )
)
