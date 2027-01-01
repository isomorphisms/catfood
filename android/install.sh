#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$root/android/target.sh"
. "$root/android/content.sh"
packages=${CATFOOD_ANDROID_PACKAGES:-"$root/android/packages.tsv"}
delivery=${CATFOOD_ANDROID_DELIVERY:-"$root/android/delivery.tsv"}
restrictions=${CATFOOD_ANDROID_RESTRICTIONS:-"$root/android/package-restrictions.tsv"}
tools=${CATFOOD_TOOLS:-"$root/tools.tsv"}
approved_obligations=${CATFOOD_ANDROID_APPROVED_OBLIGATIONS:-}
approved_obligations_sha256=${CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256:-}
target=${CATFOOD_TARGET:-}
workspace=${CATFOOD_ROOT:-"$HOME/opt"}
cache=${CATFOOD_CACHE:-"${XDG_CACHE_HOME:-$HOME/.cache}/catfood"}

delivery_target=$(catfood_android_delivery_target "$target") || {
    printf 'Android delivery requires CATFOOD_TARGET=phone, c67, or tablet; found %s\n' "${target:-unset}" >&2
    exit 2
}
expected_abi=$(catfood_android_expected_abi "$target") || exit 2
catfood_android_require_device "$target"
device_id=$(catfood_android_device_id)
device_class=$(catfood_android_class "$target")
legacy_lane=$(catfood_android_legacy_lane "$delivery_target")

CATFOOD_TOOLS="$tools" CATFOOD_ANDROID_DELIVERY="$delivery" CATFOOD_ANDROID_PACKAGES="$packages" CATFOOD_ANDROID_RESTRICTIONS="$restrictions" \
    sh "$root/android/check.sh" check >/dev/null
[ -n "$approved_obligations" ] && [ -n "$approved_obligations_sha256" ] || {
    printf '%s\n' 'independently approved Android obligations are unavailable; no package effects' >&2
    exit 3
}
CATFOOD_TOOLS="$tools" CATFOOD_ANDROID_DELIVERY="$delivery" CATFOOD_ANDROID_PACKAGES="$packages" CATFOOD_ANDROID_RESTRICTIONS="$restrictions" \
    sh "$root/android/obligations.sh" verify "$approved_obligations" "$approved_obligations_sha256" >/dev/null || {
        printf '%s\n' 'Android obligations did not match independent approval; no package effects' >&2
        exit 3
    }

# Explicit package requests must name an eligible entry. A full feed may
# skip incompatible rows, but that same skip cannot satisfy a named install.
if [ -n "${CATFOOD_ANDROID_ONLY:-}" ]; then
    if ! awk -F '\t' -v lane="$delivery_target" '
        $1==ENVIRON["CATFOOD_ANDROID_ONLY"] && $2==lane {found=1}
        END {exit !found}
    ' "$packages" || ! catfood_android_package_allowed "$CATFOOD_ANDROID_ONLY" "$target"; then
        printf '%s is unavailable for device target %s; no package effects\n' "$CATFOOD_ANDROID_ONLY" "$target" >&2
        exit 3
    fi
fi

abi=$(catfood_android_getprop ro.product.cpu.abi)
if [ "$abi" != "$expected_abi" ]; then
    printf 'Cat Food %s delivery requires ABI %s; found %s\n' "$target" "$expected_abi" "$abi" >&2
    exit 2
fi

device_product=$(catfood_android_getprop ro.product.device || :)
device_model=$(catfood_android_getprop ro.product.model || :)
device_fingerprint=$(catfood_android_getprop ro.build.fingerprint || :)
[ -n "$device_fingerprint" ] && [ "$device_fingerprint" != - ] || {
    printf '%s\n' 'installation requires a nonempty firmware fingerprint; no package effects' >&2
    exit 2
}
[ -n "$device_product" ] || device_product=-
[ -n "$device_model" ] || device_model=-

