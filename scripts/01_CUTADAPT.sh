#!/bin/bash
source "${SCRIPT_PATH}/progress.sh"
script_started=$SECONDS
AMPLYMATE_SCRIPT_ARGS=("$@")
progress_start "01_CUTADAPT"

# %% CONFIG
FWD_P=${FWD_P}
REV_P=${REV_P}
PRIMER_MISMATCH=${PRIMER_MISMATCH}

RAW_FASTQ="${RAW_FASTQ}"
CUSTOM="${CUSTOM^^}"
EVAL_SUMMARY=${EVAL_SUMMARY}
DEMUX_BY_PRIMER="${DEMUX_BY_PRIMER}"
EVAL_DEMUX=${EVAL_DEMUX}
WORKDIR=${BASE_PATH}/_tmp
JOBS=$THREADS

# In custom mode, the FASTQs are already demultiplexed. Only create the raw
# read-count evaluation used by the dashboard, then leave trimming as the next
# pipeline step.

if [[ "$CUSTOM" == "ON" ]]; then
    mkdir -p "${EVAL_SUMMARY}/RAW_FASTA"
    mapfile -d '' RAW_FILES < <(find "$RAW_FASTQ" -maxdepth 1 -type f -name '*.fastq.gz' -print0)

    progress_run seqkit stats -T "${RAW_FILES[@]}" -o "${EVAL_SUMMARY}/RAW_FASTA/seqkit.tsv"
    progress_done "01_CUTADAPT" "$script_started" ""
    exit 0
fi

# %% MAIN
for DIR in ${DEMUX_BY_PRIMER} ${EVAL_SUMMARY} ${EVAL_DEMUX} ${WORKDIR}
do
	if [ -d ${DIR} ]; then
		rm -r ${DIR}
	fi
done

mkdir -p ${DEMUX_BY_PRIMER} ${EVAL_SUMMARY} ${EVAL_DEMUX} ${EVAL_SUMMARY}/RAW_FASTA ${WORKDIR}
SUFFIX_fwd="_fwd_DEMUX_{name}.fastq.gz"
SUFFIX_rev="_rev_DEMUX_{name}.fastq.gz"

# DEMULTIPLEX by primer
## Function
demux_by_primer() {
    local started=$SECONDS status
    r1="$1"
    r2="${r1/_R1_/_R2_}"

    base=$(basename "$r1")
    base=${base%%_S*}

    log="${WORKDIR}/${base}.log"

    if [ -f "$r2" ]; then
        cutadapt \
          --nextseq-trim 0 -j "$THREAD" \
          -e $PRIMER_MISMATCH -n 3 --max-n 0 \
          -g file:${FWD_P} \
          -G file:${REV_P} \
          -o "${DEMUX_BY_PRIMER}/${base}${SUFFIX_fwd}" \
          -p "${DEMUX_BY_PRIMER}/${base}${SUFFIX_rev}" \
          --untrimmed-output "${DEMUX_BY_PRIMER}/unmatched_${base}_FWD.fastq.gz" \
          --untrimmed-paired-output "${DEMUX_BY_PRIMER}/unmatched_${base}_REV.fastq.gz" \
          "$r1" "$r2" \
          > "$log" 2>&1
    else
        cutadapt \
          --nextseq-trim 0 -j 1 \
          -e $PRIMER_MISMATCH -n 2 --max-n 0 --report minimal --revcomp \
          -g file:${FWD_P} \
          -o "${DEMUX_BY_PRIMER}/${base}${SUFFIX_fwd}" \
          --untrimmed-output "${DEMUX_BY_PRIMER}/unmatched_${base}.fastq.gz" \
          "$r1" \
          > "$log" 2>&1
    fi
    status=$?
    cat "$log"
    if (( status != 0 )); then return "$status"; fi
    progress_done "cutadapt | sample=$base" "$started"
}

## Pass to demux_by_primer
export -f demux_by_primer
export DEMUX_BY_PRIMER EVAL_DEMUX WORKDIR
export FWD_P REV_P
export SUFFIX_fwd SUFFIX_rev

find "$RAW_FASTQ" -maxdepth 1 -name '*_R1_*.fastq.gz' -print0 | parallel -0 -j $JOBS demux_by_primer {} || exit $?

# Evaluate result
progress_run fastqc ${DEMUX_BY_PRIMER}/*.fastq.gz --quiet -t $JOBS
progress_run multiqc --outdir ${EVAL_DEMUX} --ignore-samples unmatch* ${DEMUX_BY_PRIMER}
progress_run multiqc --outdir ${EVAL_DEMUX} --only-samples  unmatch* ${DEMUX_BY_PRIMER}

progress_run seqkit stats -T ${RAW_FASTQ}/*.fastq.gz -o ${EVAL_SUMMARY}/RAW_FASTA/seqkit.tsv
progress_run seqkit stats -T ${DEMUX_BY_PRIMER}/*.fastq.gz -o ${EVAL_DEMUX}/seqkit.tsv

# Logs
first_log=$(find "$WORKDIR" -maxdepth 1 -name "*.log" -print | sort | head -n 1)
{
    head -n 1 "$first_log"
    find "$WORKDIR" -maxdepth 1 -name "*.log" | sort | xargs tail -q -n 1
} > ${EVAL_DEMUX}/CUTADAPT.log
rm -r ${WORKDIR}
progress_done "01_CUTADAPT" "$script_started" ""
