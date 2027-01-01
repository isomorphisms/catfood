#!/bin/sh
set -eu

catfood_locale=${CATFOOD_LOCALE:-C.UTF-8}
LANG=$catfood_locale
LC_ALL=$catfood_locale
export LANG LC_ALL

root=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
. "$root/android/target.sh"
target=${CATFOOD_TARGET:-auto}
if [ "$target" = auto ]; then
    if [ "$(uname -s 2>/dev/null)" = Darwin ]; then
        . "$root/macos/target.sh"
        target=$(catfood_detect_macos_target)
    else
        target=$(catfood_detect_target)
    fi
fi
case $target in hetzner) target=cloud ;; esac
case $target in
    phone|c67|tablet) catfood_android_require_device "$target" ;;
    cloud|container) catfood_verify_workbench_target ;;
    termux) printf "%s\n" "Generic Termux has no verified device profile; no provisioning performed" >&2; exit 2 ;;
    macos-arm64)
        # Never enter the Linux/Termux acquisition or compiler build path.
        # The macOS lane owns its preflight, native smoke, and optional feed.
        exec sh "$root/macos/provision.sh"
        ;;
esac

case $target in
    cloud)
        default_workspace=/opt
        termux_target=0
        ;;
    container)
        if [ -w /opt ]; then default_workspace=/opt; else default_workspace=$HOME/opt; fi
        termux_target=0
        ;;
    phone|c67|tablet|termux)
        default_workspace=$HOME/opt
        termux_target=1
        ;;
    *)
        printf 'CATFOOD_TARGET must be phone, c67, tablet, container, cloud, termux, or hetzner; found: %s\n' "$target" >&2
        exit 2
        ;;
esac

CATFOOD_TARGET=$target
export CATFOOD_TARGET
workspace=${CATFOOD_ROOT:-$default_workspace}
cache=${CATFOOD_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/catfood}
oils_version=${CATFOOD_OILS_VERSION:-0.37.0}
oils_sha256=${CATFOOD_OILS_SHA256:-f4d41d20a0523dbcfbd4ba231f82edf25b08d4965d65bc71fcb56666d6743000}

if [ -n "${CATFOOD_PREFIX:-}" ]; then
    prefix=$CATFOOD_PREFIX
elif [ "$(id -u)" -eq 0 ]; then
    prefix=/usr/local
else
    prefix=$HOME/.local
fi

# Android devices are consumers of host-built runtime packages. Keep this exit
# before package managers, compiler bootstraps, repository feeds, and host builds.
case $target in
    phone|c67|tablet)
        case ${CATFOOD_INSTALL_CSVKIT-0} in
            0|1) ;;
            *) printf '%s\n' 'CATFOOD_INSTALL_CSVKIT must be 0 or 1' >&2; exit 2 ;;
        esac
        CATFOOD_ROOT=$workspace sh "$root/android/preserve-shizuku.sh" save
        if [ -n "${CATFOOD_CONFIG_DIR:-}" ]; then
            CATFOOD_CONFIG_DIR=$CATFOOD_CONFIG_DIR sh "$root/import-config.sh"
        fi
        CATFOOD_ROOT=$workspace CATFOOD_CACHE=$cache sh "$root/install-binaries.sh"
        CATFOOD_ROOT=$workspace CATFOOD_TARGET=$target sh "$root/install-lua.sh"
        CATFOOD_ROOT=$workspace CATFOOD_CACHE=$cache CATFOOD_TARGET=$target \
            sh "$root/android/install.sh"
        if [ -z "${CATFOOD_ANDROID_PACKAGES:-}" ] && \
           [ -z "${CATFOOD_ANDROID_DELIVERY:-}" ] && \
           [ -z "${CATFOOD_TOOLS:-}" ]; then
            CATFOOD_ROOT=$workspace CATFOOD_TARGET=$target \
                sh "$root/android/install-crawlspace-bootstrap.sh"
            CATFOOD_ROOT=$workspace sh "$root/android/install-local-clients.sh"
            if [ "${CATFOOD_INSTALL_CSVKIT-0}" = 1 ]; then
                CATFOOD_ROOT=$workspace sh "$root/android/install-csvkit.sh"
            fi
        fi
        if [ "$target" = c67 ]; then
            CATFOOD_ROOT=$workspace sh "$root/android/record-c67-runtime.sh"
        fi
        printf 'cat food %s runtime packages are current under %s\n' "$target" "$workspace"
        exit 0
        ;;
