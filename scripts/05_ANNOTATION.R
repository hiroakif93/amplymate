# %% Configs
source(file.path(Sys.getenv("SCRIPT_PATH"), "progress.R"))
script_started <- progress_start("05_ANNOTATION")

REF_PATH <- "/db"
REFERENCE <- Sys.getenv("REF_DB")
REFERENCE_ADD_SP <- Sys.getenv("REF_DB_SPECIES")
TAXALEVEL <- jsonlite::fromJSON(Sys.getenv("Taxalevel"))
ANNOTATION_BATCH_SIZE <- suppressWarnings(as.numeric(Sys.getenv("ANNOTATION_BATCH_SIZE", "5000")))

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
batches <- lapply(seq(1, length(seqlist), by = ANNOTATION_BATCH_SIZE), function(i) {
  print(Sys.time())
  fit <- assignTaxonomy(seqlist[i:min(i + ANNOTATION_BATCH_SIZE - 1, length(seqlist))],
                         paste0(REF_PATH, "/", REFERENCE),
                         taxLevels = TAXALEVEL, multithread = TRUE,
                         minBoot = 0, outputBootstraps = TRUE)
  taxa <- fit$tax
  taxa[fit$boot < 50] <- NA_character_
  if (nzchar(REFERENCE_ADD_SP)) taxa <- addSpecies(taxa, paste0(REF_PATH, "/", REFERENCE_ADD_SP))

  cat(sprintf("Processing of %s-%s\n", i, i+ANNOTATION_BATCH_SIZE-1))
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

taxa_filterd <- taxa.print |>
  as.data.frame() |>
  filter(
    Domain != "Unidentified",
    Order != "Chloroplast", Family != "Mitochondria"
  )

step_started <- Sys.time()
bootstrap.print <- data.frame(ASV = names(seqlist), taxa.bootstrap, row.names = NULL)
minBoot0.print <- data.frame(ASV = names(seqlist),
                            gsub("^[a-z]__", "", taxa.minBoot0),
                            seq = unname(seqlist), row.names = NULL)
saveRDS(bootstrap.print, file.path(OUTPUT, "taxonomy_bootstrap.rds"))
write.csv(bootstrap.print, file.path(OUTPUT, "taxonomy_bootstrap.csv"), row.names = FALSE)
saveRDS(minBoot0.print, file.path(OUTPUT, "taxonomy_minBoot0.rds"))
write.csv(minBoot0.print, file.path(OUTPUT, "taxonomy_minBoot0.csv"), row.names = FALSE)
saveRDS(taxa.print, sprintf("%s/taxonomy_list.rds", OUTPUT))
write.csv(taxa.print, sprintf("%s/taxonomy_list.csv", OUTPUT), row.names = FALSE)
saveRDS(taxa_filterd, sprintf("%s/taxonomy_list_filt.rds", OUTPUT))

id <- pull(taxa_filterd, ASV)
write.fasta(as.list(taxa_filterd$seq), taxa_filterd$ASV, sprintf("%s/target_seq.fasta", OUTPUT))
progress_done("save_results", step_started)
progress_done("05_ANNOTATION", script_started, indent = "")
