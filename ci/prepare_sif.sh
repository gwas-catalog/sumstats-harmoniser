#!/bin/bash -l
set -euo pipefail

# Keep the module search path set by the Codon login profile.
if [[ -n ${MODULE_INIT:-} ]] || ! command -v module >/dev/null; then
    # shellcheck disable=SC1090,SC1091
    source "${MODULE_INIT:-/etc/profile.d/modules.sh}"
fi

if ! module load singularityce/3.10.3; then
    printf 'Module load failed on %s. MODULEPATH=%s\n' "$(hostname)" "${MODULEPATH:-<unset>}" >&2
    module --version >&2 || true
    module avail singularityce >&2 || true
    exit 1
fi
singularity --version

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
