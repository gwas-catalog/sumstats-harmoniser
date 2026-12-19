---
sidebar_position: 1
---
# Getting started

## Install the requirements

Use Linux or macOS, Conda, and **Nextflow 26.04.2**, the version tested with this pipeline. Follow the [Nextflow installation instructions](https://docs.seqera.io/nextflow/install) for its Java requirements. The Conda profile installs Python, tabix and the Python dependencies.

Check the installed tools:

```bash
java -version
NXF_VER=26.04.2 nextflow -version
conda --version
```

Nextflow 26.04 and later enables [strict syntax](https://docs.seqera.io/nextflow/strict-syntax) by default. The test below sets `NXF_SYNTAX_PARSER=v2` explicitly so it also verifies that parser setting. Do not switch to the legacy parser to run this pipeline.

## Prepare the conversion chain

The supplied dataset uses GRCh37 coordinates. Converting it to GRCh38 needs a UCSC liftover chain, which describes how positions correspond between the two assemblies. If automatic download fails, download the file over HTTPS into pyliftover's cache:

```bash
mkdir -p "$HOME/.pyliftover"
curl --fail --location \
  https://hgdownload.soe.ucsc.edu/goldenPath/hg19/liftOver/hg19ToHg38.over.chain.gz \
  -o "$HOME/.pyliftover/hg19ToHg38.over.chain.gz"
```

## Run the test pipeline

Run this command from a fresh output directory:

```bash
NXF_VER=26.04.2 NXF_SYNTAX_PARSER=v2 nextflow run gwas-catalog/sumstats-harmoniser \
  -r main -profile test,conda
```

Nextflow downloads the pipeline into its assets cache, creates the Conda environment, and processes `GCST1.tsv` with its metadata and the chromosome 1 and 22 reference files in `test_data/`.

The `-r` option selects the pipeline branch or release. The running log reads the pipeline version from `manifest.version` in `nextflow.config`. There is no separate `--version` parameter to maintain.

For a local checkout, the smoke-test script also checks the final data, index, metadata and log:

```bash
bash /absolute/path/to/sumstats-harmoniser/test_data/pipeline_test.sh
```

Keep the work directory and Nextflow cache to reuse completed tasks with `-resume`.

## Check the results

Results appear under `GCST1/` in the directory where the command runs. Numbered directories contain intermediate files. The `final/` directory contains:

- `GCST1.h.tsv.gz`: harmonised summary statistics.
- `GCST1.h.tsv.gz.tbi`: the tabix index.
- `GCST1.h.tsv.gz-meta.yaml`: updated metadata.
- `GCST1.running.log`: the harmonisation report.

A successful process exit means the workflow ran. Check the running log for the data's harmonisation outcome before using the results.