# Only the previous policy's data is read here. No installer or executable
# supplied by that release is run. The caller pins both policies independently.
validate_predecessor() (
    old_receipt=$1
    old_package=$(cf_field "$old_receipt" package)
    [ "$old_receipt" = "$workspace/receipts/$target-$old_package.tsv" ] || exit 1
    [ -z "${CATFOOD_ANDROID_ONLY:-}" ] || [ "$old_package" = "$CATFOOD_ANDROID_ONLY" ] || exit 1
    catfood_android_package_allowed "$old_package" "$target" || exit 1
    old_policy=${CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS:-$approved_obligations}
    old_digest=${CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS_SHA256:-$approved_obligations_sha256}
    # An unrelated release may have left this package and receipt intact.
    # Authenticate the supplied policy, then require the exact per-package
    # binding (including dependencies and restrictions) in the old receipt.
    [ -f "$old_policy" ] && [ "$(cf_hash "$old_policy")" = "$old_digest" ] &&
        old_binding=$(sh "$root/android/obligations.sh" package-sha "$old_policy" "$old_package") &&
        [ "$(cf_field "$old_receipt" package_obligation_sha256)" = "$old_binding" ] || {
        printf '%s\n' 'upgrade requires the previous independently approved obligations and digest' >&2
        exit 1
    }

    # Recover the old manifests from the reviewed projection. Its canonical
    # sort discards row order, so use the incoming command order for launchers.
    # Removed or renamed commands require an explicit migration.
    old=$(mktemp -d) || exit 1
    trap 'rm -rf "$old"' EXIT HUP INT TERM
    awk -F '\t' -v package="$old_package" -v lane="$delivery_target" '
        FILENAME==ARGV[1] && $1=="package" {
            key=$2 SUBSEP $11
            previous[key]=substr($0,9)
            if ($2==package) {old_mode=$5; old_source=$6; count++}
            next
        }
        FILENAME==ARGV[2] {
            key=$1 SUBSEP $10
            if ($1==package) {
                # Repository 1344038678 moved to Ashtray-Archer. The two
                # approvals must still match their own exact source and bytes.
                az_transfer = (package=="az-phone" || package=="az-tablet") &&
                    old_source=="isomorphisms/az" && $5=="Ashtray-Archer/az" &&
                    $4=="file" && $10=="az" && $11=="bin/az"
                if (!(key in previous) || $2!=lane || $4!=old_mode ||
                    ($5!=old_source && !az_transfer)) exit 1
                matched++
            }
            if (key in previous) {print previous[key]; delete previous[key]}
        }
        END {
            if (!count || matched!=count) exit 1
            for (key in previous) print previous[key]
        }
    ' "$old_policy" "$packages" > "$old/packages" || exit 1
    awk -F '\t' '$1=="delivery" {print substr($0,10)}' "$old_policy" > "$old/delivery" || exit
    awk -F '\t' '$1!="grease" {print $1}' "$old/delivery" > "$old/tools" || exit
    awk -F '\t' '$1=="restriction" {print substr($0,13)}' "$old_policy" > "$old/restrictions" || exit
    awk -F '\t' 'BEGIN {print "#"} $1=="target" {print substr($0,8)}' "$old_policy" > "$old/targets" || exit
    awk -F '\t' 'BEGIN {print "#"} $1=="conversation" {print substr($0,14)}' "$old_policy" > "$old/conversations" || exit
    awk -F '\t' '$1=="label" {print substr($0,7)}' "$old_policy" > "$old/labels" || exit

    CATFOOD_TOOLS="$old/tools" CATFOOD_ANDROID_PACKAGES="$old/packages" \
    CATFOOD_ANDROID_DELIVERY="$old/delivery" CATFOOD_ANDROID_RESTRICTIONS="$old/restrictions" \
    CATFOOD_ANDROID_TARGETS="$old/targets" CATFOOD_ANDROID_CONVERSATIONS="$old/conversations" \
    CATFOOD_ANDROID_LABELS="$old/labels" CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$old_policy" \
    CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256="$old_digest" \
        sh "$root/android/check.sh" predecessor "$old_receipt" "$target" "$device_id"
)

