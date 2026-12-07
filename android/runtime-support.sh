#!/bin/sh
# Support commands are needed before Grease, in the stage-zero shell.

catfood_runtime_platform() (
    cf_os=$(uname -s) || return
    cf_machine=$(uname -m) || return
    cf_target=${CATFOOD_TARGET:-auto}
    cf_product=$(catfood_android_getprop ro.product.device 2>/dev/null || :)
    cf_model=$(catfood_android_getprop ro.product.model 2>/dev/null || :)
    if [ -x /system/bin/getprop ] || [ -n "${TERMUX_VERSION:-}$cf_product$cf_model" ]; then
        cf_android=1
    else
        case $cf_target:${PREFIX:-} in
            phone:*|c67:*|tablet:*|termux:*|*:/data/data/com.termux/*) cf_android=1 ;;
            *) cf_android=0 ;;
        esac
    fi
    if [ "$cf_android" -eq 1 ]; then
        [ "$cf_target" != auto ] || cf_target=$(catfood_detect_android_target) || return
        catfood_android_require_device "$cf_target" || return
        case $cf_target:$cf_os:$cf_machine in
            phone:Linux:armv7*|phone:Linux:armv8l|phone:Linux:arm|phone:Linux:aarch64|phone:Linux:arm64)
                printf '%s\n' android-armv7 ;;
            c67:Linux:aarch64|c67:Linux:arm64|tablet:Linux:aarch64|tablet:Linux:arm64)
                printf '%s\n' android-aarch64 ;;
            *) printf 'Android runtime ABI contradicts kernel %s/%s\n' "$cf_os" "$cf_machine" >&2; return 2 ;;
        esac
        return
    fi
    case $cf_os:$cf_machine in
        Linux:armv7*|Linux:armv8l|Linux:arm) printf '%s\n' linux-armv7 ;;
        Linux:aarch64|Linux:arm64) printf '%s\n' linux-aarch64 ;;
        Linux:x86_64|Linux:amd64) printf '%s\n' linux-x86_64 ;;
        Linux:riscv64) printf '%s\n' linux-riscv64 ;;
        *) printf 'Cat Food has no pinned runtime-binary row for %s/%s\n' "$cf_os" "$cf_machine" >&2; return 2 ;;
    esac
)

catfood_termux_manifest() {
    awk -F '\t' -v platform="$1" '
        $0 !~ /^#/ && $4 == platform {
            package = ($1 == "jq" ? "jq" : ($1 == "mlr" ? "miller" : ""))
            if (++seen[$1] != 1 || NF != 10 || package == "" ||
                $2 != "termux/termux-packages" || $3 != "-" ||
                $5 != "termux" || $6 != package || $7 != "-" ||
                $8 != "-" || $9 != "--version" || $10 != "-") bad = 1
        }
        END {exit bad || seen["jq"] != 1 || seen["mlr"] != 1}
    ' "$2"
}

catfood_termux_package_status() {
    "$PREFIX/bin/dpkg-query" -W -f '${Status}\t${Version}\t${Architecture}\t${Depends}\n' "$1"
}

catfood_termux_error() {
    printf '%s Termux support runtime: %s\n' "$1" "$2" >&2
    return 3
}

catfood_termux_require_package_manager() {
    case ${PREFIX:-} in
        /*) ;;
        *) printf '%s\n' 'Android support runtime requires an absolute Termux PREFIX' >&2; return 2 ;;
    esac
    if [ ! -x "$PREFIX/bin/dpkg-query" ] || [ ! -x "$PREFIX/bin/dpkg" ]; then
        printf 'Termux package database commands are missing under %s/bin\n' "$PREFIX" >&2
        return 2
    fi
}

# Observe the executable named by the package database, then verify its bytes
# and package metadata again after its version and semantic probes.
catfood_termux_observe() (
    cf_command=$1 cf_package=$2 cf_platform=$3 cf_manifest=$4
    cf_binary=$PREFIX/bin/$cf_command
    cf_tab=$(printf '\t')
    case $cf_platform in
        android-armv7) cf_arch=arm cf_class=ELF32 cf_machine=arm cf_expected_loader=/system/bin/linker ;;
        android-aarch64) cf_arch=aarch64 cf_class=ELF64 cf_machine=aarch64 cf_expected_loader=/system/bin/linker64 ;;
        *) return 2 ;;
    esac
    cf_status=$(catfood_termux_package_status "$cf_package") || return
    IFS="$cf_tab" read -r cf_installation cf_version cf_architecture cf_dependencies <<EOF_STATUS
$cf_status
EOF_STATUS
    if [ "$cf_installation" != 'install ok installed' ] || [ -z "$cf_version" ] ||
       [ "$cf_architecture" != "$cf_arch" ]; then
        catfood_termux_error "$cf_command" "expected an installed $cf_arch $cf_package, found $cf_installation/$cf_architecture"
        return
    fi
    if [ ! -f "$cf_binary" ] || [ -L "$cf_binary" ] || [ ! -x "$cf_binary" ]; then
        catfood_termux_error "$cf_command" "missing or redirected package executable: $cf_binary"
        return
    fi
    cf_members=$("$PREFIX/bin/dpkg-query" --control-show "$cf_package" md5sums) || return
    cf_member=${cf_binary#/}
    if ! printf '%s\n' "$cf_members" | awk -v member="$cf_member" '
        { path=$0; sub(/^[^[:space:]]+[[:space:]]+/, "", path); sub(/^\//, "", path) }
        path == member {found++} END {exit found != 1}'
    then
        catfood_termux_error "$cf_command" 'package database has no unique checksum for the executable'
        return
    fi
    cf_verification=$("$PREFIX/bin/dpkg" -V "$cf_package") || return
    if [ -n "$cf_verification" ]; then
        catfood_termux_error "$cf_command" "package byte verification failed: $cf_verification"
        return
    fi

    cf_digest=$(cf_hash "$cf_binary") || return
    cf_manifest_digest=$(cf_hash "$cf_manifest") || return
    if [ "${#cf_digest}" -ne 64 ] || [ "${#cf_manifest_digest}" -ne 64 ]; then
        catfood_termux_error "$cf_command" 'missing executable or manifest SHA-256'
        return
    fi
    cf_elf=$("${CATFOOD_TOYBOX:-/system/bin/toybox}" readelf -h -l -d "$cf_binary") || return
    # Toybox calls EM_AARCH64 arm64; GNU readelf calls it AArch64.
    if ! printf '%s\n' "$cf_elf" | awk -v class="$cf_class" -v machine="$cf_machine" '
        $1 == "Class:" && $2 == class {class_ok++}
        $1 == "Machine:" {
            observed = tolower($2)
            if (observed == machine || (machine == "aarch64" && observed == "arm64")) machine_ok++
        }
        END {exit class_ok != 1 || machine_ok != 1}'
    then
        catfood_termux_error "$cf_command" 'wrong ELF class or ABI'
        return
    fi
    cf_loader=$(printf '%s\n' "$cf_elf" | awk '/Requesting program interpreter:/ {sub(/^.*interpreter: /, ""); sub(/\]$/, ""); print}')
    cf_needed=$(printf '%s\n' "$cf_elf" | awk '/\(NEEDED\)/ {sub(/^.*\[/, ""); sub(/\].*$/, ""); printf "%s%s", (n++ ? "," : ""), $0}')
    if [ "$cf_loader" != "$cf_expected_loader" ]; then
        # Miller may be statically linked. jq needs the declared Bionic loader.
        if [ "$cf_command" != mlr ] || [ -n "$cf_loader$cf_needed" ] ||
           printf '%s\n' "$cf_elf" | grep -Eq '^[[:space:]]*INTERP[[:space:]]'
        then
            catfood_termux_error "$cf_command" "wrong ELF loader: ${cf_loader:-absent}"
            return
        fi
        cf_loader=static
    fi

    cf_version_output=$("$cf_binary" --version 2>&1) || {
        cf_exit=$?
        catfood_termux_error "$cf_command" "version probe exited $cf_exit for $cf_digest: $cf_version_output"
        return
    }
    cf_upstream=${cf_version#*:}
    cf_upstream=${cf_upstream%%-*}
    case $cf_command in
        jq)
            cf_expected_version=jq-$cf_upstream
            cf_result=$("$cf_binary" -n -c '{checked: ([2, 3] | add)}' 2>&1) || {
                catfood_termux_error "$cf_command" "JSON probe failed for $cf_digest: $cf_result"; return;
            }
            cf_expected_result='{"checked":5}'
            ;;
        mlr)
            cf_expected_version="mlr $cf_upstream"
            cf_result=$(printf 'count\n2\n' | "$cf_binary" --csv put '$count += 3' 2>&1) || {
                catfood_termux_error "$cf_command" "CSV probe failed for $cf_digest: $cf_result"; return;
            }
            cf_expected_result=$(printf 'count\n5')
            ;;
        *) return 2 ;;
    esac
    if [ "$cf_version_output" != "$cf_expected_version" ] || [ "$cf_result" != "$cf_expected_result" ]; then
        catfood_termux_error "$cf_command" "unexpected version or semantic output for $cf_digest"
        return
    fi
    if [ "$(cf_hash "$cf_binary")" != "$cf_digest" ] ||
       [ "$(cf_hash "$cf_manifest")" != "$cf_manifest_digest" ] ||
       [ "$(catfood_termux_package_status "$cf_package")" != "$cf_status" ]; then
        catfood_termux_error "$cf_command" 'package, manifest or executable changed during the probe'
        return
    fi
    printf 'schema\tcatfood-termux-runtime-v1\n'
    printf 'command\t%s\nplatform\t%s\n' "$cf_command" "$cf_platform"
    printf 'declared_source\ttermux/termux-packages\npackage\t%s\nversion\t%s\narchitecture\t%s\n' "$cf_package" "$cf_version" "$cf_arch"
    printf 'package_dependencies\t%s\nelf_loader\t%s\nelf_needed\t%s\n' "${cf_dependencies:--}" "$cf_loader" "${cf_needed:--}"
    printf 'executable\t%s\nexecutable_sha256\t%s\nmanifest_sha256\t%s\n' "$cf_binary" "$cf_digest" "$cf_manifest_digest"
    printf 'runtime_probe_result\tPASS\nruntime_probe_evidence\t%s\n' "$cf_version_output"
)
