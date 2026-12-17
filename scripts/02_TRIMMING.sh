#!/bin/bash
source "${SCRIPT_PATH}/progress.sh"
script_started=$SECONDS
AMPLYMATE_SCRIPT_ARGS=("$@")
progress_start "02_TRIMMING"
# %% CONFIG
FWD_P=${FWD_P}
REV_P=${REV_P}
REMOVE_SEQ=${REMOVE_SEQ}
ADAPRTOR_MISMATCH=${ADAPRTOR_MISMATCH}

DEMUX_BY_PRIMER="${DEMUX_BY_PRIMER}"
RAW_FASTQ="${RAW_FASTQ}"
CUSTOM="${CUSTOM^^}"
TRIMMING="${TRIMMING}"
EVAL_TRIMMING=${EVAL_TRIMMING}
WORKDIR=${BASE_PATH}/_tmp
THREAD=1
JOBS=$THREADS

REPLACE="DEMUX"
SUFFIX="TRIM"

# %% MAIN
for DIR in ${TRIMMING} ${EVAL_TRIMMING} ${WORKDIR}
do
	if [ -d ${DIR} ]; then
		rm -r ${DIR}
	fi
done
mkdir -p ${TRIMMING} ${EVAL_TRIMMING} $WORKDIR

# Trimming illumina adaptor or forward/reverse primer from forward/reverse files
## Function
trimming_seq() {
    local started=$SECONDS status

    r1=$1
    local revcomp=()
    local remove_r1=() remove_r2=()
    if [[ -s "$REMOVE_SEQ" ]]; then
        remove_r1=(-b "file:$REMOVE_SEQ")
        remove_r2=(-B "file:$REMOVE_SEQ")
    fi
    if [[ "$CUSTOM" == "ON" ]]; then

        r2=${r1/_R1_/_R2_}
        out_r1=$(basename "${r1/_R1_/_fwd_TRIM_}")
        out_r2=$(basename "${r2/_R2_/_rev_TRIM_}")
    else
        revcomp=(--revcomp)
        r2=${r1/_fwd_/_rev_}
        out_r1=$(basename "$r1")
        out_r2=$(basename "$r2")
        out_r1=${out_r1/$REPLACE/$SUFFIX}
        out_r2=${out_r2/$REPLACE/$SUFFIX}
    fi

    base=${out_r1%%_fwd*}
	log="${WORKDIR}/${base}.log"

	if [ -f "$r2" ];then
		cutadapt \
		  --nextseq-trim 0 -j $THREAD \
		  -e $ADAPRTOR_MISMATCH -n 20 --report minimal "${revcomp[@]}" \
		  -g file:$FWD_P -G file:$REV_P \
		  -a file:$REV_P -A file:$FWD_P \
		  "${remove_r1[@]}" "${remove_r2[@]}" \
		  -o "${TRIMMING}/${out_r1}" -p "${TRIMMING}/${out_r2}"  \
		  $r1 $r2 \
          > "$log" 2>&1
	else
		cutadapt \
		  --nextseq-trim 0 -j $THREAD \
		  -e $ADAPRTOR_MISMATCH -n 20 --report minimal "${revcomp[@]}" \
		  -g file:$FWD_P \
		  -a file:$REV_P \
		  "${remove_r1[@]}" \
		  -o "${TRIMMING}/${out_r1}" \
		  $r1  \
          > "$log" 2>&1
	fi
    status=$?
    cat "$log"
    if (( status != 0 )); then return "$status"; fi
    progress_done "cutadapt | sample=$base" "$started"
}

export -f trimming_seq
export THREAD WORKDIR CUSTOM
export REPLACE SUFFIX

if [[ "$CUSTOM" == "ON" ]]; then
	INPUT_DIR="$RAW_FASTQ"
	INPUT_PATTERN='*_R1_*.fastq.gz'
else
	INPUT_DIR="$DEMUX_BY_PRIMER"
	INPUT_PATTERN='*_fwd_DEMUX_*.fastq.gz'
fi

find "$INPUT_DIR" -maxdepth 1 -type f -name "$INPUT_PATTERN" ! -name '*unmatch*' ! -name 'Undetermined*' -print0 | parallel -0 -j "$JOBS" trimming_seq {} || exit $?

# Evaluate result
progress_run fastqc ${TRIMMING}/*_TRIM*.fastq.gz --quiet -t ${JOBS}
progress_run multiqc --outdir  ${EVAL_TRIMMING} --ignore-samples unmatch* ${TRIMMING} --force
progress_run seqkit stats -T ${TRIMMING}/*.fastq.gz -o ${EVAL_TRIMMING}/seqkit.tsv

# Logs
first_log=$(find "$WORKDIR" -maxdepth 1 -name "*.log" -print | sort | head -n 1)
{
    head -n 1 "$first_log"
    find "$WORKDIR" -maxdepth 1 -name "*.log" | sort | xargs tail -q -n 1
} > ${EVAL_TRIMMING}/CUTADAPT.log
rm -r ${WORKDIR}
progress_done "02_TRIMMING" "$script_started" ""
