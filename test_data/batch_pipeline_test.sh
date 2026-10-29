#!/usr/bin/env bash
# Check that both studies survive the full strand-count branch.
# Run from a fresh output directory with the same requirements as pipeline_test.sh.
set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export NXF_VER="${NXF_VER:-26.04.2}"
export NXF_SYNTAX_PARSER=v2

mkdir -p batch_inputs
for study in GCST1 GCST2; do
    cp "$project_dir/test_data/GCST1.tsv" "batch_inputs/$study.tsv"
    sed "s/GCST1/$study/g" "$project_dir/test_data/GCST1.tsv-meta.yaml" > "batch_inputs/$study.tsv-meta.yaml"
done
printf '%s\n' "$PWD/batch_inputs/GCST1.tsv" "$PWD/batch_inputs/GCST2.tsv" > batch_inputs/list.txt
cat > batch_inputs/test.config <<'CONFIG'
process {
    withName: map_to_build { memory = '1 GB' }
}
CONFIG

nextflow -c batch_inputs/test.config run "$project_dir" \
    -profile standard,conda --harm --chromlist 1,22 --threshold 0.5 \
    --ref "$project_dir/test_data" --list "$PWD/batch_inputs/list.txt" "$@"

for study in GCST1 GCST2; do
    test -s "$study/total_strand_count.tsv"
    for suffix in h.tsv.gz h.tsv.gz.tbi h.tsv.gz-meta.yaml running.log; do
        test -s "$study/final/$study.$suffix"
    done
    grep -q $'^Result\tSUCCESS_HARMONIZATION$' "$study/final/$study.running.log"
    gzip -cd "$study/final/$study.h.tsv.gz" | awk -F '\t' '
        NR == 1 && ($1 != "chromosome" || $2 != "base_pair_location") { exit 1 }
        END { if (NR != 5) exit 1 }
    '
done
cmp <(gzip -cd GCST1/final/GCST1.h.tsv.gz) <(gzip -cd GCST2/final/GCST2.h.tsv.gz)
printf '%s\n' 'Both studies completed the full strand-count branch and produced matching results.'
