source(file.path(Sys.getenv("SCRIPT_PATH"), "progress.R"))
script_started <- progress_start("06_CLUSTERING_ASV")
MIN_th <- 0.96
MAX_th <- 1.00
BY <- 0.02
CLUSTER_TYPE <- "--cluster_size"
target_taxa <- jsonlite::fromJSON(Sys.getenv("TARGET_TAXA"))[[1]]
TAXALEVEL <- jsonlite::fromJSON(Sys.getenv("Taxalevel"))

library(seqinr)
library(purrr)
library(dplyr)

DENOIZING <- Sys.getenv("DENOISING")
ANNOTATION <- Sys.getenv("ANNOTATION")
OUTPUT <- Sys.getenv("CLUSTERING") # "$CLUSTERING"

seqtab <- readRDS(sprintf("%s/seqtab_rmChimera.rds", DENOIZING))
taxa_table <- readRDS(sprintf("%s/taxonomy_list.rds", ANNOTATION))
fasta <- read.fasta(sprintf("%s/nonchim_seq.fasta", DENOIZING))

# %% sMAIN
dir.create(OUTPUT)

## VSEARCH

### Add abundance info to all fasta
total_read_in_asv <- colSums(seqtab)
if (all(names(total_read_in_asv) == names(fasta))) names(fasta) <- sprintf("%s;size=%s", names(fasta), total_read_in_asv)
write.fasta(fasta, names(fasta), sprintf("%s/nonchim_seq_w_size.fasta", OUTPUT))

for (id in seq(MIN_th, MAX_th, BY)) {
  step_started <- Sys.time()
  status <- progress_command(
    "vsearch",
    args = c(
      CLUSTER_TYPE, sprintf("%s/nonchim_seq_w_size.fasta", OUTPUT),
      "--id", id, "--uc", sprintf("%s/ASV_OTU_%s.uc", OUTPUT, id),
      "--centroids", sprintf("%s/OTUseq_%s.fasta", OUTPUT, id),
      "--msaout", sprintf("%s/seqAlign_%s.fasta", OUTPUT, id)
    )
  )
  if (status != 0L) stop("vsearch exited with status ", status)
  progress_done(paste0("cluster | identity=", id), step_started)
}

## MERGING
merge_list <- list()
for (id in seq(MIN_th, MAX_th, BY)) {
  step_started <- Sys.time()
  uc <- read.delim(sprintf("%s/ASV_OTU_%s.uc", OUTPUT, id),
                   header = FALSE, quote = "", comment.char = "",
                   stringsAsFactors = FALSE)
  uc <- uc[uc$V1 %in% c("S", "H"), ]
  asv_col <- sub(";size=.*$", "", uc$V9)
  otu_col <- ifelse(uc$V1 == "S", asv_col, sub(";size=.*$", "", uc$V10))

  id_label <- gsub("\\.", "", as.character(id))
  tmp <- tibble(ASV = asv_col, !!paste0("OTU_", id_label) := otu_col)

  merge_list[[as.character(id)]] <- tmp
  progress_done(paste0("ASV_to_OTU | identity=", id), step_started)
}

merged_table <- reduce(merge_list, full_join, by = "ASV") |>
  arrange(ASV)

taxa_table <- merged_table |>
  left_join(taxa_table |> as.data.frame(), by = "ASV")

taxa_table_filt <- taxa_table |>
  filter(
    .data[[TAXALEVEL[1]]] %in% target_taxa,
    Phylum != "Unidentified",
    Order != "Chloroplast", Family != "Mitochondria"
  )
step_started <- Sys.time()
saveRDS(taxa_table, sprintf("%s/taxonomy_list.rds", OUTPUT))
write.csv(taxa_table, sprintf("%s/taxonomy_list.csv", OUTPUT), row.names = FALSE)
saveRDS(taxa_table_filt, sprintf("%s/taxonomy_list_filt.rds", OUTPUT))

id <- as.character(taxa_table_filt$ASV)
saveRDS(seqtab[, id], sprintf("%s/seqtab_filt.rds", OUTPUT))
progress_done("save_results", step_started)
progress_done("06_CLUSTERING_ASV", script_started, indent = "")
