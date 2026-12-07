#!/bin/sh
# Called by Actions before provisioning. Prefer a completed run on the same
# branch and validation source. A missing, failed or skipped job is no proof.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
head=$(git -C "$root" rev-parse HEAD)
source=$(sh "$root/followers/manage.sh" workbench-source "$head")
[ -n "$source" ] || { echo 'No workbench source in checkout' >&2; exit 1; }
printf 'source=%s\n' "$source"
case ${PREVIOUS:-} in
    ''|0000000000000000000000000000000000000000) previous_source= ;;
    *) previous_source=$(sh "$root/followers/manage.sh" workbench-source "$PREVIOUS" 2>/dev/null) || previous_source= ;;
esac
if [ "$source" != "$previous_source" ] && [ "${COMPARE_PUSH:-false}" != true ]; then
    printf 'run=true\ncancel_previous=true\n'
    exit 0
fi
# A ledger-only or duplicate PR job may retry missing evidence. It must not
# cancel an in-flight source run while it waits for that evidence.
printf 'cancel_previous=false\n'

# Only a push from the same repository can cover another same-repository PR.
# A rerun or fork must not borrow a same-named branch on a different remote.
# Reconciliation may have introduced a runtime receipt obligation after an
# earlier workbench ran. Pending jobs also need a still-available artifact
# from a run with the same job definition.
receipt_job=
if [ "$VALIDATION_JOB" = full-workbench ]; then
    trigger=$(sh "$root/followers/manage.sh" latest)
    if ! trigger=$(sh "$root/followers/manage.sh" resolve "$trigger"); then
        printf 'run=true\n'
        exit 0
    fi
    short=$(printf %.12s "$trigger")
    job=$root/followers/jobs/catfood-$short-github-x86_64.tsv
    if [ -e "$job" ] && ! awk -F '\t' '$1=="state" && $2=="accepted" {found=1} END {exit !found}' "$job"; then
        receipt_job=followers/jobs/catfood-$short-github-x86_64.tsv
    fi
fi
candidate_file=$(mktemp)
trap 'rm -f "$candidate_file"' EXIT HUP INT TERM
if ! gh api --method GET "repos/$GITHUB_REPOSITORY/actions/workflows/$WORKFLOW_FILE/runs" \
    -f "branch=$SOURCE_BRANCH" -f per_page=40 \
    --jq '.workflow_runs[] | select(.event == "push" or .event == "pull_request") | [.id, .event, .head_repository.full_name, .head_sha, .status, (.conclusion // "-")] | @tsv' > "$candidate_file"; then
    printf 'run=true\n'
    exit 0
fi
waited=no
while IFS="$(printf '\t')" read -r run_id event repository candidate status conclusion; do
    [ "$run_id" -lt "$GITHUB_RUN_ID" ] || continue
    [ "$repository" = "$SOURCE_REPO" ] || continue
    git -C "$root" merge-base --is-ancestor "$candidate" "$head" 2>/dev/null || continue
    other=$(sh "$root/followers/manage.sh" workbench-source "$candidate") || continue
    [ "$other" = "$source" ] || continue
    # A bounded wait lets the source run finish without starting another
    # workbench on a bookkeeping head. Older run IDs preclude a cycle.
    if [ "$status" != completed ]; then
        [ "$waited" = no ] || continue
        # Observe an actual dispatched validation job. A pending classifier
        # may itself be waiting for this validation; leave it out of the chain.
        running=$(gh api --paginate "repos/$GITHUB_REPOSITORY/actions/runs/$run_id/jobs?per_page=100" \
            --jq '.jobs[] | select(.status != "completed") | .name') || continue
        if ! printf '%s\n' "$running" | grep -Fx -- "$VALIDATION_JOB" >/dev/null; then
            [ "${COMPARE_PUSH:-false}" = true ] && [ "$event" = push ] && [ "$candidate" = "$head" ] || continue
        fi
        waited=yes
        attempt=0
        result=pending
        while [ "$attempt" -lt 60 ]; do
            result=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run_id" --jq '.conclusion // "pending"') || break
            [ "$result" = pending ] || break
            attempt=$((attempt + 1))
            sleep 30
        done
        [ "$result" = success ] || continue
    elif [ "$conclusion" != success ]; then
        continue
    fi
    # A green skipped/inherited gate is not direct evidence. Demand that the
    # workflow's actual validation job completed successfully.
    if ! direct=$(gh api --paginate "repos/$GITHUB_REPOSITORY/actions/runs/$run_id/jobs?per_page=100" \
        --jq '.jobs[] | select(.conclusion == "success") | .name'); then continue; fi
    if ! printf '%s\n' "$direct" | grep -Fx -- "$VALIDATION_JOB" >/dev/null; then continue; fi
    if [ -n "$receipt_job" ]; then
        # A run predating the job, or one which skipped its artifact upload,
        # cannot satisfy the new job. Any changed job definition requires a
        # fresh attempt. The actual source run remains the artifact owner.
        git -C "$root" diff --quiet "$candidate" "$head" -- "$receipt_job" || continue
        artifacts=$(gh api --paginate "repos/$GITHUB_REPOSITORY/actions/runs/$run_id/artifacts?per_page=100" \
            --jq '.artifacts[] | select(.expired == false and .size_in_bytes > 0) | .name') || continue
        printf '%s\n' "$artifacts" | grep -Fx github-x86_64-follower-receipt >/dev/null || continue
    fi
    printf 'run=false\nevidence_run=%s\n' "$run_id"
    printf 'Reusing [%s](%s/actions/runs/%s) for validation source `%s`.\n' \
        "$VALIDATION_JOB" "$GITHUB_SERVER_URL/$GITHUB_REPOSITORY" "$run_id" "$source" >> "$GITHUB_STEP_SUMMARY"
    exit 0
done < "$candidate_file"
printf 'run=true\n'