# A dependent records the hash of the entire dependency receipt. Reissuing
# an unchanged Grease receipt would strand AZ if its download then failed.
# Reuse a reviewed v4 dependency only under the incoming policy, including
# its current package binding, installed bytes and device observation.
can_reuse_installation() (
    sh "$root/android/check.sh" authorize "$1" "$target" "$device_id" installation &&
        exit 0
    installed=$(cf_field "$1" package)
    if [ -z "${CATFOOD_ANDROID_ONLY:-}" ] || [ "$installed" = "$CATFOOD_ANDROID_ONLY" ]; then
        awk -F '\t' -v package="$installed" -v lane="$delivery_target" '
            $2==lane && index("," $18 ",", "," package ",") {found=1}
            END {exit !found}
        ' "$packages" || exit 1
    fi
    sh "$root/android/check.sh" predecessor "$1" "$target" "$device_id"
)

mkdir -p "$workspace/bin" "$workspace/downloads" "$workspace/packages" "$workspace/receipts" "$cache"
lock=$workspace/.android-install.lock
mkdir "$lock" 2>/dev/null || {
    printf '%s\n' 'Android installation is busy or interrupted; lock retained' >&2
    exit 4
}
validation_work=$(mktemp -d "$workspace/receipts/.validation.XXXXXXXX")
# Switch launchers only while holding the install lock. If the final
# observation or receipt check fails, restore the verified prior launchers.
# A committed receipt ends the rollback window, including on a signal.
rollback=
finish_install() {
    if [ -n "$rollback" ] && cmp -s "$rollback/receipt" "$receipt"; then
        while IFS= read -r saved; do
            mv -f "$rollback/bin/$saved" "$workspace/bin/$saved" || {
                printf 'launcher recovery incomplete, retained %s and install lock\n' "$rollback" >&2
                exit 4
            }
        done < "$rollback/commands"
    fi
    rm -rf "$validation_work"
    rmdir "$lock"
}
trap finish_install EXIT
trap 'exit 1' HUP INT TERM

# Validate every current generation before package management, acquisition,
# cleanup, or replacement.  A corrupt generation remains intact as evidence.
for existing_receipt in "$workspace/receipts/$target-"*.tsv; do
    [ -f "$existing_receipt" ] || continue
    if [ "$(cf_field "$existing_receipt" schema)" = catfood-android-evidence-v4 ] &&
       [ "$(cf_field "$existing_receipt" target)" = "$target" ] &&
       [ "$(cf_field "$existing_receipt" device_id)" = "$device_id" ]; then
        if ! can_reuse_installation "$existing_receipt" >/dev/null 2>&1; then
            validate_predecessor "$existing_receipt" || {
                printf '%s\n' 'installed content or approved obligation failed revalidation; no package effects' >&2
                exit 3
            }
            cp "$existing_receipt" "$validation_work/${existing_receipt##*/}.previous"
        fi
    fi
done

PATH="$workspace/bin:$PATH"
export PATH
tab=$(printf '\t')

verify_sha256() {
    expected=$1
    file=$2
    if command -v sha256sum >/dev/null 2>&1; then
        printf '%s  %s\n' "$expected" "$file" | sha256sum -c -
        return
    fi
    toybox=${CATFOOD_TOYBOX:-/system/bin/toybox}
    if [ -x "$toybox" ]; then
        printf '%s  %s\n' "$expected" "$file" | "$toybox" sha256sum -c -
        return
    fi
    printf '%s\n' 'Cat Food needs SHA-256 verification; neither sha256sum nor Android toybox is available' >&2
    exit 127
}

termux_package_command() {
    case $1 in
        android-tools) printf '%s\n' adb ;;
        gawk) printf '%s\n' awk ;;
        libiconv) printf '%s\n' iconv ;;
        *) printf '%s\n' "$1" ;;
    esac
}

