#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
. "$root/android/target.sh"
. "$root/android/content.sh"
. "$root/android/runtime-support.sh"
manifest=${CATFOOD_BINARY_MANIFEST:-"$root/runtime-binaries.tsv"}
workspace=${CATFOOD_ROOT:-"$HOME/opt"}
cache=${CATFOOD_CACHE:-"${XDG_CACHE_HOME:-$HOME/.cache}/catfood"}
platform=$(catfood_runtime_platform)
if [ -n "${CATFOOD_BINARY_PLATFORM:-}" ] && [ "$CATFOOD_BINARY_PLATFORM" != "$platform" ]; then
    printf 'runtime-binary platform override %s contradicts observed %s\n' "$CATFOOD_BINARY_PLATFORM" "$platform" >&2
    exit 2
fi

[ -f "$manifest" ] || {
    printf 'Cat Food runtime-binary manifest not found: %s\n' "$manifest" >&2
    exit 2
}

case $platform in
    android-*)
        catfood_termux_manifest "$platform" "$manifest" || {
            printf 'Cat Food requires declared Termux jq and Miller rows for %s\n' "$platform" >&2
            exit 2
        }
        catfood_termux_require_package_manager
        ;;
esac
mkdir -p "$workspace/bin" "$workspace/packages/runtime-binaries" "$workspace/receipts" "$cache/runtime-binaries"
tab=$(printf '\t')

verify_sha256() {
    expected=$1
    file=$2
    if command -v sha256sum >/dev/null 2>&1; then
        printf '%s  %s\n' "$expected" "$file" | sha256sum -c - >/dev/null
        return
    fi
    toybox=${CATFOOD_TOYBOX:-/system/bin/toybox}
    if [ -x "$toybox" ]; then
        printf '%s  %s\n' "$expected" "$file" | "$toybox" sha256sum -c - >/dev/null
        return
    fi
    printf '%s\n' 'Cat Food needs SHA-256 verification; neither sha256sum nor Android toybox is available' >&2
    exit 127
}

ensure_runtime_command() {
    command_name=$1
    package_name=$2
    if command -v "$command_name" >/dev/null 2>&1; then
        return 0
    fi
    if [ "${CATFOOD_NO_PACKAGES:-0}" != 1 ] && command -v pkg >/dev/null 2>&1; then
        printf 'runtime-binaries         pkg %s\n' "$package_name"
        pkg install -y "$package_name"
    fi
    command -v "$command_name" >/dev/null 2>&1 || {
        printf 'Cat Food runtime-binary installation needs command: %s\n' "$command_name" >&2
        exit 127
    }
}

safe_destination() {
    destination=$1
    if [ ! -e "$destination" ] && [ ! -L "$destination" ]; then
        return 0
    fi
    if [ -L "$destination" ]; then
        existing=$(readlink "$destination" 2>/dev/null || printf '%s' '')
        case "$existing" in
            "$workspace/packages/runtime-binaries/"*) return 0 ;;
        esac
        if [ -n "${2:-}" ] && [ "$existing" = "$2" ]; then
            return 0
        fi
    fi
    printf '%s exists and is not owned by Cat Food runtime binaries; leaving it alone\n' "$destination" >&2
    exit 4
}

expose_runtime() {
    if [ -L "$2" ] && [ "$(readlink "$2")" = "$1" ]; then
        return
    fi
    ln -s "$1" "$2.tmp.$$"
    mv -fT "$2.tmp.$$" "$2"
}

install_termux_runtime() (
    termux_command=$1 termux_package=$2
    installed_binary=$PREFIX/bin/$termux_command
    termux_destination=$workspace/bin/$termux_command
    termux_receipt=$workspace/receipts/runtime-binary-$platform-$termux_command.tsv
    safe_destination "$termux_destination" "$installed_binary"
    if [ ! -e "$installed_binary" ] && [ ! -L "$installed_binary" ] &&
       ! catfood_termux_package_status "$termux_package" >/dev/null 2>&1; then
        if [ "${CATFOOD_NO_PACKAGES:-0}" = 1 ] || [ ! -x "$PREFIX/bin/pkg" ]; then
            printf 'Cat Food needs the declared Termux support package %s\n' "$termux_package" >&2
            return 2
        fi
        printf '%-24s pkg %s for %s\n' "$termux_command" "$termux_package" "$platform"
        "$PREFIX/bin/pkg" install -y "$termux_package"
    fi
    observation=$(catfood_termux_observe "$termux_command" "$termux_package" "$platform" "$manifest")
    expose_runtime "$installed_binary" "$termux_destination"
    printf '%s\n' "$observation" > "$termux_receipt.tmp.$$"
    mv -f "$termux_receipt.tmp.$$" "$termux_receipt"
)

