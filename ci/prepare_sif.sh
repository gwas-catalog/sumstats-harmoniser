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

umask 0027
pull_dir=$(mktemp -d "${SIF_PATH%/*}/.pull.XXXXXX")
workflow_stage=
cleanup() {
    rm -rf -- "$pull_dir"
    if [[ -n $workflow_stage ]]; then
        rm -rf -- "$workflow_stage"
    fi
}
trap cleanup EXIT
singularity pull "$pull_dir/image.sif" "$IMAGE_URI"
# Keep the token out of the image checks and unrelated subprocesses.
export -n SINGULARITY_DOCKER_USERNAME SINGULARITY_DOCKER_PASSWORD
singularity exec --cleanenv "$pull_dir/image.sif" bash -ec '
    command -v tabix
    command -v bgzip
    python /app/bin/map_to_build_nf.py --help >/dev/null
    python /app/bin/main_pysam.py --help >/dev/null
'
chmod 0640 "$pull_dir/image.sif"

export GIT_TERMINAL_PROMPT=0
[[ $WORKFLOW_REPO == https://* ]] || exit 1
workflow_dir="${HARMONISER_WORKFLOW_DIR:?missing workflow checkout path}"
checkout="$workflow_dir"
previous_revision=
if [[ -e $workflow_dir || -L $workflow_dir ]]; then
    if [[ -L $workflow_dir || ! -e $workflow_dir/.git ]]; then
        printf 'Expected a dedicated Git checkout at %s\n' "$workflow_dir" >&2
        exit 1
    fi
    changes=$(git -C "$checkout" status --porcelain)
    if [[ -n $changes ]]; then
        printf 'Workflow checkout has local changes: %s\n' "$checkout" >&2
        exit 1
    fi
    previous_revision=$(git -C "$checkout" rev-parse --verify HEAD)
else
    # Stage on the checkout filesystem so publication and rollback use renames.
    workflow_stage=$(mktemp -d "${workflow_dir%/*}/.workflow.XXXXXX")
    checkout="$workflow_stage/workflow"
    git init --quiet "$checkout"
    git -C "$checkout" remote add origin "$WORKFLOW_REPO"
fi

# Supply credentials only for this fetch. Disable persistent credential helpers.
# The helper shell expands the variables, keeping secrets out of Git arguments.
# shellcheck disable=SC2016
GIT_DEPLOY_USER="$SINGULARITY_DOCKER_USERNAME" GIT_DEPLOY_PASSWORD="$SINGULARITY_DOCKER_PASSWORD" \
    git -C "$checkout" -c credential.helper= -c http.followRedirects=false \
    -c credential.helper='!f() {
        if [ "$1" = get ]; then
            printf "username=%s\npassword=%s\n" "$GIT_DEPLOY_USER" "$GIT_DEPLOY_PASSWORD"
        fi
    }; f' fetch --no-tags "$WORKFLOW_REPO" "$WORKFLOW_REF"
unset SINGULARITY_DOCKER_USERNAME SINGULARITY_DOCKER_PASSWORD
if [[ $checkout == "$workflow_dir" ]]; then
    git -C "$checkout" remote set-url origin "$WORKFLOW_REPO"
fi
git -C "$checkout" cat-file -e "$WORKFLOW_REVISION:main.nf"
git -C "$checkout" checkout --detach "$WORKFLOW_REVISION"
if [[ $checkout != "$workflow_dir" ]]; then
    mv -T -- "$checkout" "$workflow_dir"
fi
if ! mv -fT -- "$pull_dir/image.sif" "$SIF_PATH"; then
    if [[ -n $previous_revision ]]; then
        git -C "$workflow_dir" checkout --detach "$previous_revision"
    else
        mv -T -- "$workflow_dir" "$checkout"
    fi
    exit 1
fi

printf 'Published workflow %s: %s/main.nf\n' "$WORKFLOW_REVISION" "$workflow_dir"
printf 'Published SIF: %s\n' "$SIF_PATH"
