# FastQC length bins before (02) and after (03) filtering.
read_lengths <- function(directory, stage) {
  files <- list.files(directory, pattern = "_fastqc.zip$", full.names = TRUE)
  do.call(rbind, lapply(files, function(path) {
    member <- unzip(path, list = TRUE)$Name
    member <- member[grepl("/fastqc_data.txt$", member)]
    con <- unz(path, member)
    lines <- readLines(con, warn = FALSE)
    close(con)
    start <- grep("^>>Sequence Length Distribution", lines)
    end <- which(seq_along(lines) > start & lines == ">>END_MODULE")[1]
    if (end == start + 2) return(NULL) # Empty FASTQ has no length bins.
    values <- read.table(text = lines[(start + 2):(end - 1)], sep = "\t",
                         col.names = c("length_bin", "reads"))
    bounds <- strsplit(as.character(values$length_bin), "-", fixed = TRUE)
    values$length_bp <- vapply(bounds, function(x) mean(as.numeric(x)), numeric(1))
    name <- basename(path)
    values$sample <- sub("_(fwd|rev)_.*", "", name)
    values$direction <- if (grepl("_fwd_", name)) "R1" else "R2"
    values$stage <- stage
    values$percent <- 100 * values$reads / sum(values$reads)
    values
  }))
}
lengths <- rbind(read_lengths(INPUT, "02"), read_lengths(OUTPUT, "03"))
write.csv(lengths, file.path(EVAL_FILT, "length_distribution.csv"), row.names = FALSE)
for (direction in unique(lengths$direction)) {
  samples <- unique(lengths$sample[lengths$direction == direction])
  png(file.path(EVAL_FILT, paste0("length_distribution_", direction, ".png")),
      width = 1800, height = 350 * ceiling(length(samples) / 4), res = 120)
  par(mfrow = c(ceiling(length(samples) / 4), 4), mar = c(4, 4, 3, 1))
  for (sample in samples) {
    x <- lengths[lengths$sample == sample & lengths$direction == direction, ]
    plot(NA, xlim = range(x$length_bp), ylim = c(0, 100),
         xlab = "Length (bp; FastQC bin midpoint)", ylab = "Reads (%)",
         main = sub("^515F[^_]*_[^_]*_", "", sample))
    for (stage in c("02", "03")) {
      z <- x[x$stage == stage, ]
      lines(z$length_bp, z$percent, type = "h",
            col = if (stage == "02") "#2563EB" else "#E85D04", lwd = 2)
    }
    legend("topleft", c("02 trimming", "03 filtering"),
           col = c("#2563EB", "#E85D04"), lty = 1, bty = "n", cex = 0.8)
  }
  dev.off()
}
