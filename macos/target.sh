#!/bin/sh
# Darwin dispatch is separate from the Android procedure hashed into device receipts.
catfood_verify_macos_target() {
    cf_system=$(uname -s 2>/dev/null || printf '%s\n' unknown)
    cf_machine=$(uname -m 2>/dev/null || printf '%s\n' unknown)
    if [ "$cf_system" != Darwin ] || [ "$cf_machine" != arm64 ]; then
        printf 'macos-arm64 requires observed native Darwin/arm64, found %s/%s\n' "$cf_system" "$cf_machine" >&2
        return 2
    fi
    case ${PREFIX:-}:${TERMUX_VERSION:-} in
        /data/data/com.termux/*:*|*:*?*)
            printf '%s\n' 'Android/Termux identity cannot select a macOS build host' >&2
            return 2
            ;;
    esac
}

catfood_detect_macos_target() {
    if [ "$(uname -m 2>/dev/null)" != arm64 ]; then
        printf '%s\n' 'unsupported macOS Cat Food host architecture (need native arm64)' >&2
        return 2
    fi
    catfood_verify_macos_target || return $?
    printf '%s\n' macos-arm64
}
