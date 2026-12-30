# %% CONFIGS
dir.create(Sys.getenv("SAVE_DIR"), recursive = TRUE, showWarnings = FALSE)
setwd(Sys.getenv("SAVE_DIR"))

library(dada2)
library(seqinr)
library(purrr)
library(stringr)

ERROR_MODEL <- jsonlite::fromJSON(Sys.getenv("ERROR_MODEL"))
source(file.path(Sys.getenv("SCRIPT_PATH"), "error_models.R"))

MERGE_OPTIONS <- jsonlite::fromJSON(Sys.getenv("MERGE_OPTIONS"))

INPUT <- Sys.getenv("QUALITY_CONTROL")
OUTPUT <- Sys.getenv("DENOISING")
EVAL <- Sys.getenv("EVAL_SUMMARY")

# %% FUNCTION
library(Rcpp)
Sys.setenv("PKG_LIBS" = "-lz")

Rcpp::sourceCpp(code = '
#include <Rcpp.h>
#include <zlib.h>
#include <cstring>
using namespace Rcpp;

// [[Rcpp::export]]
CharacterVector uniq_qual_chars(CharacterVector files) {
  bool seen[256] = {};
  char buf[1048576];

  for (String f : files) {
    gzFile fp = gzopen(std::string(f).c_str(), "rb");

    long long n = 0;
    while (gzgets(fp, buf, sizeof(buf))) {
      n++;
      if (n % 4 == 0) {
        size_t len = strlen(buf);
        while (len && (buf[len-1] == \'\\n\' || buf[len-1] == \'\\r\')) len--;
        for (size_t i = 0; i < len; i++)
          seen[(unsigned char)buf[i]] = true;
      }
    }
    gzclose(fp);
  }

  CharacterVector out;
  for (int i = 0; i < 256; i++)
    if (seen[i]) out.push_back(std::string(1, (char)i));
  return out;
}
')

# %% MAIN
dir.create(OUTPUT)

patterns <- c("_fwd_FILT_.*.fastq.gz", "_rev_FILT_.*.fastq.gz")
file_names <- map(patterns, ~ sort(list.files(INPUT, pattern = .x, full.names = TRUE)))
file_names <- map(file_names, ~ .x[!str_detect(.x, "Undetermined")])
qscores <- lapply(file_names, function(fs) {
  if (length(fs) > 0) {
    qchar <- uniq_qual_chars(fs)
    return(sort(utf8ToInt(paste0(qchar, collapse = "")) - 33))
  }
})

errFun <- lapply(1:2, function(i) {
  if (length(qscores[[i]]) > 0) {
    model <- ERROR_MODEL[[paste0("R", i)]]
    fun <- eval(str2lang(model))
    if (model == "dada2::makeBinnedQualErrfun") fun(qscores[[i]]) else fun
  }
})
errFR <- lapply(1:2, function(i) {
  if (length(file_names[[i]]) > 0) {
    learned <- dada2::learnErrors(file_names[[i]],
      errorEstimationFunction = errFun[[i]],
      multithread = TRUE, nbases = 1e+08
    )
    learned
  }
})
# Keep the complete learning objects for later comparison on shared counts.
saveRDS(list(
  errors = setNames(errFR, c("R1", "R2")),
  model = ERROR_MODEL,
  qscores = setNames(qscores, c("R1", "R2")),
  input_files = file_names,
  input_info = lapply(file_names, function(x) file.info(x)[, c("size", "mtime")]),
  nbases = 1e8,
  filter_parameters = Sys.getenv("FILTER_AND_TRIM"),
  model_functions = lapply(errFun, function(x) if (!is.null(x)) deparse(x)),
  model_source = readLines(file.path(Sys.getenv("SCRIPT_PATH"), "error_models.R")),
  dada_options = dada2::getDadaOpt(),
  session = sessionInfo()
), file.path(OUTPUT, "error_model_learning.rds"))

pdf(paste0(EVAL, "/learnErros_w_binning.pdf"))
plotErrors(errFR[[1]], nominalQ = TRUE)
if (!is.null(errFR[[2]])) plotErrors(errFR[[2]], nominalQ = TRUE)
dev.off()

# %% dada
derepFR <- lapply(file_names, \(x){
  if (length(x) > 0) dada2::derepFastq(x)
})

dadaFRs <- lapply(1:2, \(x){
  if (!is.null(derepFR[[x]])) {
    result <- dada(derepFR[[x]], err = errFR[[x]], multithread = TRUE)
    result
  }
})

# Sequence abundances retain sample-level denoising results without derep objects.
saveRDS(setNames(lapply(dadaFRs, function(x) {
  if (!is.null(x)) lapply(x, dada2::getUniques)
}), c("R1", "R2")), file.path(OUTPUT, "denoised_abundances.rds"))

if (any(sapply(dadaFRs, is.null))) {
  st.all <- makeSequenceTable(dadaFRs[[1]])
} else {
  mergers <- do.call(dada2::mergePairs, c(
    list(dadaF = dadaFRs[[1]], derepF = file_names[[1]],
         dadaR = dadaFRs[[2]], derepR = file_names[[2]], verbose = TRUE),
    MERGE_OPTIONS
  ))
  st.all <- makeSequenceTable(mergers)
}

seqtab.nochim <- removeBimeraDenovo(st.all, method = "consensus", multithread = TRUE, verbose = TRUE)
rownames(seqtab.nochim) <- rownames(seqtab.nochim)|>str_remove("_(fwd|rev)_.*")

asv_id <- paste0("X_", formatC(1:ncol(seqtab.nochim), width = nchar(ncol(seqtab.nochim)), flag = "0"))
seq.mat <- cbind(colnames(seqtab.nochim), asv_id)
colnames(seqtab.nochim) <- asv_id

saveRDS(st.all, sprintf("%s/stall_no_rmchimera.rds", OUTPUT))
saveRDS(seqtab.nochim, sprintf("%s/seqtab_rmChimera.rds", OUTPUT))
write.fasta(as.list(seq.mat[, 1]), seq.mat[, 2], sprintf("%s/nonchim_seq.fasta", OUTPUT))