probe_runtime() {
    probe_output=$("$1" "$probe_arg" 2>&1) || {
        probe_exit=$?
        printf '%s runtime probe failed on %s (asset %s, exit %s): %s\n' \
            "$command" "$platform" "$sha256" "$probe_exit" "$probe_output" >&2
        return 3
    }
    printf '%s\n' "$probe_output" | grep -F "$probe_contains" >/dev/null 2>&1 || {
        printf '%s runtime probe returned an unexpected version on %s (asset %s): %s\n' \
            "$command" "$platform" "$sha256" "$probe_output" >&2
        return 3
    }
}

matched=0
while IFS="$tab" read -r command source version row_platform mode url sha256 entrypoint probe_arg probe_contains; do
    case "$command" in ''|\#*) continue ;; esac
    [ "$row_platform" = "$platform" ] || continue
    matched=1

    case "$platform" in
        android-*) install_termux_runtime "$command" "$url"; continue ;;
    esac
    case "$mode" in
        file) ;;
        tar.gz) ensure_runtime_command tar tar ;;
        *)
            printf '%s has unsupported runtime-binary mode: %s\n' "$command" "$mode" >&2
            exit 3
            ;;
    esac

    package_dir="$workspace/packages/runtime-binaries/$command/$version/$platform"
    binary="$package_dir/$command"
    marker="$package_dir/asset.sha256"
    destination="$workspace/bin/$command"
    receipt="$workspace/receipts/runtime-binary-$platform-$command.tsv"
    download="$cache/runtime-binaries/$command-$version-$platform-$sha256"
    safe_destination "$destination"

    current=0
    if [ -x "$binary" ] && [ -f "$marker" ] && grep -Fqx "$sha256" "$marker"; then
        if [ "$mode" != file ] || verify_sha256 "$sha256" "$binary" 2>/dev/null; then
            probe_runtime "$binary"
            current=1
        fi
    fi

    if [ "$current" -eq 0 ]; then
        if [ ! -f "$download" ] || ! verify_sha256 "$sha256" "$download"; then
            ensure_runtime_command curl curl
            temporary_download=$download.tmp.$$
            rm -f "$temporary_download"
            printf '%-24s fetch %s %s for %s\n' "$command" "$source" "$version" "$platform"
            curl -fsSL --retry 2 "$url" -o "$temporary_download"
            verify_sha256 "$sha256" "$temporary_download"
            mv "$temporary_download" "$download"
        fi

        staging="$workspace/packages/runtime-binaries/.$command.staging.$$"
        rm -rf "$staging"
        mkdir -p "$staging"
        case "$mode" in
            file)
                cp "$download" "$staging/$command"
                ;;
            tar.gz)
                unpack="$staging/unpack"
                mkdir -p "$unpack"
                tar -xzf "$download" -C "$unpack"
                [ -f "$unpack/$entrypoint" ] || {
                    printf '%s archive is missing declared entrypoint: %s\n' "$command" "$entrypoint" >&2
                    rm -rf "$staging"
                    exit 3
                }
                cp "$unpack/$entrypoint" "$staging/$command"
                rm -rf "$unpack"
                ;;
        esac
        chmod 0755 "$staging/$command"

        probe_runtime "$staging/$command" || {
            rm -rf "$staging"
            exit 3
        }

        printf '%s\n' "$sha256" > "$staging/asset.sha256"
        mkdir -p "$(dirname -- "$package_dir")"
        rm -rf "$package_dir"
        mv "$staging" "$package_dir"

        {
            printf 'schema\tcatfood-runtime-binary-v1\n'
            printf 'command\t%s\n' "$command"
            printf 'source\t%s\n' "$source"
            printf 'version\t%s\n' "$version"
            printf 'platform\t%s\n' "$platform"
            printf 'url\t%s\n' "$url"
            printf 'sha256\t%s\n' "$sha256"
            printf 'installation_result\tPASS\n'
            printf 'runtime_probe_result\tPASS\n'
            printf 'runtime_probe_evidence\t%s\n' "$probe_output"
        } > "$receipt.tmp.$$"
        mv "$receipt.tmp.$$" "$receipt"
    else
        printf '%-24s current %s %s\n' "$command" "$version" "$platform"
    fi

    expose_runtime "$binary" "$destination"
done < "$manifest"

[ "$matched" -eq 1 ] || {
    printf 'Cat Food runtime-binary manifest has no rows for %s\n' "$platform" >&2
    exit 2
}

printf 'Cat Food runtime binaries are current for %s under %s\n' "$platform" "$workspace"
