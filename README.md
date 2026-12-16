# GWAS summary statistics harmoniser

> [!IMPORTANT]
> You do not need to run the [summary statistics harmoniser](https://github.com/gwas-catalog/sumstats-harmoniser) before submitting data to the GWAS Catalog. The GWAS Catalog will harmonise SNP data automatically where applicable.

This pipeline harmonises GWAS summary statistics: it converts variant locations to the target genome assembly and aligns variants with reference data. It maps variant identifiers to locations, identifies their orientation, resolves rsIDs from locations and alleles, and aligns variants to the reference strand.

See the [pipeline documentation](https://gwas-catalog.github.io/sumstats-harmoniser/) for more detail.

## Requirements

For a local Conda run, install Nextflow 26.04.2 and Conda. On Codon, follow the [cluster instructions](#running-on-codon) below. Follow the [Nextflow installation guide](https://www.nextflow.io/docs/latest/getstarted.html#installation) for its Java requirements. The Conda environment provides Python 3.13, tabix and the Python packages used by the pipeline. Nextflow 26.04.2 is the tested version. Strict syntax is enabled by default in Nextflow 26.04 and later; do not disable it for this pipeline.

The variant mapping step requests 28 GB of memory. Reducing this to about 20 GB may work, but lower limits can cause failures. For a small local trial, use the test dataset or process chromosome 22 only.

> [!NOTE]
> We no longer publish images on Docker Hub. If a container is required, build an image using the repository's [Dockerfile](Dockerfile). See the [build guidance](https://github.com/gwas-catalog/sumstats-harmoniser/discussions/150#discussioncomment-19257731).

## Publishing container images on EMBL-EBI GitLab

Pushes to `dev` publish `dev-<commit SHA>`. Protected tags of the form `vX.Y.Z` publish the corresponding production tag. Use a runner that supports Docker-in-Docker and the GitLab Dependency Proxy. Protect the release tags and the `dev` branch and restrict deployment credentials to trusted pipelines.

GitLab pushes the Docker image to the project’s Container Registry and passes its digest to `prepare_sif`. This job submits a Codon Slurm job via REST and waits up to 30 minutes. On Codon, SingularityCE 3.10.3 pulls the image by digest, builds the SIF locally and checks tabix, bgzip and two Python commands. CI requests cancellation if it times out or loses track of the job.

GitLab queues development and production deployments in one resource group. Both submit a Slurm job named `prepare-harmoniser-sif` with the `singleton` dependency. Use the same Slurm user for both environments so Slurm also serialises the jobs if a pipeline is interrupted.

The `dev` and `prod` GitLab environments each inherit `SINGULARITY_CACHEDIR`. These must point to separate shared directories because both environments use the same filenames. Use a shared group for the Slurm and workflow accounts and set the directory’s setgid bit so the SIF inherits that group.

The deployment job also needs the following GitLab variables.

- `SLURM_REST_URL`, `SLURM_REST_USER` and `SLURM_REST_TOKEN` configure Slurm REST submission.
- `CI_DEPLOY_USER` and `CI_DEPLOY_PASSWORD` identify a GitLab deploy token with `read_registry` access.

The Slurm job publishes `$SINGULARITY_CACHEDIR/sumstats-harmoniser.sif` and checks out the matching GitLab commit in `$SINGULARITY_CACHEDIR/sumstats-harmoniser/`. The Codon deployment account needs non-interactive SSH read access to this GitLab project and the GitLab host key in its known hosts. The job creates the checkout on the first deployment and updates it in place.

### Running on Codon

Run Nextflow on a host that can submit and monitor Slurm jobs. This can be a batch job if the cluster permits submission from compute nodes. The host needs Java, Nextflow and the Slurm client. Load SingularityCE so that the submitted jobs can run `singularity exec`. Nextflow calls `sbatch` on the host, so the task image needs no Slurm bindings, Java or Nextflow.

Run from a writable shared launch directory. Set `SINGULARITY_CACHEDIR` in the scheduler environment to the same directory used for deployment. For example, with `ref` and `file` set to absolute paths on shared storage, run

```bash
module load singularityce/3.10.3
workflow="$SINGULARITY_CACHEDIR/sumstats-harmoniser"
NXF_VER=26.04.2 nextflow run "$workflow/main.nf" -profile codon \
    --harm --ref "$ref" --file "$file" -resume
```

The `codon` profile selects Slurm and the adjacent `$workflow.sif`. For scheduled runs, keep your workflow arguments and any site settings from `nextflow -c "$nf_conf" run ...`. Remove any container overrides from that file. The `ftp_copy` step still runs directly on the datamover node.

All nodes must see the checkout, SIF, work directory and data at the same paths. Nextflow mounts task inputs automatically. If the site does not already mount the reference directory inside Singularity, add a bind for that path to `singularity.runOptions` in the site configuration. Schedule deployments between runs because both the checkout and SIF are updated in place.

## Run a small test

```bash
NXF_VER=26.04.2 NXF_SYNTAX_PARSER=v2 nextflow run gwas-catalog/sumstats-harmoniser -r main -profile test,conda
```

Nextflow downloads the pipeline and reuses it for later runs. By default, downloaded pipelines are stored under `$HOME/.nextflow/assets`.

The test converts GRCh37 coordinates to GRCh38. If automatic chain-file download fails, cache the [UCSC conversion file](https://hgdownload.soe.ucsc.edu/goldenPath/hg19/liftOver/hg19ToHg38.over.chain.gz) before running it:

```bash
mkdir -p "$HOME/.pyliftover"
curl --fail --location \
  https://hgdownload.soe.ucsc.edu/goldenPath/hg19/liftOver/hg19ToHg38.over.chain.gz \
  -o "$HOME/.pyliftover/hg19ToHg38.over.chain.gz"
```

To test a local checkout, run `bash /absolute/path/to/sumstats-harmoniser/test_data/pipeline_test.sh` from a fresh output directory. This checks strict syntax and the final output files. To check that two studies both complete the extra strand-count step, run `bash /absolute/path/to/sumstats-harmoniser/test_data/batch_pipeline_test.sh` from another fresh output directory.


## Prepare reference files

The reference bundle contains files used to harmonise the data, including Ensembl variant reference data (GRCh38, dbSNP 151) and a synonyms table. Download the bundle from the [GWAS Catalog reference files server](https://ftp.ebi.ac.uk/pub/databases/gwas/harmonisation_resources/).

Alternatively, prepare reference files with the pipeline:

```bash
nextflow run gwas-catalog/sumstats-harmoniser -r main \
  -profile standard,conda \
  --reference \
  --ref /absolute/path/to/reference
```

The reference preparation defaults are defined in [config/reference.config](config/reference.config):

```text
remote_vcf_location = ftp://ftp.ensembl.org/pub/current_variation/vcf/homo_sapiens
remote_ensembl_variation = ftp://ftp.ensembl.org/pub/release-100/mysql/homo_sapiens_variation_100_38
```

Use `--remote_vcf_location` and `--remote_ensembl_variation` to choose other sources. Use `--chrom 22` for one chromosome or `--chromlist 22,X,Y` for several.

## Prepare input files

Format and validate the summary statistics using [GWAS SumStats Tools](https://github.com/gwas-catalog/gwas-sumstats-tools). Each data file also needs a YAML metadata file beside it. Append `-meta.yaml` to the full data filename: for example, `study.tsv` needs `study.tsv-meta.yaml`.

The metadata must describe the genome assembly and coordinate system. This example uses GRCh37 and positions counted from 1. Replace the example values, including the filename and checksum, with values for the input data.

```yaml
date_metadata_last_modified: 2023-02-09
genome_assembly: GRCh37
coordinate_system: 1-based
data_file_name: study.tsv
file_type: GWAS-SSF v0.1
data_file_md5sum: 32ce41c3dca4cd9f463a0ce7351966fd
is_harmonised: false
is_sorted: false
```

## Run the pipeline

### One file

```bash
nextflow run gwas-catalog/sumstats-harmoniser -r main \
  -profile standard,conda \
  --harm \
  --ref /absolute/path/to/reference \
  --file /absolute/path/to/study.tsv
```

### Several files

Create a text file with one absolute data file path per line. Each data file needs its own metadata file.

```bash
nextflow run gwas-catalog/sumstats-harmoniser -r main \
  -profile standard,conda \
  --harm \
  --ref /absolute/path/to/reference \
  --list /absolute/path/to/list.txt
```

Results are written below the directory where the command runs, grouped by study. Intermediate results appear in numbered step directories; final results appear in each study's `final` directory. Nextflow also keeps task files in its work directory.

Add `-resume` to reuse cached results when restarting a run. Keep the work directory and Nextflow cache for this to work.

### Cluster settings and environment caching

For the repository's cluster settings, use `-profile executor,conda` and review [config/executor.config](config/executor.config) first.

To use other settings, create a custom configuration file, such as `custom.config`:

```groovy
profiles {
    cluster {
        process.executor = 'sge'
        process.queue = 'long'
    }
}

conda.cacheDir = '/absolute/path/to/shared/conda-cache'
```

Pass it with `--custom_config /absolute/path/to/custom.config -profile cluster,conda`. Adjust the executor and queue for the cluster. Process memory limits are defined in [config/basic.config](config/basic.config).

By default, Nextflow stores Conda environments in the work directory. Setting `conda.cacheDir` allows runs with different work directories to reuse environments. On a cluster, use a path that all compute nodes can access. See the [Nextflow executor documentation](https://www.nextflow.io/docs/latest/executor.html) for supported systems.

### GWAS Catalog operations

The `--gwascatalog` mode supports the GWAS Catalog's routine processing. It reads data files from `--all_harm_folder`, harmonises them, and uses the file-handling steps configured in [config/gwascatalog.config](config/gwascatalog.config). Review these settings before running this mode: they include moving result files.

```bash
nextflow run gwas-catalog/sumstats-harmoniser -r main \
  -profile executor,conda \
  --gwascatalog \
  --ref /absolute/path/to/reference \
  --all_harm_folder /absolute/path/to/input \
  --ftp /absolute/path/to/results
```

## Methods and support

Read about the [GWAS Catalog harmonisation methods](https://www.ebi.ac.uk/gwas/docs/methods/summary-statistics) and the [pipeline documentation](https://gwas-catalog.github.io/sumstats-harmoniser/).

- Email the GWAS Catalog team at gwas-info@ebi.ac.uk with questions or feedback.
- Report bugs in [GitHub Issues](https://github.com/gwas-catalog/sumstats-harmoniser/issues).
- Ask questions in [GitHub Discussions](https://github.com/gwas-catalog/sumstats-harmoniser/discussions).

## Citation

If this tool contributes to research, follow the [GWAS Catalog citation guidance](https://www.ebi.ac.uk/gwas/docs/about).
