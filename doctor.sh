#!/bin/sh
set -eu

catfood_locale=${CATFOOD_LOCALE:-C.UTF-8}
LANG=$catfood_locale
LC_ALL=$catfood_locale
export LANG LC_ALL

root=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
. "$root/ci/repositories.sh"
workspace=${CATFOOD_ROOT:-/opt}
manifest=${CATFOOD_MANIFEST:-$root/tools.tsv}
failures=0

if [ -n "${CATFOOD_PREFIX:-}" ]; then
    prefix=$CATFOOD_PREFIX
elif [ "$(id -u)" -eq 0 ]; then
    prefix=/usr/local
else
    prefix=$HOME/.local
fi

PATH=$prefix/bin:$workspace/bin:$PATH
export PATH

CATFOOD_MANIFEST=$manifest sh "$root/check-manifest.sh"

check_command() {
    if command -v "$1" >/dev/null 2>&1; then
        printf '%-22s ok\n' "$1"
    else
        printf '%-22s missing\n' "$1" >&2
        failures=1
    fi
}

check_stable() {
    name=$1
    if [ -x "$workspace/bin/$name" ]; then
        printf '%-22s stable\n' "$name"
    else
        printf '%-22s missing stable command\n' "$name" >&2
        failures=1
    fi
}

check_smoke_output() {
    probe_name=$1 probe_expected=$2
    shift 2
    if probe_output=$("$workspace/bin/$probe_name" "$@" 2>/dev/null); then
        [ "$probe_output" = "$probe_expected" ] && return 0
        printf '%-22s runtime smoke returned unexpected output\n' "$probe_name" >&2
    else
        printf '%-22s runtime smoke command exited %s\n' "$probe_name" "$?" >&2
    fi
    return 1
}

for command_name in git curl jq lua luac R Rscript grease edric idris2 fieldmouse icu ib-smoke ithon osh ysh az abe fdroid-deploy fdroid-check-deployed catfood-update catfood-doctor catfood-import-config; do
    check_command "$command_name"
done

for stable_name in lua luac R Rscript grease edric idris2 fieldmouse icu ib-smoke ithon osh ysh az abe fdroid-deploy fdroid-check-deployed catfood-update catfood-doctor catfood-import-config; do
    check_stable "$stable_name"
done

# Acquisition/command availability is distinct from native helper qualification.
if awk '$1 == "cloud-storage-api" { found=1 } END { exit !found }' "$manifest"; then
    for cloud_name in google-drive-api google-drive-auth google-drive-files google-drive-download google-drive-zip-inventory google-drive-copy-tree google-drive-unzip sdf-mailbox-stream-upload; do
        check_command "$cloud_name"
        check_stable "$cloud_name"
        if [ -x "$workspace/bin/$cloud_name" ] && ! "$workspace/bin/$cloud_name" --help >/dev/null 2>&1; then
            printf '%-22s declared Grease/source help smoke failed\n' "$cloud_name" >&2
            failures=1
        fi
    done
    for cloud_helper in google-oauth-loopback google-drive-download-state google-drive-upload-state zip-central-directory; do
        if [ ! -x "$workspace/cloud-storage-api/commands/$cloud_helper" ]; then
            printf '%-22s qualified helper delivery missing\n' "$cloud_helper" >&2
            failures=1
        fi
    done
fi

if [ -x "$workspace/bin/osh" ] && ! "$workspace/bin/osh" -c 'echo' >/dev/null 2>&1; then
    printf '%-22s stable command not runnable\n' osh >&2
    failures=1
fi
if [ -x "$workspace/bin/ysh" ] && ! "$workspace/bin/ysh" -c 'echo' >/dev/null 2>&1; then
    printf '%-22s stable command not runnable\n' ysh >&2
    failures=1
fi
if [ -x "$workspace/bin/lua" ] &&
    ! check_smoke_output lua catfood-lua=42 -e 'local x=6*7; io.write("catfood-lua=" .. x)'
then
    failures=1
fi
if [ -x "$workspace/bin/luac" ] && ! "$workspace/bin/luac" -v >/dev/null 2>&1; then
    printf '%-22s compiler command not runnable\n' luac >&2
    failures=1
fi
if [ -x "$workspace/bin/grease" ] &&
    ! check_smoke_output grease grease=42 -c 'var answer = 6 * 7; write -- "grease=$answer"'
then
    failures=1
fi
if [ -x "$workspace/bin/idris2" ] && ! "$workspace/bin/idris2" --version >/dev/null 2>&1; then
    printf '%-22s stable command not runnable\n' idris2 >&2
    failures=1
fi
if [ -x "$workspace/bin/fieldmouse" ] &&
    ! check_smoke_output fieldmouse catfood-fieldmouse -e 'console.log("catfood-fieldmouse");'
then
    failures=1
fi
if [ -x "$workspace/bin/ithon" ] && ! "$workspace/bin/ithon" -c 'x ← 42; assert x == 42' >/dev/null 2>&1; then
    printf '%-22s arrow syntax smoke failed\n' ithon >&2
    failures=1
fi
# Amazon.jobs is a built host consumer of Idriç, not part of the compiler.
# A missing executable remains NOT_BUILT; never call an unverified link ready.
if [ -x "$workspace/bin/amazon-jobs" ]; then
    if ! "$workspace/bin/amazon-jobs" --self-test >/dev/null 2>&1; then
        printf '%-22s offline acceptance failed\n' amazon-jobs >&2
        failures=1
    else
        printf '%-22s offline fixture passed (live not checked)\n' amazon-jobs
    fi
elif [ "${CATFOOD_REQUIRE_AMAZON_JOBS:-0}" = 1 ]; then
    printf '%-22s required executable is not built\n' amazon-jobs >&2
    failures=1