install_termux_packages() {
    values=$1
    package=$2
    [ "$values" != - ] || return 0

    old_ifs=$IFS
    IFS=,
    set -- $values
    IFS=$old_ifs

    missing=
    for candidate in "$@"; do
        provided_command=$(termux_package_command "$candidate")
        if ! command -v "$provided_command" >/dev/null 2>&1; then
            missing="$missing${missing:+ }$candidate"
        fi
    done
    [ -n "$missing" ] || return 0

    command -v pkg >/dev/null 2>&1 || {
        printf '%s declares missing Termux packages but pkg is not available: %s\n' "$package" "$missing" >&2
        exit 127
    }
    set -- $missing
    printf '%-24s pkg %s\n' "$package" "$*"
    pkg install -y "$@"
}

require_commands() {
    values=$1
    [ "$values" != - ] || return 0
    old_ifs=$IFS
    IFS=,
    set -- $values
    IFS=$old_ifs
    for required in "$@"; do
        command -v "$required" >/dev/null 2>&1 || {
            printf 'Cat Food %s package installation needs command: %s\n' "$target" "$required" >&2
            exit 127
        }
    done
}

check_runtime_requirements() {
    values=$1
    package=$2
    [ "$values" != - ] || return 0
    old_ifs=$IFS
    IFS=,
    set -- $values
    IFS=$old_ifs
    for required in "$@"; do
        case "$required" in
            command:*)
                name=${required#command:}
                command -v "$name" >/dev/null 2>&1 || {
                    printf '%s runtime dependency is missing command: %s\n' "$package" "$name" >&2
                    exit 3
                }
                ;;
            path:*)
                path=${required#path:}
                [ -e "$path" ] || {
                    printf '%s runtime dependency is missing path: %s\n' "$package" "$path" >&2
                    exit 3
                }
                ;;
            *)
                printf '%s has invalid runtime requirement: %s\n' "$package" "$required" >&2
                exit 3
                ;;
        esac
    done
}

check_package_requirements() {
    values=$1
    package=$2
    [ "$values" != - ] || return 0
    old_ifs=$IFS
    IFS=,
    set -- $values
    IFS=$old_ifs
    for required in "$@"; do
        expected_ref=$(awk -F '\t' -v package="$required" -v target="$delivery_target" '
            /^[[:space:]]*($|#)/ { next }
            $1 == package && $2 == target { print $7; exit }
        ' "$packages")
        [ -n "$expected_ref" ] || {
            printf '%s requires undeclared package: %s\n' "$package" "$required" >&2
            exit 3
        }
        receipt="$workspace/receipts/$target-$required.tsv"
        [ -f "$receipt" ] &&
        CATFOOD_TOOLS="$tools" CATFOOD_ANDROID_DELIVERY="$delivery" CATFOOD_ANDROID_PACKAGES="$packages" \
            can_reuse_installation "$receipt" >/dev/null 2>&1 &&
        grep -Fqx "package_ref${tab}$expected_ref" "$receipt" 2>/dev/null &&
        grep -Fqx "installation_result${tab}PASS" "$receipt" 2>/dev/null || {
            printf '%s requires package %s at %s before installation\n' "$package" "$required" "$expected_ref" >&2
            exit 3
        }
    done
}

remove_legacy_workbench_link() {
    name=$1
    path=$workspace/bin/$name
    [ -L "$path" ] || return 0
    existing=$(readlink "$path" 2>/dev/null || printf '%s' '')
    case "$existing" in
        "$workspace/packages/"*) ;;
        "$workspace/"*)
            printf '%-24s remove legacy workbench link\n' "$name"
            rm -f "$path"
            ;;
    esac
}

remove_legacy_workbench_wrapper() {
    name=$1
    marker=$2
    path=$workspace/bin/$name
    if [ -f "$path" ] && grep -F "$marker" "$path" >/dev/null 2>&1; then
        printf '%-24s remove legacy workbench wrapper\n' "$name"
        rm -f "$path"
    fi
}

