#!/bin/bash
set -e

cd "$(dirname "$0")"

MOUNT_PATH="$(cd .. && pwd)"
SCRIPT_PATH="$(pwd)/scripts"
COMPOSE_YAML="$(pwd)/amplymate_v1.0.yaml"
GENOME_DB="$DATABASE"

export MOUNT_PATH SCRIPT_PATH GENOME_DB

## -- Save previous results and create SAVE_DIR as the running user.
docker compose -f "$COMPOSE_YAML" run --rm --user "$(id -u):$(id -g)" amplymate bash -ec '
    save_dir="${SAVE_DIR%/}"
    if [ -d "$save_dir" ]; then
        timestamp=$(date +%Y%m%d-%H%M%S)
        tar -czf "${save_dir}_${timestamp}.tar.gz" -C "$(dirname "$save_dir")" "$(basename "$save_dir")"
    fi
    mkdir -p "$save_dir/LOGs"
  '

docker compose -f "$COMPOSE_YAML" run --rm -T --user "$(id -u):$(id -g)" amplymate bash -o pipefail -c \
    'bash /_SCRIPTS/00_PRIMER_DEMUX.sh 2>&1 | tee "$SAVE_DIR/LOGs/00_PRIMER_DEMUX.log"'
docker compose -f "$COMPOSE_YAML" run --rm -T --user "$(id -u):$(id -g)" amplymate bash -o pipefail -c \
    'bash /_SCRIPTS/01_TRIMMING.sh 2>&1 | tee "$SAVE_DIR/LOGs/01_TRIMMING.log"'
docker compose -f "$COMPOSE_YAML" run --rm -T --user "$(id -u):$(id -g)" amplymate bash -o pipefail -c \
    'Rscript /_SCRIPTS/02_FILTERING.R 2>&1 | tee "$SAVE_DIR/LOGs/02_FILTERING.log"'
docker compose -f "$COMPOSE_YAML" run --rm -T --user "$(id -u):$(id -g)" amplymate bash -o pipefail -c \
    'Rscript /_SCRIPTS/03_DENOISING.R 2>&1 | tee "$SAVE_DIR/LOGs/03_DENOISING.log"'
docker compose -f "$COMPOSE_YAML" run --rm -T --user "$(id -u):$(id -g)" amplymate bash -o pipefail -c \
    'Rscript /_SCRIPTS/04_ANNOTATION.R 2>&1 | tee "$SAVE_DIR/LOGs/04_ANNOTATION.log"'
docker compose -f "$COMPOSE_YAML" run --rm -T --user "$(id -u):$(id -g)" amplymate bash -o pipefail -c \
    'Rscript /_SCRIPTS/05_CLUSTERING_ASV.R 2>&1 | tee "$SAVE_DIR/LOGs/05_CLUSTERING_ASV.log"'

# Write out program/package versions
docker compose -f "$COMPOSE_YAML" run --rm --user "$(id -u):$(id -g)" amplymate bash -lc '
    set -e
    cd "$SAVE_DIR"
    mkdir -p "${SAVE_DIR}/SUMMARY" "${SAVE_DIR}/LOGs"
    cp $CLUSTERING/seqtab_filt.rds $CLUSTERING/taxonomy_list* $CLUSTERING/nonchim_seq_w_size.fasta "${SAVE_DIR}/SUMMARY"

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
