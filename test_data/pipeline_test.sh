#!/usr/bin/env bash
# Run the bundled dataset with strict syntax and verify the final artifacts.
# Requirements: Nextflow, Conda, and the hg19ToHg38 chain in ~/.pyliftover.
# Run from a fresh output directory. Extra arguments are passed to Nextflow.
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export NXF_VER="${NXF_VER:-26.04.2}"
export NXF_SYNTAX_PARSER=v2

nextflow run "$project_dir" -profile test,conda "$@"

for suffix in h.tsv.gz h.tsv.gz.tbi h.tsv.gz-meta.yaml running.log; do
    test -s "GCST1/final/GCST1.$suffix"
done
expected_version="$(nextflow config "$project_dir" -flat | awk -F "'" '$1 == "manifest.version = " { print $2 }')"
test -n "$expected_version"
grep -Fxq "    A. Pipeline Version: $expected_version" GCST1/final/GCST1.running.log
gzip -t GCST1/final/GCST1.h.tsv.gz
grep -q '^is_harmonised: true$' GCST1/final/GCST1.h.tsv.gz-meta.yaml
grep -q '^is_sorted: true$' GCST1/final/GCST1.h.tsv.gz-meta.yaml
grep -q $'^Result\tSUCCESS_HARMONIZATION$' GCST1/final/GCST1.running.log
gzip -cd GCST1/final/GCST1.h.tsv.gz | awk -F '\t' '
    NR == 1 && ($1 != "chromosome" || $2 != "base_pair_location") { exit 1 }
    END { if (NR != 5) exit 1 }
'
printf '%s\n' 'Strict-syntax test completed; final data, index, metadata, and log are present.'
