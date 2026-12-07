#!/bin/sh
# Stage zero for the checked SDF mailbox probe. Read metadata only.
set -eu
case $#:${1:-} in 1:mailbox|2:mailbox) ;; *)
    printf '%s\n' 'usage: sdf/preflight.sh mailbox [ABSOLUTE_SPOOL]' >&2; exit 2 ;;
esac
system=$(uname -s)
[ "$system" = NetBSD ] || { printf 'mailbox preflight requires NetBSD; found %s\n' "$system" >&2; exit 2; }
source_root=${CATFOOD_ROOT:-$HOME/code}
runtime_root=${CATFOOD_SDF_RUNTIME_ROOT:-$HOME/opt}
printf 'schema\tcatfood-sdf-preflight-v1\n'
printf 'host\t%s\n' "$(hostname 2>/dev/null || printf unknown)"
printf 'os\t%s\n' "$system"
printf 'release\t%s\n' "$(uname -r)"
printf 'machine\t%s\n' "$(uname -m)"
printf 'source_root\t%s\n' "$source_root"
printf 'runtime_root\t%s\n' "$runtime_root"
printf 'user_id\t%s\n' "$(id -u)"

for name in git grease greased greasecpp oils-for-unix ithon; do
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
print("catfood-python %d.%d.%d" % sys.version_info[:3])' </dev/null 2>/dev/null); then
        case $version in 'catfood-python '*) version=${version#catfood-python } ;; *) version= ;; esac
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
