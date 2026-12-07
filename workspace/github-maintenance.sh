#!/bin/sh
# Stage zero checks gh and acquires the pinned recipe before invoking Grease.
set -eu
umask 077
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
manifest=$root/workspace/kitchen-transfer.sha256
read -r marker repository revision task < "$manifest"
generator=render-standalone-github-repository-organization-transfer.ysh
workspace=${CATFOOD_ROOT:-$HOME/opt}
case $workspace in /*) ;; *) echo 'CATFOOD_ROOT must be absolute' >&2; exit 2;; esac
packages=$workspace/packages/kitchen-github-transfer
installed=$packages/$revision

fail() { printf '%s\n' "$*" >&2; exit 1; }

case ${1:-} in
    command)
        [ "$#" -eq 4 ] || exit 2
        shift
        for name do
            case $name in ''|[!A-Za-z0-9]*|*[!A-Za-z0-9_.-]*) fail 'Invalid GitHub owner or repository name';; esac
        done
        printf 'gh api --method POST repos/%s/%s/transfer -f new_owner=%s\n' "$1" "$2" "$3"
        exit 0
        ;;
    doctor) [ "$#" -eq 1 ] || exit 2;;
    install) [ "$#" -le 2 ] || exit 2;;
    *) exit 2;;
esac

verify_files() (
    [ -d "$1" ] && [ ! -L "$1" ] || exit 1
    cd "$1" || exit 1
    for file in "$generator" 6.ysh 8.ysh; do
        [ -f "$file" ] && [ ! -L "$file" ] || exit 1
    done
    sha256sum --check --status "$manifest"
)

if [ "$1" = install ] && [ "${PREFIX:-}" = /data/data/com.termux/files/usr ]; then
    sh "$root/android/ensure-transfer-support.sh"
fi

if [ "$1" = doctor ] && [ ! -e "$installed" ] && [ ! -L "$installed" ]; then
    fail 'Kitchen GitHub transfer recipe missing; run ./catfood github-maintenance install'
fi

scratch=$(mktemp -d)
staging=
cleanup() {
    rm -rf "$scratch"
    if [ -n "$staging" ]; then rm -rf "$staging"; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

if [ "$1" = install ] && [ ! -e "$installed" ] && [ ! -L "$installed" ]; then
    mkdir -p "$packages"
    staging=$(mktemp -d "$packages/.install.XXXXXXXX")
    if [ "$#" -eq 2 ]; then
        actual=$(git -C "$2" rev-parse --verify HEAD) || fail 'Cannot identify local Kitchen checkout'
        [ "$actual" = "$revision" ] || fail "Kitchen source revision must be $revision"
    fi
    for file in "$generator" 6.ysh 8.ysh; do
        if [ "$#" -eq 2 ]; then
            cp "$2/$task/$file" "$staging/$file"
        else
            curl --disable --fail --silent --show-error --proto '=https' \
                "https://raw.githubusercontent.com/$repository/$revision/$task/$file" -o "$staging/$file"
        fi
    done
    verify_files "$staging" || fail 'Downloaded Kitchen recipe failed its pinned checksums'
    # Termux coreutils: a concurrent install may already own the destination.
    mv -nT "$staging" "$installed"
fi
verify_files "$installed" || fail "Kitchen GitHub transfer recipe stale or damaged at $installed"
runtime=$workspace/bin/grease
if [ ! -x "$runtime" ]; then
    runtime=$(command -v grease) || fail 'Kitchen recipe installed; Grease runtime missing'
fi

# Render only. These digests bind the argument lines and the complete chosen template.
render_probe() {
    expected=$1
    shift
    "$runtime" "$installed/$generator" example-source example-repo example-destination example-login "$@" \
        > "$scratch/rendered.ysh" || fail 'Kitchen transfer generator failed'
    actual=$(sha256sum "$scratch/rendered.ysh")
    [ "${actual%% *}" = "$expected" ] || fail 'Kitchen transfer generator emitted unexpected program bytes'
    "$runtime" -n "$scratch/rendered.ysh" > /dev/null || fail 'Kitchen generated program failed to parse'
}
render_probe 7bebbf2f960b075e1ee17ba362e96ac5f4c94e6ff33f34db8bd4067bc0bf9665
render_probe a2d4be4ecd45d8baf646c27c85de54f709f845ad9c0150d5842c97a48d53c74c 42 upstream/project
printf 'Kitchen GitHub transfer recipe ready: %s\n' "$installed/$generator"
