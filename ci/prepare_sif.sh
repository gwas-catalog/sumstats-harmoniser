#!/usr/bin/env bash
set -euo pipefail

# shellcheck disable=SC1090
source "${MODULE_INIT:-/etc/profile.d/modules.sh}"
module purge
module load singularityce/3.10.3

if [[ -f $SIF_PATH ]]; then
    singularity inspect "$SIF_PATH" >/dev/null
else
    pull_dir=$(mktemp -d "${SIF_PATH%/*}/.pull.XXXXXX")
    trap 'rm -rf -- "$pull_dir"' EXIT
    singularity pull "$pull_dir/image.sif" "$IMAGE_URI"
    singularity inspect "$pull_dir/image.sif" >/dev/null
    chmod 0640 "$pull_dir/image.sif"
    mv -- "$pull_dir/image.sif" "$SIF_PATH"
fi

printf 'Published SIF: %s\n' "$SIF_PATH"
