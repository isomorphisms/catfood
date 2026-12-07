#!/bin/sh
# Stage zero for a task that needs jq before other managed programs can run.
set -eu
blocked() { printf 'BLOCKED\t%s\n' "$*" >&2; exit 1; }
require() { command -v "$1" >/dev/null 2>&1 || blocked "missing stage-zero command: $1"; }
case $#:${1:-} in 2:doctor|2:install|3:install) ;; *) blocked 'usage: workspace-jq doctor|install ABSOLUTE_WORKSPACE [PINNED_JQ_FILE]' ;; esac
case "$2" in /*) ;; *) blocked 'workspace path must be absolute' ;; esac
[ -d "$2" ] || blocked 'select an existing workspace directory'
workspace=$(CDPATH='' cd -- "$2" && pwd -P)
for cmd in dirname uname awk sha256sum; do require "$cmd"; done
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
. "$root/android/target.sh"
. "$root/android/runtime-support.sh"
platform=$(catfood_runtime_platform) || blocked 'incompatible host for the workspace jq task'
case "$platform" in linux-*) ;; *) blocked 'workspace jq requires a Linux build host' ;; esac
row=$(awk -F '\t' -v platform="$platform" '
    $1 == "jq" && $4 == platform {row=$0; count++}
    END {if (count != 1) exit 1; print row}
' "$root/runtime-binaries.tsv") || blocked "no unique jq package for $platform"
IFS="$(printf '\t')" read -r tool source version lane mode url digest entry probe expected <<ROW
$row
ROW
[ "$source:$mode:$entry" = 'jqlang/jq:file:-' ] || blocked "unsupported jq material on $platform"
package=$workspace/jq-$version-$platform
hash() {
    sum=$(sha256sum < "$1") || blocked "unreadable material: $1"
    [ "${sum%% *}" = "$digest" ] || blocked "digest mismatch: $1"
}
check() (
    dir=$1
    [ -d "$dir" ] && [ ! -L "$dir" ] || blocked "expected a package directory: $dir"
    [ -f "$dir/jq" ] && [ ! -L "$dir/jq" ] && [ -x "$dir/jq" ] || blocked 'missing or unsafe jq executable'
    [ -f "$dir/receipt.tsv" ] && [ ! -L "$dir/receipt.tsv" ] || blocked 'missing jq install receipt'
    hash "$dir/jq"
    awk -F '\t' -v src="$source" -v ver="$version" -v platform="$platform" -v url="$url" -v digest="$digest" '
        NF != 2 || seen[$1]++ {bad=1}
        {v[$1]=$2}
        END {
            exit (bad || v["schema"] != "catfood-runtime-binary-v1" || v["command"] != "jq" ||
                v["source"] != src || v["version"] != ver || v["platform"] != platform ||
                v["url"] != url || v["sha256"] != digest || v["installation_result"] != "PASS" ||
                v["runtime_probe_result"] != "PASS")
        }' "$dir/receipt.tsv" || blocked 'jq receipt disagrees with the runtime manifest'
    result=$("$dir/jq" --version) || blocked 'jq version execution failed'
    [ "$result" = "jq-$version" ] || blocked "wrong jq version: $result"
    result=$(printf '%s\n' '{"artifacts":[{"id":11,"expired":true},{"id":19,"expired":false}]}' | "$dir/jq" -cer '[.artifacts[] | select(.expired == false) | .id]') || blocked 'jq artifact selection failed'
    [ "$result" = '[19]' ] || blocked "incorrect jq artifact selection: $result"
)
if [ -e "$package" ] || [ -L "$package" ]; then
    check "$package" || exit 1
elif [ "$1" = doctor ]; then
    printf 'MISSING\t%s/jq\n' "$package"; exit 1
else
    for cmd in mktemp mkdir rm chmod ln mv grep cp; do require "$cmd"; done
    if [ "$#" = 2 ]; then require curl; fi
    stage=$(mktemp -d "$workspace/.catfood-jq.XXXXXXXX") || blocked 'workspace is not writable'
    trap 'rm -rf -- "$stage"' EXIT
    trap 'exit 1' HUP INT TERM
    printf '%s\n' "$row" > "$stage/manifest.tsv"
    if [ "$#" = 3 ]; then
        [ -f "$3" ] || blocked "supplied jq file missing: $3"
        mkdir -p "$stage/cache/runtime-binaries"
        cached=$stage/cache/runtime-binaries/jq-$version-$platform-$digest
        cp -- "$3" "$cached" || blocked 'cannot stage supplied jq'
        hash "$cached"
    fi
    CATFOOD_ROOT="$stage/feed" CATFOOD_CACHE="$stage/cache" CATFOOD_NO_PACKAGES=1 \
        CATFOOD_BINARY_MANIFEST="$stage/manifest.tsv" \
        sh "$root/install-binaries.sh" >&2 || blocked "could not acquire and verify $source $version for $platform"
    mkdir "$stage/package"
    mv "$stage/feed/packages/runtime-binaries/jq/$version/$platform/jq" "$stage/package/jq"
    mv "$stage/feed/receipts/runtime-binary-$platform-jq.tsv" "$stage/package/receipt.tsv"
    check "$stage/package" || exit 1
    mv -nT -- "$stage/package" "$package" || blocked 'cannot publish the verified workspace package'
    if [ -d "$stage/package" ]; then check "$package" || exit 1; fi
fi
printf 'READY\t%s@%s\t%s/jq\t%s\tsha256=%s\n' "$source" "$version" "$package" "$platform" "$digest"
