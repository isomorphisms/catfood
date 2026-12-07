#!/bin/sh
# Called by Actions before provisioning. Prefer a completed run on the same
# branch and validation source. A missing, failed or skipped job is no proof.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
head=$(git -C "$root" rev-parse HEAD)
source=$(sh "$root/followers/manage.sh" workbench-source "$head")
[ -n "$source" ] || { echo 'No workbench source in checkout' >&2; exit 1; }
printf 'source=%s\n' "$source"
if [ "${REQUIRE_CURRENT_RUN:-false}" = true ]; then
    printf 'run=true\ncancel_previous=false\n'
    exit 0
fi
case ${PREVIOUS:-} in
    ''|0000000000000000000000000000000000000000) previous_source= ;;
    *) previous_source=$(sh "$root/followers/manage.sh" workbench-source "$PREVIOUS" 2>/dev/null) || previous_source= ;;
esac
cancel_previous=false
if [ "$source" != "$previous_source" ] && [ "${COMPARE_PUSH:-false}" != true ] && [ "${AFTER_QUEUE:-false}" != true ]; then
    cancel_previous=true
fi

# Only a push from the same repository can cover another same-repository PR.
# A rerun or fork must not borrow a same-named branch on a different remote.
# Reconciliation may have introduced a runtime receipt obligation after an
# earlier workbench ran. Pending jobs also need a still-available artifact
# from a run with the same job definition.
receipt_job=
if [ "$VALIDATION_JOB" = full-workbench ]; then
    trigger=$(sh "$root/followers/manage.sh" latest)
    if ! trigger=$(sh "$root/followers/manage.sh" resolve "$trigger"); then
        printf 'run=true\ncancel_previous=false\n'
        exit 0
    fi
    short=$(printf %.12s "$trigger")
    job=$root/followers/jobs/catfood-$short-github-x86_64.tsv
    if [ -e "$job" ] && ! awk -F '\t' '$1=="state" && $2=="accepted" {found=1} END {exit !found}' "$job"; then
        receipt_job=followers/jobs/catfood-$short-github-x86_64.tsv
    fi
fi
# Matrix evidence is reusable only when every named cell ran.
has_validation_jobs() {
    awk -v expected="$VALIDATION_JOB" '
        { found[$0] = 1 }
        END {
            n = split(expected, jobs, "\n")
            for (i = 1; i <= n; i++) if (!(jobs[i] in found)) exit 1
            if (!n) exit 1
        }
    '
}
candidate_file=$(mktemp)
trap 'rm -f "$candidate_file"' EXIT HUP INT TERM
if ! gh api --paginate --method GET "repos/$GITHUB_REPOSITORY/actions/workflows/$WORKFLOW_FILE/runs" \
    -f "branch=$SOURCE_BRANCH" -f per_page=100 \
    --jq '.workflow_runs[] | select(.event == "push" or .event == "pull_request") | [.id, .head_repository.full_name, .head_sha, .status] | @tsv' > "$candidate_file"; then
    printf 'Actions history unavailable; scheduling %s for %s.\n' "$WORKFLOW_FILE" "$source" >> "$GITHUB_STEP_SUMMARY"
    printf 'run=true\ncancel_previous=false\n'
    exit 0
fi
while IFS="$(printf '\t')" read -r run_id repository candidate status; do
    [ "$run_id" != "$GITHUB_RUN_ID" ] || continue
    [ "$repository" = "$SOURCE_REPO" ] || continue
    git -C "$root" merge-base --is-ancestor "$source" "$candidate" 2>/dev/null || continue
    # Either event may have acquired the slot first, including a later ledger
    # descendant. Both heads must belong to the same line of validation source.
    if ! git -C "$root" merge-base --is-ancestor "$candidate" "$head" 2>/dev/null &&
       ! git -C "$root" merge-base --is-ancestor "$head" "$candidate" 2>/dev/null; then continue; fi
    other=$(sh "$root/followers/manage.sh" workbench-source "$candidate") || continue
    [ "$other" = "$source" ] || continue
    # A product push may arrive after its equivalent PR event. Leave the
    # other event's active validation in its slot even when PREVIOUS differs.
    case $status in queued|in_progress|waiting|requested|pending) cancel_previous=false ;; esac
    # A sibling (including the ledger verifier) may be pending or failed.
    # Its result is independent of this job. Only the completed validation
    # and its direct-work step can prove this cell. A job that reused a prior
    # run also succeeds, but its direct-work step was skipped.
    case $status in completed|in_progress|queued) ;; *) continue ;; esac
    if ! direct=$(gh api --paginate "repos/$GITHUB_REPOSITORY/actions/runs/$run_id/jobs?per_page=100" \
        --jq '.jobs[] | select(.conclusion == "success" and any(.steps[]?; .name == "Record direct validation" and .conclusion == "success")) | .name'); then continue; fi
    if ! printf '%s\n' "$direct" | has_validation_jobs; then continue; fi
    required_artifact=
    if [ -n "${ARTIFACT_PREFIX:-}" ]; then
        if [ "${ARTIFACT_USES_RUN_ID:-false}" = true ]; then
            required_artifact=$ARTIFACT_PREFIX$run_id
        else
            required_artifact=$ARTIFACT_PREFIX$candidate
        fi
    fi
    if [ -n "$receipt_job" ]; then
        # A run predating the job, or one which skipped its artifact upload,
        # cannot satisfy the new job. Any changed job definition requires a
        # fresh attempt. The actual source run remains the artifact owner.
        git -C "$root" diff --quiet "$candidate" "$head" -- "$receipt_job" || continue
        required_artifact=github-x86_64-follower-receipt
    fi
    if [ -n "$required_artifact" ]; then
        artifacts=$(gh api --paginate "repos/$GITHUB_REPOSITORY/actions/runs/$run_id/artifacts?per_page=100" \
            --jq '.artifacts[] | select(.expired == false and .size_in_bytes > 0) | .name') || continue
        printf '%s\n' "$artifacts" | grep -Fx -- "$required_artifact" >/dev/null || continue
    fi
    printf 'run=false\ncancel_previous=false\nevidence_run=%s\n' "$run_id"
    printf 'Reusing [%s](%s/actions/runs/%s) for validation source `%s`.\n' \
        "$WORKFLOW_FILE" "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY" "$run_id" "$source" >> "$GITHUB_STEP_SUMMARY"
    exit 0
done < "$candidate_file"
printf 'No completed validation with the required evidence was found for %s at source `%s`. Scheduling this run.\n' \
    "$WORKFLOW_FILE" "$source" >> "$GITHUB_STEP_SUMMARY"
printf 'run=true\ncancel_previous=%s\n' "$cancel_previous"
