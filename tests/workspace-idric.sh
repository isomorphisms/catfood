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
reject MISSING "$root/catfood" workspace-idric run "$workspace" missing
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
# Compile and launch consumer-owned code under the exact pinned Chez runtime.
consumer="$tmp/consumer space"
mkdir "$consumer"
cat > "$consumer/Main.idr" <<'EOF'
module Main
import System
main : IO ()
main = do
  args <- getArgs
  case args of
    [_, "with space", ""] => printLn (6 * 7)
    _ => exitFailure
EOF
(cd "$consumer" && "$compiler" -o answer Main.idr)
result=$("$root/catfood" workspace-idric run "$workspace" "$consumer/build/exec/answer" 'with space' '')
[ "$result" = 42 ]
# With no program arguments there are three operands, just as for an explicit install.
# A consumer failure must reach the program, not the archive digest checker.
if "$root/catfood" workspace-idric run "$workspace" "$consumer/build/exec/answer" 2>"$tmp/run-error"; then
    echo 'consumer failure was masked' >&2; exit 1
fi
if grep -F 'BLOCKED' "$tmp/run-error"; then exit 1; fi
reject 'expected a compiled Idriç Chez executable' "$root/catfood" workspace-idric run "$workspace" "$consumer/Main.idr"
"$root/catfood" workspace-idric doctor "$workspace" | cmp "$tmp/receipt" -
mv "$workspace" "$tmp/relocated work space"
mv "$consumer" "$tmp/relocated consumer"
workspace="$tmp/relocated work space"
compiler=$("$root/catfood" workspace-idric doctor "$workspace" | cut -f3)
package=$(dirname "$(dirname "$compiler")")
result=$("$root/catfood" workspace-idric run "$workspace" "$tmp/relocated consumer/build/exec/answer" 'with space' '')
[ "$result" = 42 ]
[ "$(stat -c '%d:%i' "$compiler")" = "$identity" ]
printf 'unexpected data' > "$package/unowned"
reject 'installed layout mismatch' "$root/catfood" workspace-idric install "$workspace" "$archive"
[ "$(cat "$package/unowned")" = 'unexpected data' ]; rm "$package/unowned"
printf '\n# corrupt bytes\n' >> "$compiler"
reject 'installed payload mismatch' "$root/catfood" workspace-idric doctor "$workspace"
reject 'installed payload mismatch' "$root/catfood" workspace-idric run "$workspace" "$tmp/relocated consumer/build/exec/answer"
printf '%s\n' 'Workspace Idriç and Chez provisioning, execution, relocation, reuse and refusal cases passed'
