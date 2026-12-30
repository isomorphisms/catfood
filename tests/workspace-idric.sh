#!/bin/sh
# No argument exercises offline refusal cases. A pinned archive also tests installation.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
case $# in
    0) archive= ;;
    1) [ -f "$1" ] || { echo 'archive missing' >&2; exit 2; }; archive=$(realpath "$1") ;;
    *) echo 'usage: tests/workspace-idric.sh [PINNED_ARCHIVE]' >&2; exit 2 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
workspace="$tmp/work space"
mkdir "$workspace" "$tmp/bin"
reject() {
    reason=$1; shift
    if "$@" >"$tmp/stdout" 2>"$tmp/stderr"; then echo "unexpected success: $reason" >&2; exit 1; fi
    grep -F "$reason" "$tmp/stdout" "$tmp/stderr" >/dev/null || { cat "$tmp/stderr" >&2; exit 1; }
}
reject MISSING "$root/catfood" workspace-idric doctor "$workspace"
printf '%s\n' 'corrupt archive' > "$tmp/bad.tar.gz"
reject 'digest mismatch' "$root/catfood" workspace-idric install "$workspace" "$tmp/bad.tar.gz"
# No outbound request. The downloader exits unsuccessfully, and no package is exposed.
printf '%s\n' '#!/bin/sh' 'exit 1' > "$tmp/bin/gh"
printf '%s\n' '#!/bin/sh' 'exit 99' > "$tmp/bin/scheme"
chmod +x "$tmp/bin/gh" "$tmp/bin/scheme"
export PATH="$tmp/bin:$PATH"
reject 'cannot fetch artifact' "$root/catfood" workspace-idric install "$workspace"
reject 'Android is a runtime consumer' env CATFOOD_TARGET=c67 "$root/catfood" workspace-idric install "$workspace" "$tmp/bad.tar.gz"
[ -z "$(ls -A "$workspace")" ]
revision=$(awk -F '\t' 'NR == 2 {print $2}' "$root/workspace/idric-linux-x86_64.tsv")
mkdir "$tmp/user-files"
ln -s "$tmp/user-files" "$workspace/idric-linux-x86_64-$revision"
reject 'expected package directory' "$root/catfood" workspace-idric install "$workspace"
[ -L "$workspace/idric-linux-x86_64-$revision" ] && [ -z "$(ls -A "$tmp/user-files")" ]
rm "$workspace/idric-linux-x86_64-$revision"
if [ -z "$archive" ]; then
    printf '%s\n' 'Offline workspace refusal and preservation checks passed'
    exit 0
fi
"$root/catfood" workspace-idric install "$workspace" "$archive" > "$tmp/receipt"
compiler=$(awk -F '\t' '$1 == "READY" {print $3}' "$tmp/receipt")
[ -x "$compiler" ]
package=$(dirname "$(dirname "$compiler")")
identity=$(stat -c '%d:%i' "$compiler")
reject 'digest mismatch' "$root/catfood" workspace-idric install "$workspace" "$tmp/bad.tar.gz"
reject 'supplied archive missing' "$root/catfood" workspace-idric install "$workspace" "$tmp/absent.tar.gz"
"$root/catfood" workspace-idric install "$workspace" "$archive" | cmp "$tmp/receipt" -
"$root/catfood" workspace-idric install "$workspace" > "$tmp/second"
cmp "$tmp/receipt" "$tmp/second"
[ "$(stat -c '%d:%i' "$compiler")" = "$identity" ]
# Typecheck a real source in a distinct consumer directory without modifying installed material.
mkdir "$tmp/consumer"
printf '%s\n' 'module Main' 'answer : Nat' 'answer = 6 * 7' 'main : IO ()' 'main = printLn answer' > "$tmp/consumer/Main.idr"
(cd "$tmp/consumer" && "$compiler" --check Main.idr)
"$root/catfood" workspace-idric doctor "$workspace" | cmp "$tmp/receipt" -
printf 'unexpected data' > "$package/unowned"
reject 'installed layout mismatch' "$root/catfood" workspace-idric install "$workspace" "$archive"
[ "$(cat "$package/unowned")" = 'unexpected data' ]; rm "$package/unowned"
printf '\n# corrupt bytes\n' >> "$compiler"
reject 'installed payload mismatch' "$root/catfood" workspace-idric doctor "$workspace"
printf '%s\n' 'Workspace Idriç and Chez provisioning, reuse and refusal cases passed'