esac

as_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif command -v sudo >/dev/null 2>&1; then
        sudo "$@"
    else
        printf 'cat food needs root or sudo for: %s\n' "$*" >&2
        return 1
    fi
}

install_packages() {
    if [ "${CATFOOD_NO_PACKAGES:-0}" = 1 ]; then
        return 0
    fi

    if [ "$termux_target" -eq 1 ]; then
        command -v pkg >/dev/null 2>&1 || {
            printf '%s\n' 'cat food needs the Termux pkg command' >&2
            exit 127
        }
        pkg install -y bash ca-certificates coreutils curl gawk git grep libiconv lua55 sed tar
    elif command -v apt-get >/dev/null 2>&1; then
        as_root apt-get update
        as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y \
            bash build-essential ca-certificates cmake curl espeak-ng ffmpeg gfortran git \
            libbz2-dev libcurl4-openssl-dev libdeflate-dev libexpat1-dev libffi-dev \
            libgdbm-dev libgmp-dev liblua5.4-dev liblzma-dev libncurses-dev libpcre2-dev libreadline-dev \
            libsqlite3-dev libssl-dev lua5.4 make ninja-build default-jdk-headless perl \
            pkg-config python3-venv python3-yaml rsync tk-dev tmux texinfo unzip uuid-dev vim w3m \
            xz-utils zlib1g-dev
        if [ "${CATFOOD_GREASE_ENGINE:-python2}" = d ]; then
            as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y ldc gawk
        fi
    else
        printf '%s\n' 'cat food: no apt-get; expecting build dependencies to already exist' >&2
    fi
}

install_ysh() {
    if command -v ysh >/dev/null 2>&1 && ysh -c 'echo' >/dev/null 2>&1; then
        return 0
    fi
    command -v curl >/dev/null 2>&1 || { printf '%s\n' 'cat food needs curl to install YSH' >&2; exit 127; }
    command -v sha256sum >/dev/null 2>&1 || { printf '%s\n' 'cat food needs sha256sum to verify YSH' >&2; exit 127; }

    mkdir -p "$cache" "$prefix"
    archive=$cache/oils-for-unix-$oils_version.tar.gz
    source_dir=$cache/oils-for-unix-$oils_version
    url=https://oils.pub/download/oils-for-unix-$oils_version.tar.gz
    if [ ! -f "$archive" ] || ! printf '%s  %s\n' "$oils_sha256" "$archive" | sha256sum -c - >/dev/null 2>&1; then
        rm -f "$archive.tmp"
        curl -fL "$url" -o "$archive.tmp"
        printf '%s  %s\n' "$oils_sha256" "$archive.tmp" | sha256sum -c -
        mv "$archive.tmp" "$archive"
    fi
    rm -rf "$source_dir"
    tar --no-same-owner -xzf "$archive" -C "$cache"
    (
        cd "$source_dir"
        ./configure --prefix "$prefix" --datarootdir="$prefix/share"
        _build/oils.sh
        if [ -w "$prefix" ]; then ./install; else as_root ./install; fi
    )
    "$prefix/bin/ysh" -c 'echo' >/dev/null
}

install_packages
CATFOOD_ROOT=$workspace CATFOOD_CACHE=$cache sh "$root/install-binaries.sh"
CATFOOD_ROOT=$workspace CATFOOD_TARGET=$target sh "$root/install-lua.sh"
if [ "${CATFOOD_INSTALL_YSH:-1}" != 0 ]; then
    install_ysh
fi

if [ -n "${CATFOOD_CONFIG_DIR:-}" ]; then
    CATFOOD_CONFIG_DIR=$CATFOOD_CONFIG_DIR sh "$root/import-config.sh"
fi

PATH=$prefix/bin:$workspace/bin:$PATH
export PATH

if [ "$termux_target" -eq 1 ] && [ "${CATFOOD_BUILD_TOOLS:-0}" = 0 ]; then
    CATFOOD_ROOT=$workspace CATFOOD_DEPTH=${CATFOOD_DEPTH:-12} sh "$root/bootstrap.sh"
    printf 'cat food generic Termux feed is current under %s\n' "$workspace"
else
    CATFOOD_ROOT=$workspace CATFOOD_PREFIX=$prefix \
    CATFOOD_BUILD_TOOLS=${CATFOOD_BUILD_TOOLS:-1} sh "$root/refresh.sh"
fi
