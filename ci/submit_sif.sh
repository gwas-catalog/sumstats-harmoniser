#!/usr/bin/env bash
set -euo pipefail

: "${SLURM_REST_URL:?set SLURM_REST_URL}"
: "${SLURM_REST_USER:?set SLURM_REST_USER}"
: "${SLURM_REST_TOKEN:?set SLURM_REST_TOKEN}"
: "${CI_DEPLOY_USER:?set a registry deploy token username}"
: "${CI_DEPLOY_PASSWORD:?set a registry deploy token password}"
: "${CI_REGISTRY_IMAGE:?enable the GitLab container registry}"
: "${HARMONISER_SIF_DIR:?set HARMONISER_SIF_DIR for this environment}"
: "${HARMONISER_IMAGE_DIGEST:?missing the build image digest}"
: "${DEPLOY_ENV:?set DEPLOY_ENV to dev or prod}"
: "${CI_PROJECT_PATH:?missing the GitLab project path}"
: "${CI_COMMIT_SHA:?missing the workflow commit}"

[[ $HARMONISER_SIF_DIR == /* && $HARMONISER_SIF_DIR != / ]] || {
    echo 'HARMONISER_SIF_DIR must be an absolute shared directory' >&2
    exit 1
}
[[ $HARMONISER_IMAGE_DIGEST =~ ^sha256:[a-f0-9]{64}$ ]] || {
    echo 'Invalid image digest' >&2
    exit 1
}
[[ $DEPLOY_ENV == dev || $DEPLOY_ENV == prod ]] || {
    echo 'DEPLOY_ENV must be dev or prod' >&2
    exit 1
}

[[ $CI_COMMIT_SHA =~ ^[a-f0-9]{40}$ ]] || {
    echo 'Invalid workflow commit SHA' >&2
    exit 1
}

workflow_ref=refs/heads/dev
if [[ $DEPLOY_ENV == prod ]]; then
    workflow_ref="refs/tags/${CI_COMMIT_TAG:?missing the production release tag}"
fi

api_url=${SLURM_REST_URL%/}/slurm/v0.0.42
sif_dir=${HARMONISER_SIF_DIR%/}
sif_path="$sif_dir/sumstats-harmoniser-$DEPLOY_ENV.sif"
log_path="$sif_dir/prepare-harmoniser-sif-%j.log"

request() {
    curl --fail --silent --show-error --connect-timeout 10 --max-time 30 \
        --header 'Content-Type: application/json' \
        --header "X-SLURM-USER-NAME: $SLURM_REST_USER" \
        --header "X-SLURM-USER-TOKEN: $SLURM_REST_TOKEN" "$@"
}

payload=$(jq -n --rawfile script "$(dirname -- "${BASH_SOURCE[0]}")/prepare_sif.sh" \
    --arg uri "docker://$CI_REGISTRY_IMAGE@$HARMONISER_IMAGE_DIGEST" \
    --arg sif "$sif_path" --arg cwd "$sif_dir" --arg log "$log_path" \
    --arg module_init "${MODULE_INIT:-}" \
    --arg workflow_repo "git@gitlab.ebi.ac.uk:$CI_PROJECT_PATH.git" \
    --arg workflow_ref "$workflow_ref" --arg workflow_revision "$CI_COMMIT_SHA" \
    '{
        job: {
            script: $script,
            name: "prepare-harmoniser-sif",
            environment: [
                "PATH=/usr/local/bin:/usr/bin:/bin:/ebi/slurm/codon/bin",
                "MODULE_INIT=" + $module_init,
                "IMAGE_URI=" + $uri,
                "SIF_PATH=" + $sif,
                "WORKFLOW_REPO=" + $workflow_repo,
                "WORKFLOW_REF=" + $workflow_ref,
                "WORKFLOW_REVISION=" + $workflow_revision,
                "SINGULARITY_DOCKER_USERNAME=" + env.CI_DEPLOY_USER,
                "SINGULARITY_DOCKER_PASSWORD=" + env.CI_DEPLOY_PASSWORD
            ],
            current_working_directory: $cwd,
            standard_output: $log,
            standard_error: $log,
            tasks: 1,
            memory_per_cpu: 2048,
            time_limit: 25
        }
    }')
response=$(request --request POST --data-binary @- "$api_url/job/submit" <<<"$payload")
job_id=$(jq -er 'select((.errors // []) | length == 0) | .job_id | select(type == "number" and . > 0)' <<<"$response") || {
    echo 'Slurm did not accept the SIF job' >&2
    exit 1
}
printf 'Submitted Slurm job %s. Log: %s\n' "$job_id" "${log_path//%j/$job_id}"

deadline=$((SECONDS + 1800))
while ((SECONDS < deadline)); do
    response=$(request "$api_url/job/$job_id")
    state=$(jq -er '
        select((.errors // []) | length == 0)
        | .jobs[0].job_state
        | if type == "array" then .[0] else . end
        | strings
    ' <<<"$response") || {
        echo "Could not read status for Slurm job $job_id" >&2
        exit 1
    }

    case $state in
        COMPLETED)
            printf 'Published SIF: %s\n' "$sif_path"
            printf 'Workflow %s: %s/main.nf\n' "$CI_COMMIT_SHA" "${sif_path%.sif}"
            exit 0
            ;;
        PENDING | RUNNING | CONFIGURING | COMPLETING | SUSPENDED | RESIZING | SIGNALING | STAGE_OUT)
            sleep 5
            ;;
        *)
            echo "Slurm job $job_id ended in state $state" >&2
            exit 1
            ;;
    esac
done

echo "Timed out waiting for Slurm job $job_id" >&2
exit 1
