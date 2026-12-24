#!/bin/bash
set -e

cd "$(dirname "$0")"

MOUNT_PATH="$(cd .. && pwd)"
SCRIPT_PATH="$(pwd)/scripts"
COMPOSE_YAML="$(pwd)/amplymate_v1.0.yaml"
GENOME_DB="$DATABASE"

export MOUNT_PATH SCRIPT_PATH GENOME_DB

## -- save previous results
if [ -d "$MOUNT_PATH/ANALYSIS" ]; then
	timestamp=$(date +%Y%m%d-%H%M%S)
	tar -czf "$MOUNT_PATH/ANALYSIS_${timestamp}.tar.gz" -C "$MOUNT_PATH" ANALYSIS
fi

docker compose  -p amplymate -f $COMPOSE_YAML run --rm --user "$(id -u):$(id -g)" amplymate bash /_SCRIPTS/01_CUTADAPT.sh
docker compose -f $COMPOSE_YAML run --rm --user "$(id -u):$(id -g)" amplymate bash /_SCRIPTS/02_TRIMMING.sh
docker compose -f $COMPOSE_YAML run --rm --user "$(id -u):$(id -g)" amplymate Rscript /_SCRIPTS/03_FILTERING.R
docker compose -f $COMPOSE_YAML run --rm --user "$(id -u):$(id -g)" amplymate Rscript /_SCRIPTS/04_DENOISING.R
docker compose -f $COMPOSE_YAML run --rm --user "$(id -u):$(id -g)" amplymate Rscript /_SCRIPTS/05_ANNOTATION.R
docker compose -f $COMPOSE_YAML run --rm --user "$(id -u):$(id -g)" amplymate Rscript /_SCRIPTS/06_CLUSTERING_ASV.R

# Write out program/package versions
docker compose -f $COMPOSE_YAML run --rm --user "$(id -u):$(id -g)" amplymate bash -lc '
    set -e
    mkdir -p "${SAVE_DIR}/SUMMARY" "${SAVE_DIR}/LOGs"
    cp $CLUSTERING/seqtab_filt.rds $CLUSTERING/taxonomy_list* $CLUSTERING/nonchim_seq_w_size.fasta "${ANALYSIS}/SUMMARY"

    {
      printf "%s\n" "$(R --version | head -n 1)"
      printf "cutadapt\t%s\n" "$(cutadapt --version)"
      printf "multiqc\t%s\n" "$(multiqc --version)"
      printf "vsearch\t%s\n" "$(vsearch --version 2>&1 | head -n 1)"
      printf "seqkit\t%s\n" "$(seqkit version 2>&1 | head -n 1)"
      printf "fastqc\t%s\n" "$(fastqc --version 2>&1 | head -n 1)"

      Rscript -e '\''pkgs <- c("dada2","seqinr"); cat(paste(pkgs, sapply(pkgs, \(p) as.character(packageVersion(p))), sep="\t"), sep="\n")'\''
    } > "${SAVE_DIR}/LOGs/program_versions.tsv"
  '
