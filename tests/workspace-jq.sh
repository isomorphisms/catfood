#!/bin/sh
# The caller may supply the exact pinned file for an offline consumer run.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
case $# in 0) asset= ;; 1) asset=$(realpath "$1") ;; *) exit 2 ;; esac
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
workspace="$tmp/fresh workspace"
mkdir -p "$tmp/home" "$workspace" "$tmp/bin"
for cmd in sh dirname uname awk sha256sum mktemp mkdir rm chmod ln mv grep cp; do
    ln -s "$(command -v "$cmd")" "$tmp/bin/$cmd"
done
task() { env -i PATH="$tmp/bin" HOME="$tmp/home" "$root/catfood" workspace-jq "$@"; }
reject() {
    reason=$1; shift
    if "$@" > "$tmp/out" 2> "$tmp/err"; then echo "unexpected success: $reason" >&2; exit 1; fi
    grep -F "$reason" "$tmp/out" "$tmp/err" >/dev/null || { cat "$tmp/out" "$tmp/err" >&2; exit 1; }
}
reject MISSING task doctor "$workspace"
reject 'missing stage-zero command: curl' task install "$workspace"
printf '%s\n' '#!/bin/sh' 'echo denied >&2' 'exit 1' > "$tmp/bin/curl"
chmod +x "$tmp/bin/curl"
reject 'could not acquire and verify' task install "$workspace"
grep -F denied "$tmp/err" >/dev/null
printf '%s\n' 'wrong file' > "$tmp/corrupt"
reject 'digest mismatch' task install "$workspace" "$tmp/corrupt"
reject 'incompatible host' env -i PATH="$tmp/bin" HOME="$tmp/home" CATFOOD_TARGET=c67 "$root/catfood" workspace-jq install "$workspace" "$tmp/corrupt"
[ -z "$(ls -A "$workspace")" ] && [ -z "$(ls -A "$tmp/home")" ]
rm "$tmp/bin/curl"
if [ -n "$asset" ]; then
    task install "$workspace" "$asset" > "$tmp/first"
else
    ln -s "$(command -v curl)" "$tmp/bin/curl"
    # Preserve the test process's configured transport for the real release request.
    env PATH="$tmp/bin" HOME="$tmp/home" "$root/catfood" workspace-jq install "$workspace" > "$tmp/first"
    rm "$tmp/bin/curl"
fi
jq=$(awk -F '\t' '$1 == "READY" {print $3}' "$tmp/first")
[ -x "$jq" ]
identity=$(stat -c '%d:%i' "$jq")
# A hostile ambient command cannot satisfy the selected task or its doctor.
printf '%s\n' '#!/bin/sh' 'exit 96' > "$tmp/bin/jq"; chmod +x "$tmp/bin/jq"
task install "$workspace" > "$tmp/reuse"
task doctor "$workspace" > "$tmp/doctor"
cmp "$tmp/first" "$tmp/reuse" && cmp "$tmp/first" "$tmp/doctor"
[ "$(stat -c '%d:%i' "$jq")" = "$identity" ]
[ "$(printf '%s' '{"jobs":[{"id":17,"conclusion":"failure"},{"id":20,"conclusion":"success"}]}' | "$jq" -r '.jobs[] | select(.conclusion == "failure") | .id')" = 17 ]
[ "$(find "$workspace" -type f | wc -l)" -eq 2 ]
[ -z "$(ls -A "$tmp/home")" ]
dir=$(dirname "$jq")
mv "$dir/receipt.tsv" "$tmp/receipt"
printf 'schema\tforged\n' > "$dir/receipt.tsv"
reject 'receipt disagrees' task doctor "$workspace"
mv "$tmp/receipt" "$dir/receipt.tsv"
printf 'changed user file' > "$jq"
reject 'digest mismatch' task install "$workspace"
[ "$(cat "$jq")" = 'changed user file' ]
mv "$dir" "$tmp/user-package"
ln -s "$tmp/user-package" "$dir"
reject 'expected a package directory' task doctor "$workspace"
[ -L "$dir" ]
printf '%s\n' 'Pinned workspace jq acquisition, receipt, JSON behavior and refusal checks passed'