# Older Cat Food Termux feeds treated the device as a source workbench.  A
# phone/tablet is now a runtime target.  Remove only the links and wrappers
# written by those old Cat Food paths; arbitrary user commands remain protected.
if [ -z "${CATFOOD_ANDROID_ONLY:-}" ]; then
for legacy_command in R Rscript edric idris2 fieldmouse icu ib-smoke ick ithon osh ysh grease go_down_load gdl; do
    remove_legacy_workbench_link "$legacy_command"
done
remove_legacy_workbench_wrapper az '# catfood az wrapper'
remove_legacy_workbench_wrapper abe '# catfood az wrapper'
remove_legacy_workbench_wrapper aa '# catfood aa wrapper'
fi

safe_command_destination() {
    destination=$1
    mode=$2
    if [ ! -e "$destination" ] && [ ! -L "$destination" ]; then
        return 0
    fi
    case "$mode" in
        dex-jni)
            if [ -f "$destination" ] && grep -F '# catfood android dex-jni wrapper' "$destination" >/dev/null 2>&1; then
                return 0
            fi
            ;;
        archive|file)
            if [ -L "$destination" ]; then
                existing=$(readlink "$destination" 2>/dev/null || printf '%s' '')
                case "$existing" in "$workspace/packages/"*) return 0 ;; esac
            fi
            ;;
    esac
    printf '%s exists and is not owned by Cat Food Android delivery; leaving it alone\n' "$destination" >&2
    exit 4
}

