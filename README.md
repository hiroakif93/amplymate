# Amplicon analysis mate
This repository provides a pipeline for analyzing MiSeq/MiSeq i100 outputs.

## Requirements
- [Docker](https://docs.docker.com/engine/install/ubuntu/)

## Usage
### Build Docker image
Change the program versions using arguments in amplymate.  
Dockerfile, especially because the version of parallel may change.  
Then,
```
# Open terminal on ampymate, then
UID=$(id -u) GID=$(id -g) docker compose -f docker/amplymate_v1.0.yaml build
```
Do not forget to add the UID and GID, as file permissions are restricted without these prefixes.

### Perform Programs
There are three ways to perform programs.

By default, Amplymate starts with primer demultiplexing (`01_CUTADAPT.sh`).
When the FASTQ files have already been demultiplexed using custom sequencing
primers, set the following value in `amplymate_v1.0.yaml`:

```
CUSTOM: "ON"
```

With `CUSTOM: "ON"`, `01_CUTADAPT.sh` only writes the raw FASTQ evaluation and
then `RUN_ALL.sh` continues at trimming. In this mode, the input FASTQ files
are read from `DEMUX` and are expected to use the usual `_R1_`/`_R2_` naming
convention. The default `CUSTOM: "OFF"` keeps the existing
primer-demultiplexing flow.

In step 03, `FILTER_AND_TRIM` contains a JSON object in the Compose YAML.
R reads it as a named list and passes its entries directly to `filterAndTrim()`;
only the input/output file paths are supplied by the script. Use the function's
argument names, JSON booleans (`true`/`false`), and arrays for R1/R2-specific values
(for example, `"maxEE": [2, 5]`). Omitted arguments use DADA2's defaults.
To remove 25 bases from each end after primer/adapter removal, set
`"trimLeft": 25`, `"trimRight": 25`, and `"truncLen": 0` within this object.
Quality filtering still applies.

1. Run without entering the Docker container.
  Copy `amplymate_v1.0.yaml` from the Docker folder to the MiSeq output folder, which often starts with the sequence date.
  e.g. `cp "amplymate_v1.0.yaml" to "20260101_SHxxxx..."`

  Specify a folder to mount on Docker. The path requires the full path, not a relative one.
  ```
  MOUNT_PATH="$(pwd)"
  SCRIPT_PATH="$(pwd)/scripts"
  COMPOSE_YAML="$(pwd)/amplymate_v1.0.yaml"
  GENOME_DB="$HOME/db"
  ```

  Export the above variables to the system and run Docker.
  ```
  export MOUNT_PATH SCRIPT_PATH GENOME_DB
  
  docker compose -f $COMPOSE_YAML \
    run --rm --user "$(id -u):$(id -g)" amplymate \
    bash /data/_SCRIPTS/01_CUTADAPT.sh -f ${SCRIPT_PATH}/FWD.fasta -e ${CUTADAPT_eroor}
  ```

2. Run interactively.
```
docker compose -f $COMPOSE_YAML run --user "$(id -u):$(id -g)" --rm amplymate bash
```

3. Run on Rstudio server.
```
docker compose -f $COMPOSE_YAML up -d amplymate
open http://localhost:8787/
```

### Taxonomy settings in steps 05 and 06

`Taxalevel` is a JSON array naming the reference FASTA's taxonomy ranks in order.
Step 05 passes it to `assignTaxonomy(taxLevels = ...)`. SILVA 144's genus reference
uses `["Domain", "Kingdom", "Phylum", "Class", "Order", "Family", "Genus"]`.
Earlier SILVA genus references
start with `Kingdom` and have six ranks. Step 06 applies `TARGET_TAXA` to the first
rank in `Taxalevel`, so SILVA 144 filters on `Domain` rather than `Kingdom`.

`REF_DB_SPECIES` specifies the additional species-assignment FASTA in `/db` for
`addSpecies()`. Use `silva_v144_assignSpecies.fa.gz` with SILVA 144, or an empty
string to keep genus-level results without species assignment. `Species` is
added by `addSpecies()` and is not part of the genus-reference `Taxalevel` list.

`ANNOTATION_BATCH_SIZE` sets the number of ASVs per taxonomy-assignment batch
in step 05, including optional species assignment. Set it under
`services.amplymate.environment` in the Compose YAML:

```yaml
ANNOTATION_BATCH_SIZE: 5000
```

If omitted, the default is 5000, preserving the existing behavior. Values must
be positive integers from 1 to 2147483647; blank or invalid values stop step 05
with an error. The final batch uses the remaining ASVs, and progress reports
use the configured size. A value at least as large as the total ASV count
processes all ASVs in one batch. Changes apply to the next step-05 invocation;
an already running container keeps its original settings.

### Error-model selection in step 04

Set `ERROR_MODEL` in the Compose YAML to choose the error-estimation function by
name independently for each read direction. The default is:

```yaml
ERROR_MODEL: '{"R1":"dada2::makeBinnedQualErrfun","R2":"dada2::makeBinnedQualErrfun"}'
```

Available function names are `dada2::loessErrfun`, `dada2::makeBinnedQualErrfun`,
`loessErrfun_mod1`, `loessErrfun_mod2`, `loessErrfun_mod3`, and `loessErrfun_mod4`.
The DADA2 functions are used directly, without wrappers. `makeBinnedQualErrfun`
receives the Q values read from that direction's input FASTQ files. The modified
loess functions are defined in `scripts/error_models.R`, which step 04 loads with
`source()` via `SCRIPT_PATH`. Keep this file with the other scripts when copying
Amplymate to a run folder.

Models 1–4 are based on [DADA2 issue #1307](https://github.com/benjjneb/dada2/issues/1307).
They use the highest observed Q instead of the issue's fixed Q40 for the
error-rate floor; this is not a strict monotonicity constraint.

Step 04 calls `learnErrors` once per available direction with the selected
estimator and the existing `nbases = 1e8` setting. There is no train/validation
split, automatic model comparison, NLL scoring, or second learning pass.
Denoising still uses all original filtered reads. R2 is skipped for single-end
input.

Step 04 saves complete R1/R2 learning objects to
`04_DENOISING/error_model_learning.rds`, together with model names, observed
Q scores, input file order/size/mtime, filtering parameters, model function
definitions, custom model source, DADA2 options, and session versions.
The learning objects retain estimated rates, transition counts and iteration
history returned by `learnErrors`. Plots are saved to
`EVAL/learnErros_w_binning.pdf`.

`04_DENOISING/denoised_abundances.rds` retains per-sample sequence abundances
for each direction, before merging. Existing sequence tables and FASTA files
retain merged and non-chimeric results. Large dereplication objects are not saved.

For subsequent model comparisons, use these saved numeric outputs, not only
the plots. Candidate-specific transition counts are not a fixed benchmark:
compare candidate rates on the same reference counts when assessing fit, and
report that an in-sample reference is not independent ground truth. Assess
mock-community recovery and downstream sequence abundances separately.
This output change does not select a model automatically or rerun learning.
