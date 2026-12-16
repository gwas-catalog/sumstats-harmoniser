#!/usr/bin/env bash
# Exercise the CI-to-Slurm boundary without a registry or cluster.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export tmp
export SLURM_REST_URL=https://slurm.invalid SLURM_REST_USER=test SLURM_REST_TOKEN=test
export CI_DEPLOY_USER=reader CI_DEPLOY_PASSWORD=test CI_REGISTRY_IMAGE=registry.invalid/group/project
export CI_PROJECT_URL=https://gitlab.invalid/group/project CI_COMMIT_SHA=0123456789012345678901234567890123456789
export HARMONISER_WORKFLOW_DIR=/workflows/dev/harmoniser/
export SINGULARITY_CACHEDIR=/shared/dev/ DEPLOY_ENV=dev
export HARMONISER_IMAGE_DIGEST=sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef

cat > "$tmp/curl" <<'MOCK'
#!/usr/bin/env bash
case "$*" in
    *'--request POST '*)
        cat > "$tmp/payload"
        echo '{"job_id":42,"errors":[]}' ;;
    *'--request DELETE '*)
        echo "${!#}" > "$tmp/cancel"
        echo '{"errors":[]}' ;;
    *) echo "$STATUS" ;;
esac
MOCK
chmod +x "$tmp/curl"
export PATH="$tmp:$PATH"
run_submission() {
    bash submit_sif.sh > "$tmp/log" 2>&1
}

export STATUS='{"jobs":[{"job_id":42,"job_state":["COMPLETED"]}]}'
run_submission || { cat "$tmp/log" >&2; exit 1; }
check_deployment_job() {
    jq -e '.job |
        .name == "prepare-harmoniser-sif" and
        .dependency == "singleton" and
        .open_mode == ["TRUNCATE"] and
        .standard_output == ("/shared/" + env.DEPLOY_ENV + "/prepare-harmoniser-sif.log") and
        .standard_error == .standard_output and
        (.environment | index("HARMONISER_WORKFLOW_DIR=/workflows/" + env.DEPLOY_ENV + "/harmoniser") != null) and
        (.environment | index("WORKFLOW_REPO=https://gitlab.invalid/group/project.git") != null) and
        (.script | startswith("#!/bin/bash -l\n"))
    ' "$tmp/payload" >/dev/null
}

check_deployment_job
jq -e '.job.environment | contains([
        "IMAGE_URI=docker://registry.invalid/group/project@" + env.HARMONISER_IMAGE_DIGEST,
        "WORKFLOW_REVISION=" + env.CI_COMMIT_SHA,
        "WORKFLOW_REF=refs/heads/dev",
        "SINGULARITY_CACHEDIR=/shared/dev",
        "SIF_PATH=/shared/dev/sumstats-harmoniser.sif"
    ])' "$tmp/payload" >/dev/null
[[ ! -e $tmp/cancel ]]

export HARMONISER_WORKFLOW_DIR=/workflows/prod/harmoniser
export DEPLOY_ENV=prod CI_COMMIT_TAG=v1.2.3 SINGULARITY_CACHEDIR=/shared/prod
export STATUS='{"jobs":[{"job_id":42,"job_state":"FAILED"}]}'
if run_submission; then exit 1; fi
grep -q 'ended in state FAILED' "$tmp/log"
check_deployment_job
jq -e '.job.environment | contains(["WORKFLOW_REF=refs/tags/v1.2.3",
    "SINGULARITY_CACHEDIR=/shared/prod",
    "SIF_PATH=/shared/prod/sumstats-harmoniser.sif"])' "$tmp/payload" >/dev/null
[[ ! -e $tmp/cancel ]]

export STATUS='{"jobs":[{"job_id":43,"job_state":"COMPLETED"}]}'
if run_submission; then exit 1; fi
[[ $(cat "$tmp/cancel") == "$SLURM_REST_URL/slurm/v0.0.42/job/42" ]]
if HARMONISER_WORKFLOW_DIR="$SINGULARITY_CACHEDIR/workflow" run_submission; then exit 1; fi
grep -q 'separate from SINGULARITY_CACHEDIR' "$tmp/log"

export CI_PROJECT_URL=http://gitlab.invalid/group/project
if run_submission; then exit 1; fi
grep -q 'HTTPS CI_PROJECT_URL' "$tmp/log"
echo 'Slurm submission tests passed'
