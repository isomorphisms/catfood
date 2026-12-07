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
    *'/actions/workflows/'*) printf '%s\t%s\t%s\t%s\t%s\t%s\n' 4 push "$REPO" "$CANDIDATE" "$STATUS" "$RESULT" ;;
    *'/jobs?'*) printf '%s\n' "$EVIDENCE_JOB" ;;
    *'/actions/runs/4'*) printf '%s\n' "$RESULT" ;;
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
STATUS=in_progress plan false
RESULT=failure plan true
EVIDENCE_JOB=scope plan true
REPO=foreign/repo plan true
PREVIOUS=0000000000000000000000000000000000000000 plan true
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
