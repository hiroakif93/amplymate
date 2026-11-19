# %% Configs

REF_PATH <- "/db"
REFERENCE <- jsonlite::fromJSON(Sys.getenv("REF_DB"))[[Sys.getenv("PRIMER")]]
REFERENCE_ADD_SP <- Sys.getenv("REF_DB_SPECIES")
TAXALEVEL <- jsonlite::fromJSON(Sys.getenv("Taxalevel"))

# %% MAIN
library(dada2)
library(seqinr)
library(stringr)
library(dplyr)

INPUT <- Sys.getenv("DENOISING")
OUTPUT <- Sys.getenv("ANNOTATION")

dir.create(OUTPUT)

seqtab <- readRDS(sprintf("%s/seqtab_rmChimera.rds", INPUT))
cols <- colnames(seqtab)
seqfasta <- read.fasta(sprintf("%s/nonchim_seq.fasta", INPUT))

seqlist <- sapply(seqfasta, paste, collapse = "")
taxa <- do.call(rbind, lapply(seq(1, length(seqlist), by = 5000), function(i) {
  taxa <- assignTaxonomy(seqlist[i:min(i + 4999, length(seqlist))],
                         paste0(REF_PATH, "/", REFERENCE),
                         taxLevels = TAXALEVEL, multithread = TRUE)
  if (nzchar(REFERENCE_ADD_SP)) taxa <- addSpecies(taxa, paste0(REF_PATH, "/", REFERENCE_ADD_SP))
  taxa
}))
taxa <- gsub("^[a-z]__", "", taxa)

taxa.print <- cbind(ASV = names(seqlist), taxa) # Removing sequence rownames for display only

taxa.print[is.na(taxa.print)] <- "Unidentified"
taxa.print <- gsub("unidentified", "Unidentified", taxa.print)
taxa.print <- cbind(taxa.print, seq = rownames(taxa.print))
rownames(taxa.print) <- NULL

taxa_filterd <- taxa.print |>
  as.data.frame() |>
  filter(
    Phylum != "Unidentified",
    Order != "Chloroplast", Family != "Mitochondria"
  )

saveRDS(taxa.print, sprintf("%s/taxonomy_list.rds", OUTPUT))
write.csv(taxa.print, sprintf("%s/taxonomy_list.csv", OUTPUT), row.names = FALSE)
saveRDS(taxa_filterd, sprintf("%s/taxonomy_list_filt.rds", OUTPUT))

id <- pull(taxa_filterd, ASV)
write.fasta(as.list(taxa_filterd$seq), taxa_filterd$ASV, sprintf("%s/target_seq.fasta", OUTPUT))
