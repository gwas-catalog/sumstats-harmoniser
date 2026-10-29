#!/usr/bin/env bash
# Validate mode selection without executing pipeline tasks.
set -euo pipefail
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export NXF_VER="${NXF_VER:-26.04.2}"
export NXF_SYNTAX_PARSER=v2
review_dir="$(mktemp -d)"
trap 'rm -rf "$review_dir"' EXIT
cd "$review_dir"

for flags in '--harm --gwascatalog' '--harm --reference' '--gwascatalog --reference' '--harm --gwascatalog --reference'; do
    read -r -a modes <<< "$flags"
    if nextflow run "$project_dir" -preview "${modes[@]}" > output.log 2>&1; then
        printf 'Conflicting modes were accepted: %s\n' "$flags" >&2
        exit 1
    fi
    grep -q 'Choose only one mode:' output.log
done

for mode in --harm --gwascatalog --reference; do
    nextflow run "$project_dir" -preview "$mode" \
        --ref "$project_dir/test_data" --chromlist 1,22 \
        --file "$project_dir/test_data/GCST1.tsv" \
        --all_harm_folder "$project_dir/test_data" --ftp "$review_dir/results" > output.log 2>&1
done
printf '%s\n' 'Conflicting modes rejected; each individual mode accepted.'
