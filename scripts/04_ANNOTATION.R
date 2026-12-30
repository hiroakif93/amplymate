# %% Configs
dir.create(Sys.getenv("SAVE_DIR"), recursive = TRUE, showWarnings = FALSE)
setwd(Sys.getenv("SAVE_DIR"))

REF_PATH <- "/db"
ANNOTATION_OPTIONS <- jsonlite::fromJSON(Sys.getenv("ANNOTATION_OPTIONS", "{}"))
if (!startsWith(ANNOTATION_OPTIONS$refFasta, "/")) {
  ANNOTATION_OPTIONS$refFasta <- file.path(REF_PATH, ANNOTATION_OPTIONS$refFasta)
}
REFERENCE_ADD_SP <- Sys.getenv("REF_DB_SPECIES")
BATCH_SIZE <- suppressWarnings(as.numeric(Sys.getenv("ANNOTATION_BATCH_SIZE", "5000")))

# %% MAIN
library(dada2)
library(seqinr)
library(stringr)
library(dplyr)

INPUT <- Sys.getenv("DENOISING")
OUTPUT <- Sys.getenv("ANNOTATION")

dir.create(OUTPUT, recursive = TRUE, showWarnings = FALSE)

seqtab <- readRDS(sprintf("%s/seqtab_rmChimera.rds", INPUT))
cols <- colnames(seqtab)
seqfasta <- read.fasta(sprintf("%s/nonchim_seq.fasta", INPUT))

seqlist <- sapply(seqfasta, paste, collapse = "")

fixed_options <- list(multithread = TRUE, minBoot = 0, outputBootstraps = TRUE)
annotation_options <- c(fixed_options, ANNOTATION_OPTIONS)

batches <- lapply(seq(1, length(seqlist), by = BATCH_SIZE), function(i) {

  .seqs <- seqlist[i:min(i + BATCH_SIZE - 1, length(seqlist))]
  fit <- do.call(dada2::assignTaxonomy, c(list(seqs = .seqs), annotation_options))
  taxa <- fit$tax
  taxa[fit$boot < 50] <- NA_character_
  if (nzchar(REFERENCE_ADD_SP)) taxa <- addSpecies(taxa, paste0(REF_PATH, "/", REFERENCE_ADD_SP))

  cat(sprintf("Processing of %s-%s\n", i, min(i+BATCH_SIZE-1, length(seqlist))))
  list(tax = taxa, minBoot0 = fit$tax, boot = fit$boot)
})

taxa <- do.call(rbind, lapply(batches, `[[`, "tax"))
taxa.minBoot0 <- do.call(rbind, lapply(batches, `[[`, "minBoot0"))
taxa.bootstrap <- do.call(rbind, lapply(batches, `[[`, "boot"))
rm(batches)
taxa <- gsub("^[a-z]__", "", taxa)

taxa.print <- cbind(ASV = names(seqlist), taxa) # Removing sequence rownames for display only

taxa.print[is.na(taxa.print)] <- "Unidentified"
taxa.print <- gsub("unidentified", "Unidentified", taxa.print)
taxa.print <- cbind(taxa.print, seq = rownames(taxa.print))
rownames(taxa.print) <- NULL
taxa.print <- as.data.frame(taxa.print, stringsAsFactors = FALSE)


bootstrap.print <- data.frame(ASV = names(seqlist), taxa.bootstrap, row.names = NULL)
minBoot0.print <- data.frame(ASV = names(seqlist),
                            gsub("^[a-z]__", "", taxa.minBoot0),
                            seq = unname(seqlist), row.names = NULL)
saveRDS(bootstrap.print, file.path(OUTPUT, "_bootstrap.rds"))
saveRDS(minBoot0.print, file.path(OUTPUT, "taxonomy_minBoot0.rds"))
write.csv(minBoot0.print, file.path(OUTPUT, "taxonomy_minBoot0.csv"), row.names = FALSE)
saveRDS(taxa.print, sprintf("%s/taxonomy_list.rds", OUTPUT))
write.csv(taxa.print, sprintf("%s/taxonomy_list.csv", OUTPUT), row.names = FALSE)

id <- pull(taxa.print, ASV)
write.fasta(as.list(taxa.print$seq), taxa.print$ASV, sprintf("%s/seq.fasta", OUTPUT))
