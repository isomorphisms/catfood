#!/bin/sh
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
repo=$tmp/repo
git init -q "$repo"
git -C "$repo" config user.name Fixture
git -C "$repo" config user.email fixture@example.invalid
mkdir -p "$repo/ci" "$repo/followers/jobs" "$tmp/bin"
cp "$root/ci/workbench-run.sh" "$repo/ci/"
cp "$root/followers/manage.sh" "$repo/followers/"
git -C "$repo" add .
git -C "$repo" commit -qm product
source=$(git -C "$repo" rev-parse HEAD)
previous=$source
# Match the repeated per-target add/remove pattern of Cat Food issue 98.
for change in add1 add2 remove1 add3 remove2; do
    case $change in
        add*) printf 'fixture\n' > "$repo/followers/jobs/${change#add}.tsv" ;;
        remove*) rm "$repo/followers/jobs/${change#remove}.tsv" ;;
    esac
    git -C "$repo" add followers/jobs
    git -C "$repo" commit -qm "$change"
    [ "$(sh "$repo/followers/manage.sh" workbench-source HEAD)" = "$source" ]
done
cat > "$tmp/bin/gh" <<'EOF_GH'
#!/bin/sh
case "$*" in
    *'/actions/workflows/'*)
        for query do :; done
        jq -n --argjson id "${PRIOR_RUN_ID:-4}" --arg repo "$REPO" --arg head "$CANDIDATE" --arg status "$STATUS" --arg result "$RESULT" \
            '{workflow_runs: [{id:$id, event:"push", head_repository:{full_name:$repo}, head_sha:$head, status:$status, conclusion:$result}]}' |
            jq -r "$query" ;;
    *'/jobs?'*)
        for query do :; done
        # Feed the production jq predicate actual Actions-shaped job/step data.
        printf '%s\n' "$EVIDENCE_JOB" | jq -Rs --arg direct "${DIRECT_STEP:-success}" --arg job "${JOB_RESULT:-success}" \
            '{jobs: (split("\n") | map(select(length > 0) | {name: ., conclusion: $job, steps: [{name:"Record direct validation",conclusion:$direct}]}))}' |
            jq -r "$query" ;;
    *'/artifacts?'*) printf '%s\n' "${AVAILABLE_ARTIFACT:-}" ;;
    *'/actions/runs/4'*) printf '%s\n' 'unexpected scope polling' >> "$POLL_LOG"; exit 9 ;;
    *) exit 9 ;;
esac
EOF_GH
chmod +x "$tmp/bin/gh"
export PATH=$tmp/bin:$PATH GITHUB_REPOSITORY=owner/repo SOURCE_BRANCH=main
export SOURCE_REPO=owner/repo GITHUB_RUN_ID=12 GITHUB_SERVER_URL=https://github.com
export GITHUB_STEP_SUMMARY=$tmp/summary WORKFLOW_FILE=bootstrap.yml VALIDATION_JOB=bootstrap
export REPO=$SOURCE_REPO CANDIDATE=$source STATUS=completed RESULT=success EVIDENCE_JOB=bootstrap PREVIOUS=$previous
plan() {
    sh "$repo/ci/workbench-run.sh" > "$tmp/decision"
    grep -Fx "run=$1" "$tmp/decision" >/dev/null
}
plan false
grep -Fx 'cancel_previous=false' "$tmp/decision" >/dev/null
grep -F "/actions/runs/4" "$tmp/summary" >/dev/null
export POLL_LOG=$tmp/poll-log
STATUS=in_progress JOB_RESULT=null plan true
STATUS=in_progress plan false
DIRECT_STEP=skipped plan true
COMPARE_PUSH=true STATUS=queued EVIDENCE_JOB=scope plan true
test ! -e "$POLL_LOG"
grep -F 'No completed validation' "$tmp/summary" >/dev/null
RESULT=failure JOB_RESULT=failure plan true
# A failure in another job (such as the ledger verifier) leaves direct evidence valid.
RESULT=failure plan false
EVIDENCE_JOB=scope plan true
REPO=foreign/repo plan true
PREVIOUS=0000000000000000000000000000000000000000 plan false

# A product push and its ledger/PR can both request validation before the
# first job has run. Queue admission must execute the expensive payload once
# and retain the first run as the owner of the evidence.
ledger=$(git -C "$repo" rev-parse HEAD)
for mode in ledger_push ledger_pr product_pr; do
    case $mode in
        ledger_push) next=$ledger; compare=false ;;
        ledger_pr) next=$ledger; compare=true ;;
        product_pr) next=$source; compare=true ;;
    esac
    git -C "$repo" checkout -q --detach "$source"
    EVIDENCE_JOB=scope STATUS=queued PREVIOUS= plan true
    grep -Fx 'cancel_previous=false' "$tmp/decision" >/dev/null
    git -C "$repo" checkout -q --detach "$next"
    EVIDENCE_JOB=scope STATUS=queued COMPARE_PUSH=$compare plan true

    executed=$tmp/$mode.executed
    for commit in "$source" "$next"; do
        git -C "$repo" checkout -q --detach "$commit"
        if [ -s "$executed" ]; then
            evidence=bootstrap; status=in_progress; expected=false
        else
            evidence=scope; status=queued; expected=true
        fi
        AFTER_QUEUE=true EVIDENCE_JOB=$evidence STATUS=$status COMPARE_PUSH=$compare plan "$expected"
        if grep -Fx 'run=true' "$tmp/decision" >/dev/null; then
            git -C "$repo" rev-parse HEAD >> "$executed"
        fi
    done
    [ "$(wc -l < "$executed")" -eq 1 ]
    grep -Fx "$source" "$executed" >/dev/null
    grep -Fx "source=$source" "$tmp/decision" >/dev/null
    grep -Fx 'evidence_run=4' "$tmp/decision" >/dev/null