else
    printf '%-22s NOT_BUILT (Idriç/contrib acceptance pending)\n' amazon-jobs
fi

if [ -x "$workspace/bin/ib-smoke" ] && ! "$workspace/bin/ib-smoke" >/dev/null 2>&1; then
    printf '%-22s executable smoke failed\n' ib-smoke >&2
    failures=1
fi
# Optional until a source-pinned Kitchen build and package exist.
# An absent command is never described as installed or accepted.
if [ -x "$workspace/bin/nhtsa-vin" ]; then
    if check_smoke_output nhtsa-vin 'nhtsa-vin 0.1.0' --version; then
        printf '%-22s executable present; live/Android acceptance unverified\n' nhtsa-vin
    else
        failures=1
    fi
else
    printf '%-22s NOT_BUILT (Idriç CLI source inventory only)\n' nhtsa-vin
fi
if [ -x "$workspace/bin/fdroid-deploy" ] && ! "$workspace/bin/fdroid-deploy" --help >/dev/null 2>&1; then
    printf '%-22s help smoke failed\n' fdroid-deploy >&2
    failures=1
fi
if [ -x "$workspace/bin/fdroid-check-deployed" ] && ! "$workspace/bin/fdroid-check-deployed" --help >/dev/null 2>&1; then
    printf '%-22s help smoke failed\n' fdroid-check-deployed >&2
    failures=1
fi
if [ -x "$workspace/bin/R" ]; then
    mkdir -p "$workspace/.build/r-library"
    if ! R_LIBS_USER="$workspace/.build/r-library" \
        "$workspace/bin/R" --vanilla --slave \
        -e 'answer ← 8 ÷ 2; stopifnot((answer = 4))' >/dev/null 2>&1; then
        printf '%-22s glyph syntax smoke failed\n' R >&2
        failures=1
    fi
fi

while read -r name repository branch submodules || [ -n "${name:-}" ]; do
    case ${name:-} in
        ''|'#'*) continue ;;
    esac

    checkout=$workspace/$name
    if [ -e "$checkout/.git" ]; then
        if ! origin=$(git -C "$checkout" remote get-url origin 2>/dev/null); then
            printf '%-22s missing repository origin\n' "$name" >&2
            failures=1
            continue
        fi
        if ! same_repository_url "$origin" "$repository"; then
            printf '%-22s origin does not match inventory\n' "$name" >&2
            failures=1
            continue
        fi
        printf '%-22s present\n' "$name"

        has_submodules=0
        if [ -f "$checkout/.gitmodules" ]; then
            if ! git -C "$checkout" config -f .gitmodules --list >/dev/null 2>&1; then
                printf '%-22s malformed .gitmodules\n' "$name" >&2
                failures=1
                continue
            elif git -C "$checkout" config -f .gitmodules \
                --get-regexp '^submodule[.].*[.]path$' >/dev/null 2>&1; then
                has_submodules=1
            fi
        fi

        if [ "$has_submodules" -eq 1 ] && [ "$submodules" = none ]; then
            printf '%-22s has untracked submodule policy\n' "$name" >&2
            failures=1
        elif [ "$has_submodules" -eq 0 ] && [ "$submodules" != none ]; then
            printf '%-22s marked %s without declared submodules\n' "$name" "$submodules" >&2
            failures=1
        elif [ "$has_submodules" -eq 1 ] && [ "$submodules" = recursive ]; then
            if ! submodule_status=$(git -C "$checkout" submodule status --recursive 2>/dev/null); then
                printf '%-22s unable to verify submodule status\n' "$name" >&2
                failures=1
            elif [ -z "$submodule_status" ] || printf '%s\n' "$submodule_status" | grep '^[+U-]' >/dev/null 2>&1; then
                printf '%-22s submodules are not at recorded commits\n' "$name" >&2
                failures=1
            fi
        elif [ "$has_submodules" -eq 1 ] && [ "$submodules" = skip ]; then
            printf '%-22s reference submodules intentionally skipped\n' "$name"
        fi
    else
        printf '%-22s missing checkout\n' "$name" >&2
        failures=1
    fi
done < "$manifest"

config_home=${XDG_CONFIG_HOME:-$HOME/.config}
amazon_secret=$config_home/az/amazon-secret
abebooks_secret=$config_home/az/abebooks-impact

if [ -x "$workspace/bin/az" ]; then
    if ! "$workspace/bin/az" link B000000000 >/dev/null 2>&1; then
        printf '%-22s public link smoke failed\n' az >&2
        failures=1
    fi
    if ! "$workspace/bin/az" doctor >/dev/null 2>&1; then
        printf '%-22s dependency doctor failed\n' az >&2
        failures=1
    fi
fi

if [ -x "$workspace/bin/abe" ]; then
    if ! "$workspace/bin/abe" link 'https://www.abebooks.com/servlet/BookDetailsPL?bi=1' >/dev/null 2>&1; then
        printf '%-22s public link smoke failed\n' abe >&2
        failures=1
    fi
    if [ -f "$abebooks_secret" ] && ! "$workspace/bin/abe" doctor >/dev/null 2>&1; then
        printf '%-22s configured provider doctor failed\n' abe >&2
        failures=1
    fi
fi

if [ -f "$amazon_secret" ]; then
    printf '%-22s configured\n' 'Amazon Creators'
else
    printf '%s\n' 'Amazon Creators credentials: not configured (public az link still works)'
fi
if [ -f "$abebooks_secret" ]; then
    printf '%-22s configured\n' 'AbeBooks search'
else
    printf '%s\n' 'AbeBooks client key: not configured (abe link still works)'
fi

if [ "$failures" -ne 0 ]; then
    printf '%s\n' 'cat food workbench has failures' >&2
    exit 1
fi

printf '%s\n' 'cat food workbench is ready'
