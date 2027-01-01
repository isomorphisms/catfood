#!/bin/sh
# Stage zero for an explicitly selected Linux x86_64 workspace task.
set -eu
blocked() { printf 'BLOCKED\t%s\n' "$*" >&2; exit 1; }
require() { command -v "$1" >/dev/null 2>&1 || blocked "missing stage-zero command: $1"; }
case ${1:-} in
    doctor) [ "$#" -eq 2 ] || blocked 'usage: workspace-idric doctor ABSOLUTE_WORKSPACE' ;;
    install) [ "$#" -eq 2 ] || [ "$#" -eq 3 ] || blocked 'usage: workspace-idric install ABSOLUTE_WORKSPACE [ARCHIVE]' ;;
    run) [ "$#" -ge 3 ] || blocked 'usage: workspace-idric run ABSOLUTE_WORKSPACE EXECUTABLE [ARG ...]' ;;
    *) blocked 'expected workspace-idric doctor, install or run' ;;
esac
operation=$1
workspace=$2
case "$workspace" in /*) ;; *) blocked 'workspace path must be absolute' ;; esac
[ -d "$workspace" ] || blocked 'select an existing workspace directory'
workspace=$(CDPATH='' cd -- "$workspace" && pwd -P)
for cmd in uname env sha256sum find sort dirname; do require "$cmd"; done
os=$(uname -s); arch=$(uname -m)
[ "$os/$arch" = Linux/x86_64 ] || blocked "incompatible host $os/$arch"
case "${CATFOOD_TARGET:-}:${TERMUX_VERSION:-}:${PREFIX:-}" in
    phone:*|c67:*|tablet:*|termux:*|*:?*:*|*:*:/data/data/com.termux/*)
        blocked 'Android is a runtime consumer' ;;
esac
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
{
    IFS= read -r header
    IFS="$(printf '\t')" read -r schema compiler run artifact zip_sha archive_sha manifest_sha layout_sha
} < "$here/idric-linux-x86_64.tsv"
[ "$schema" = catfood-workspace-idric-v1 ] || blocked 'unknown Idriç material contract'
bundle=idric-linux-x86_64-$compiler
package=$workspace/$bundle
verify_hash() {
    sum=$(sha256sum < "$1") || blocked "cannot digest $1"
    [ "${sum%% *}" = "$2" ] || blocked "digest mismatch: $1"
}
verify_package() (
    [ -d "$1" ] && [ ! -L "$1" ] || blocked "expected package directory at $1"
    cd -- "$1"
    # Check all names, modes, node types, and link targets before following any links.
    layout=$(LC_ALL=C find . -printf '%P\t%y\t%m\t%l\0' | LC_ALL=C sort -z | sha256sum)
    [ "${layout%% *}" = "$layout_sha" ] || blocked "installed layout mismatch: $1"
    verify_hash payload.sha256 "$manifest_sha"
    sha256sum --status -c payload.sha256 || blocked "installed payload mismatch: $1"
    # Strip inherited workbench/compiler settings, including loader and Scheme paths.
    absolute=$(pwd -P)
    scheme=$(printf '(display (+ 20 22))(newline)\n' | env -i PATH=/usr/bin:/bin "$absolute/bin/idric-env" "$absolute/bin/scheme" -q) || blocked 'bundled Chez failed'
    [ "$scheme" = 42 ] || blocked 'bundled Chez computed the wrong result'
    identity=$(env -i PATH=/usr/bin:/bin "$absolute/bin/idric" --version) || blocked 'bundled Idriç failed'
    [ "$identity" = 'Idris 2, version 0.8.0-94dfd99bd' ] || blocked "wrong compiler identity: $identity"
)
if [ -e "$package" ] || [ -L "$package" ]; then
    # On reuse, validate an explicitly selected archive as well as the installation.
    # The third argument of run is a consumer executable.
    if [ "$operation" = install ] && [ "$#" = 3 ]; then
        [ -f "$3" ] || blocked "supplied archive missing: $3"
        verify_hash "$3" "$archive_sha"
    fi
    verify_package "$package" || exit 1
elif [ "$operation" != install ]; then
    printf 'MISSING\t%s\n' "$package"; exit 1
else
    for cmd in tar mktemp mv rm; do require "$cmd"; done
    stage=$(mktemp -d "$workspace/.catfood-idric.XXXXXXXX") || blocked 'workspace is not writable'
    trap 'rm -rf -- "$stage"' EXIT
    trap 'exit 1' HUP INT TERM
    if [ "$#" = 3 ]; then
        archive=$3
        [ -f "$archive" ] || blocked "supplied archive missing: $archive"
        # Copy once into the private staging directory so the verified bytes are extracted.
        require cp
        cp -- "$archive" "$stage/bundle.tar.gz" || blocked 'cannot stage archive'
    else
        require gh; require unzip
        gh api "/repos/isomorphisms/catfood/actions/artifacts/$artifact/zip" > "$stage/bundle.zip" || blocked "cannot fetch artifact $artifact (network, authorization or retention)"
        verify_hash "$stage/bundle.zip" "$zip_sha"
        unzip -p "$stage/bundle.zip" "$bundle.tar.gz" > "$stage/bundle.tar.gz" || blocked 'archive missing from ZIP'
    fi
    verify_hash "$stage/bundle.tar.gz" "$archive_sha"
    tar -xzpf "$stage/bundle.tar.gz" --no-same-owner -C "$stage" || blocked 'archive extraction failed'
    verify_package "$stage/$bundle" || exit 1
    # The no-clobber rename leaves any concurrent publisher or unowned path in place.
    mv -nT -- "$stage/$bundle" "$package" || blocked 'cannot place package in workspace'
    if [ -e "$stage/$bundle" ]; then verify_package "$package" || exit 1; fi
fi
if [ "$operation" = run ]; then
    require realpath
    launcher=$(realpath -e -- "$3") || blocked "missing Idriç executable: $3"
    app=${launcher}_app
    program=$app/${launcher##*/}.so
    [ -f "$launcher" ] && [ -x "$launcher" ] && [ -f "$program" ] ||
        blocked "expected a compiled Idriç Chez executable: $3"
    shift 3
    # Idriç embeds the build-time Chez path in the compiled program's shebang.
    # Chez --program also accepts these bytes after installation or relocation.
    exec "$package/bin/idric-env" /bin/sh -c '
        app=$1; program=$2; shift 2
        LD_LIBRARY_PATH=$app:$LD_LIBRARY_PATH
        IDRIS2_INC_SRC=$app
        export LD_LIBRARY_PATH IDRIS2_INC_SRC
        exec "$CHEZ" --program "$program" "$@"
    ' idric-run "$app" "$program" "$@"
fi
printf 'READY\tIdric@%s\t%s/bin/idric\t%s/%s\trun=%s\tartifact=%s\tsha256=%s\n' "$compiler" "$package" "$os" "$arch" "$run" "$artifact" "$archive_sha"