done
git -C "$repo" checkout -q --detach "$ledger"
# Actions need not grant concurrency slots in run-ID order.
AFTER_QUEUE=true PRIOR_RUN_ID=20 PREVIOUS= plan false
AFTER_QUEUE=true PRIOR_RUN_ID=12 PREVIOUS= plan true

# These two jobs actually ran again after a ledger-only update on issue 98.
# A skipped gate is insufficient and a bundle run must still own its bytes.
export VALIDATION_JOB=transferred-checkouts WORKFLOW_FILE=grease-stage-one-fixtures.yml
EVIDENCE_JOB=transferred-checkouts plan false
EVIDENCE_JOB=scope plan true
export VALIDATION_JOB=build WORKFLOW_FILE=android-device-acceptance-bundles.yml
ARTIFACT_PREFIX=android-device-acceptance- EVIDENCE_JOB=build AVAILABLE_ARTIFACT="android-device-acceptance-$source" plan false
ARTIFACT_PREFIX=android-device-acceptance- EVIDENCE_JOB=build AVAILABLE_ARTIFACT=expired-or-missing plan true
REQUIRE_CURRENT_RUN=true EVIDENCE_JOB=build plan true
ARTIFACT_PREFIX=catfood-owned-ick-consumer- ARTIFACT_USES_RUN_ID=true EVIDENCE_JOB=build AVAILABLE_ARTIFACT=catfood-owned-ick-consumer-4 plan false
ARTIFACT_PREFIX=catfood-owned-ick-consumer- ARTIFACT_USES_RUN_ID=true EVIDENCE_JOB=build AVAILABLE_ARTIFACT="catfood-owned-ick-consumer-$source" plan true

# Keep both hosted Python cells. One passing cell does not cover its sibling.
export VALIDATION_JOB='host (3.9)
host (3.12)' WORKFLOW_FILE=sdf-mailbox.yml
EVIDENCE_JOB="$VALIDATION_JOB" plan false
EVIDENCE_JOB='host (3.12)' plan true

for workflow in android-device-acceptance-bundles android-math-glyphs android-profile grease-stage-one-fixtures \
    ib-handoff native-transfer-handoff rhs-owner sdf-mailbox workspace-idric; do
    file="$root/.github/workflows/$workflow.yml"
    grep -Fx '    uses: ./.github/workflows/workbench-scope.yml' "$file" >/dev/null
    grep -Fx "      workflow_file: $workflow.yml" "$file" >/dev/null
    grep -Fx "    if: needs.scope.outputs.run == 'true'" "$file" >/dev/null
    grep -Fx '        uses: ./.github/actions/workbench-decision' "$file" >/dev/null
    grep -Fx '      - name: Record direct validation' "$file" >/dev/null
done
# A new step in the guarded job must share the admission condition. Other
# jobs, particularly the per-head ledger verifier, keep their own conditions.
for file in "$root"/.github/workflows/*.yml; do
    awk -v gate="steps.admission.outputs.run == 'true'" '
        /^  [^ ]/ { if (payload && !guard) exit 1; admission=0; payload=0 }
        /^      - / {
            if (payload && !guard) exit 1
            payload=admission; guard=0
            if ($0 == "      - id: admission") admission=1
        }
        payload && index($0, gate) && $0 ~ /^      (- |  )if: / { guard=1 }
        END { if (payload && !guard) exit 1 }
    ' "$file" || { echo "Unguarded validation step in $file" >&2; exit 1; }
done
export VALIDATION_JOB=bootstrap WORKFLOW_FILE=bootstrap.yml
for path in product-file followers/manage.sh .github/workflows/followers.yml; do
    previous=$(git -C "$repo" rev-parse HEAD)
    mkdir -p "$(dirname "$repo/$path")"
    printf '\n' >> "$repo/$path"
    git -C "$repo" add .
    git -C "$repo" commit -qm product
    PREVIOUS=$previous plan true
    grep -Fx 'cancel_previous=true' "$tmp/decision" >/dev/null
    [ "$(sh "$repo/followers/manage.sh" workbench-source HEAD)" = "$(git -C "$repo" rev-parse HEAD)" ]
done
printf '%s\n' 'PASS workbench scheduling and exact-source evidence reuse'
