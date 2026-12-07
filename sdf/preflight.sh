#!/bin/sh
# Read-only observation of the actual SDF login node. No package acquisition.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$root/android/target.sh"

mode=${1:-build}
case "$#:$mode" in 0:build|1:build|1:mailbox|2:mailbox) ;; *)
    printf '%s\n' 'usage: sdf/preflight.sh [build | mailbox [ABSOLUTE_SPOOL]]' >&2
    exit 2 ;;
esac
catfood_verify_sdf_target || exit $?
source_root=${CATFOOD_ROOT:-$HOME/code}
runtime_root=${CATFOOD_SDF_RUNTIME_ROOT:-$HOME/opt}
printf 'schema\tcatfood-sdf-preflight-v1\n'
printf 'host\t%s\n' "$(hostname 2>/dev/null || printf unknown)"
printf 'os\t%s\n' "$(uname -s)"
printf 'release\t%s\n' "$(uname -r)"
printf 'machine\t%s\n' "$(uname -m)"
printf 'source_root\t%s\n' "$source_root"
printf 'runtime_root\t%s\n' "$runtime_root"
printf 'user_id\t%s\n' "$(id -u)"

for name in git cc gmake make tar curl wget sha256sum sha256 shasum \
    grease greasecpp scheme lua luac jq mlr R Rscript; do
    if path=$(command -v "$name" 2>/dev/null); then
        printf 'command:%s\tPRESENT\t%s\n' "$name" "$path"
    else
        printf 'command:%s\tMISSING\n' "$name"
    fi
done
for path in "$HOME" "$source_root" "$runtime_root" \
    "$runtime_root/bin" "$runtime_root/downloads" "$runtime_root/packages" "$runtime_root/receipts" \
    "$HOME/opt/mbox" "$HOME/Mail" "$HOME/mail"; do
    if [ -d "$path" ]; then
        printf 'directory\tPRESENT\t%s\n' "$path"
    else
        printf 'directory\tMISSING\t%s\n' "$path"
    fi
done
selected=
for name in python3 python python3.9 python3.10 python3.11 python3.12 python3.13 python3.14 python3.15; do
    if ! path=$(command -v "$name" 2>/dev/null); then
        printf 'command:%s\tMISSING\n' "$name"
        continue
    fi
    printf 'command:%s\tPRESENT\t%s\n' "$name" "$path"
    # Ignore PYTHON* overrides and site customizations and suppress bytecode writes.
    # Prove the running interpreter can execute the syntax needed by Python 3.9.
    if version=$("$path" -E -S -B -c 'import sys
assert sys.version_info >= (3, 9) and list[int].__args__ == (int,)
print("%d.%d.%d" % sys.version_info[:3])' </dev/null 2>/dev/null); then
        if printf '%s\n' "$version" | awk -F. '
          NR != 1 || $0 !~ /^[0-9]+\.[0-9]+\.[0-9]+$/ || $1 < 3 || ($1 == 3 && $2 < 9) { bad=1 }
          END { exit (NR != 1 || bad) }'; then
            case "$path" in /*)
                printf 'version:%s\t%s\n' "$name" "$version"
                if [ -z "$selected" ]; then selected=$path; fi
                continue ;;
            esac
        fi
    fi
    printf 'version:%s\tINCOMPATIBLE_OR_UNVERIFIED\n' "$name"
done
if [ "$mode" = mailbox ]; then
    [ -n "$selected" ] || {
        printf '%s\n' 'mailbox: BLOCKED (working Python 3.9+ required)' >&2
        exit 1
    }
    printf 'mailbox_python\t%s\n' "$selected"
    account=$(id -un)
    spool=${2:-/var/mail/$account}
    case "$spool" in /*) ;; *) printf '%s\n' 'mailbox spool must be absolute' >&2; exit 2 ;; esac
    if [ ! -f "$spool" ] || [ ! -r "$spool" ]; then
        printf 'mailbox: BLOCKED (spool absent or unreadable: %s)\n' "$spool" >&2
        exit 1
    fi
    printf 'readable_spool\t%s\n' "$spool"
    exit 0
fi

# Checking preconditions changes no installed program or personal file.
failed=0
for name in git cc gmake tar; do
    if ! command -v "$name" >/dev/null 2>&1; then
        printf 'required:%s\tBLOCKED\n' "$name" >&2
        failed=1
    fi
done
if ! command -v curl >/dev/null 2>&1 && \
   ! command -v wget >/dev/null 2>&1; then
    printf 'required:download\tBLOCKED (curl or wget required)\n' >&2
    failed=1
fi
if ! command -v sha256sum >/dev/null 2>&1 && \
   ! command -v sha256 >/dev/null 2>&1 && \
   ! command -v shasum >/dev/null 2>&1; then
    printf 'required:sha256\tBLOCKED (digest verification unavailable)\n' >&2
    failed=1
fi
if [ "$failed" -ne 0 ]; then
    printf '%s\n' 'SDF build preflight blocked; nothing was changed' >&2
    exit 1
fi
printf '%s\n' 'SDF build preflight passed; this does not prove any tool installed'