package_ids=$(awk -F '\t' -v target="$delivery_target" '
    /^[[:space:]]*($|#)/ { next }
    $2 == target && !seen[$1]++ { print $1 }
' "$packages")

for package in $package_ids; do
    if [ -n "${CATFOOD_ANDROID_ONLY:-}" ] && [ "$package" != "$CATFOOD_ANDROID_ONLY" ]; then continue; fi
    if ! catfood_android_package_allowed "$package" "$target"; then
        printf '%s is not compatible with device target %s; not installed\n' "$package" "$target"
        continue
    fi
    publication_result=NOT_VERIFIED
    publication_evidence=-
    row=$(awk -F '\t' -v package="$package" '
        /^[[:space:]]*($|#)/ { next }
        $1 == package { print; exit }
    ' "$packages")
    [ -n "$row" ] || { printf 'package vanished while reading manifest: %s\n' "$package" >&2; exit 3; }
    IFS="$tab" read -r package_id package_target package_abi mode source source_ref package_ref url sha256 \
        first_command first_entrypoint main_class jni_library jni_property install_requires termux_packages \
        runtime_requires package_requires <<EOF_ROW
$row
EOF_ROW

    [ "$package_target" = "$delivery_target" ] && [ "$package_abi" = "$abi" ] || {
        printf '%s manifest target/ABI does not match device\n' "$package" >&2
        exit 3
    }
    install_termux_packages "$termux_packages" "$package"
    require_commands "$install_requires"
    check_runtime_requirements "$runtime_requires" "$package"
    check_package_requirements "$package_requires" "$package"

    entries_file="$workspace/receipts/.$package.entries.$$"
    awk -F '\t' -v package="$package" '
        /^[[:space:]]*($|#)/ { next }
        $1 == package { print $10 "\t" $11 }
    ' "$packages" > "$entries_file"

    package_dir="$workspace/packages/$package/$package_ref"
    receipt="$workspace/receipts/$target-$package.tsv"
    current=0
    if [ -d "$package_dir" ] && [ -f "$receipt" ] &&
       CATFOOD_TOOLS="$tools" CATFOOD_ANDROID_DELIVERY="$delivery" CATFOOD_ANDROID_PACKAGES="$packages" \
           can_reuse_installation "$receipt" >/dev/null 2>&1 &&
       grep -Fqx "installation_result${tab}PASS" "$receipt" 2>/dev/null; then
        current=1
        while IFS="$tab" read -r command entrypoint; do
            [ -f "$package_dir/$entrypoint" ] || current=0
        done < "$entries_file"

        case $package in
            grease-phone|grease-tablet)
                sh "$root/android/verify-grease-package.sh" "$package_dir" "$package"
                ;;
        esac
        if [ "$mode" = dex-jni ] && [ ! -f "$package_dir/$jni_library" ]; then
            current=0
        fi
    fi

    if [ "$current" -eq 0 ]; then
        if [ -f "$receipt" ]; then
            historical=$workspace/receipts/history
            mkdir -p "$historical"
            historical_receipt=$historical/$target-$package-$(cf_hash "$receipt").tsv
            [ -f "$historical_receipt" ] || cp "$receipt" "$historical_receipt"
        fi
        download="$workspace/downloads/$package-$sha256"
        if [ ! -f "$download" ] || ! verify_sha256 "$sha256" "$download" >/dev/null 2>&1; then
            temporary_download="$download.tmp.$$"
            rm -f "$temporary_download"
            printf '%-24s fetch %s@%s\n' "$package" "$source" "$source_ref"
            curl -fL --retry 2 "$url" -o "$temporary_download"
            verify_sha256 "$sha256" "$temporary_download"
            mv "$temporary_download" "$download"
            publication_result=PASS
            publication_evidence=$url
        fi

        staging="$workspace/packages/.$package.staging.$$"
        rm -rf "$staging"
        mkdir -p "$staging"
        cf_extract "$download" "$mode" "$first_entrypoint" "$staging" || {
            printf '%s\n' 'package archive rejected before installation' >&2
            rm -rf "$staging" "$staging.names" "$staging.types" "$entries_file"
            exit 3
        }
        [ "$(cf_hash "$download")" = "$sha256" ] || {
            printf '%s\n' 'download changed during extraction' >&2
            rm -rf "$staging" "$entries_file"
            exit 3
        }

        while IFS="$tab" read -r command entrypoint; do
            [ -f "$staging/$entrypoint" ] || {
                printf '%s package is missing declared entrypoint: %s\n' "$package" "$entrypoint" >&2
                rm -rf "$staging" "$entries_file"
                exit 3
            }
        done < "$entries_file"

        case $package in
            grease-phone|grease-tablet)
                sh "$root/android/verify-grease-package.sh" "$staging" "$package"
                ;;
        esac
        if [ "$mode" = dex-jni ]; then
            package_receipt="$staging/catfood-package.tsv"
            [ -f "$package_receipt" ] || {
                printf '%s DEX/JNI package is missing catfood-package.tsv\n' "$package" >&2
                rm -rf "$staging" "$entries_file"
                exit 3
            }
            for expected in \
                "target${tab}$legacy_lane" \
                "abi${tab}$abi" \
                "source_ref${tab}$source_ref" \
                "package_ref${tab}$package_ref"; do
                grep -Fqx "$expected" "$package_receipt" || {
                    printf '%s DEX/JNI package receipt does not match: %s\n' "$package" "$expected" >&2
                    rm -rf "$staging" "$entries_file"
                    exit 3
                }
            done
            [ -f "$staging/$jni_library" ] || {
                printf '%s DEX/JNI package is missing JNI library: %s\n' "$package" "$jni_library" >&2
                rm -rf "$staging" "$entries_file"
                exit 3
            }
            while IFS="$tab" read -r command entrypoint; do
                chmod 0444 "$staging/$entrypoint"
            done < "$entries_file"
            chmod 0444 "$staging/$jni_library"
        fi

        mkdir -p "$(dirname -- "$package_dir")"
        if [ -e "$package_dir" ]; then
            cf_tree "$staging" "$validation_work/staging.tsv"
            cf_tree "$package_dir" "$validation_work/existing.tsv" || {
                printf '%s\n' 'existing generation is not a valid package tree; preserved without replacement' >&2
                rm -rf "$staging" "$entries_file"
                exit 3
            }
            if ! cmp -s "$validation_work/staging.tsv" "$validation_work/existing.tsv"; then
                printf '%s\n' 'existing immutable generation conflicts with approved package bytes; preserved without replacement' >&2
                rm -rf "$staging" "$entries_file"
                exit 3
            fi
            rm -rf "$staging"
        else
            mv "$staging" "$package_dir"
        fi
    else
        printf '%-24s current %s\n' "$package" "$package_ref"
    fi

    previous=$validation_work/$target-$package.tsv.previous
    if [ -f "$previous" ]; then
        cmp -s "$previous" "$receipt" || exit 3
        backup=$validation_work/$package.rollback
        mkdir -p "$backup/bin"
        cp "$previous" "$backup/receipt"
        cut -f1 "$entries_file" > "$backup/commands"
        while IFS= read -r saved; do
            safe_command_destination "$workspace/bin/$saved" "$mode"
            cp -Pp "$workspace/bin/$saved" "$backup/bin/$saved"
        done < "$backup/commands"
        rollback=$backup
    fi
    while IFS="$tab" read -r command entrypoint; do
        [ -n "$command" ] || continue
        # Stage-zero acquisition can defer exposure until its native runtime
        # probe passes. Installation receipts still name the actual package.
        if [ "${CATFOOD_ANDROID_DEFER_COMMANDS:-0}" = 1 ]; then continue; fi
        destination="$workspace/bin/$command"
        safe_command_destination "$destination" "$mode"
        case "$mode" in
            archive|file)
                chmod +x "$package_dir/$entrypoint"
                ln -s "$package_dir/$entrypoint" "$validation_work/next-link"
                mv -f "$validation_work/next-link" "$destination"
                ;;
            dex-jni)
                app_process=${CATFOOD_APP_PROCESS:-/system/bin/app_process}
                [ -x "$app_process" ] || {
                    printf '%s needs executable Android app_process: %s\n' "$package" "$app_process" >&2
                    rm -f "$entries_file"
                    exit 127
                }
                temporary_wrapper="$destination.tmp.$$"
                cf_wrapper "$package" "$package_ref" "$entrypoint" "$jni_property" "$jni_library" "$main_class" > "$temporary_wrapper"
                chmod +x "$temporary_wrapper"
                mv "$temporary_wrapper" "$destination"
                ;;
        esac
        printf '%-24s command %s\n' "$package" "$destination"
    done < "$entries_file"
    rm -f "$entries_file"

    if [ "$current" -eq 0 ]; then
        {
            printf 'schema\tcatfood-android-evidence-v4\n'
            printf 'package\t%s\n' "$package"
            printf 'target\t%s\n' "$target"
            printf 'package_lane\t%s\n' "$delivery_target"
            printf 'device_id\t%s\n' "$device_id"
            printf 'device_class\t%s\n' "$device_class"
            printf 'device_target\t%s\n' "$target"
            printf 'device_product\t%s\n' "$device_product"
            printf 'device_model\t%s\n' "$device_model"
            printf 'device_fingerprint\t%s\n' "$device_fingerprint"
            printf 'abi\t%s\n' "$abi"
            printf 'mode\t%s\n' "$mode"
            printf 'source\t%s\n' "$source"
            printf 'source_ref\t%s\n' "$source_ref"
            printf 'package_ref\t%s\n' "$package_ref"
            printf 'url\t%s\n' "$url"
            printf 'sha256\t%s\n' "$sha256"
            printf 'termux_packages\t%s\n' "$termux_packages"
            printf 'runtime_requires\t%s\n' "$runtime_requires"
            printf 'package_requires\t%s\n' "$package_requires"
            printf 'build_result\tNOT_VERIFIED\n'
            printf 'build_evidence\t-\n'
            printf 'package_result\tPASS\n'
            printf 'package_evidence\tsha256:%s\n' "$sha256"
            printf 'publication_result\t%s\n' "$publication_result"
            printf 'publication_evidence\t%s\n' "$publication_evidence"
            printf 'installation_result\tPASS\n'
            printf 'installation_evidence\t%s\n' "$package_dir"
            printf 'launch_result\tNOT_VERIFIED\n'
            printf 'launch_evidence\t-\n'
            printf 'runtime_result\tNOT_VERIFIED\n'
            printf 'runtime_evidence\t-\n'
            printf 'emulator_result\tNOT_VERIFIED\n'
            printf 'emulator_evidence\t-\n'
            printf 'physical_device_result\tNOT_VERIFIED\n'
            printf 'physical_device_evidence\t-\n'
            printf 'executor_path\t%s\n' "$(if [ "$mode" = dex-jni ]; then printf '%s' "${CATFOOD_APP_PROCESS:-/system/bin/app_process}"; else printf '%s' -; fi)"
        } > "$receipt.tmp.$$"
        cf_tree "$package_dir" "$validation_work/content.tsv"
        awk -F '\t' -v p="$package" '$1==p {print $10}' "$packages" > "$validation_work/commands"
        while IFS= read -r installed_command; do
            printf '%s\t%s\n' "$installed_command" "$(cf_hash "$workspace/bin/$installed_command")"
        done < "$validation_work/commands" > "$validation_work/launchers.tsv"
        cf_dependencies "$receipt.tmp.$$" "$workspace" > "$validation_work/dependencies.tsv"
        package_obligation_sha256=$(sh "$root/android/obligations.sh" package-sha "$approved_obligations" "$package")
        {
            printf 'content_sha256\t%s\n' "$(cf_hash "$validation_work/content.tsv")"
            printf 'launcher_sha256\t%s\n' "$(cf_hash "$validation_work/launchers.tsv")"
            printf 'dependency_sha256\t%s\n' "$(cf_hash "$validation_work/dependencies.tsv")"
            printf 'profile_sha256\t%s\n' "$(cf_profile_hash "$validation_work/profile")"
            printf 'installation_procedure_sha256\t%s\n' "$(cf_procedure_hash)"
            printf 'approved_material_sha256\t%s\n' "$approved_obligations_sha256"
            printf 'package_obligation_sha256\t%s\n' "$package_obligation_sha256"
            printf 'evidence_scope\t%s\n' "$(if [ -n "${CATFOOD_GETPROP:-}${CATFOOD_APP_PROCESS:-}" ] || [ ! -x /system/bin/getprop ]; then printf synthetic; else printf physical-observation; fi)"
        } >> "$receipt.tmp.$$"
        CATFOOD_TOOLS="$tools" CATFOOD_ANDROID_DELIVERY="$delivery" CATFOOD_ANDROID_PACKAGES="$packages" \
            sh "$root/android/check.sh" receipt "$receipt.tmp.$$" "$target" "$device_id" >/dev/null
        cf_observe_receipt "$receipt.tmp.$$" || {
            printf '%s\n' 'device changed during installation; candidate receipt preserved as failed attempt' >&2
            mkdir -p "$workspace/receipts/failed"
            cp "$receipt.tmp.$$" "$workspace/receipts/failed/$target-$package-$(cf_hash "$receipt.tmp.$$").tsv"
            exit 3
        }
        mv "$receipt.tmp.$$" "$receipt"
    fi
    rollback=
done

if [ -n "${CATFOOD_ANDROID_ONLY:-}" ]; then
    printf '\nCat Food %s verified package %s.\n' "$target" "$CATFOOD_ANDROID_ONLY"
else
    printf '\nCat Food %s finished processing compatible packages.\n' "$target"
fi
unresolved=$(CATFOOD_TOOLS="$tools" CATFOOD_ANDROID_DELIVERY="$delivery" CATFOOD_ANDROID_PACKAGES="$packages" \
    sh "$root/android/check.sh" gaps "$target")
if [ -n "$unresolved" ]; then
    printf '%s\n' 'Whole-inventory readiness remains PENDING:'
    printf '%s\n' "$unresolved"
    printf '%s\n' 'No source build fallback was attempted.'
else
    printf '%s\n' 'No manifest-level Android delivery gaps remain; runtime/device acceptance is still separate.'
fi
