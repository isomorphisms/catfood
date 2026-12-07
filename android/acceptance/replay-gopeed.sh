#!/bin/sh
set -eu

# The reissue reuses every input of the historical Android acceptance bundles.
# Only the missing control helper and the packaging provenance are added.
source_root=$(CDPATH='' cd -- "$1" && pwd)
producer_root=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
output=$(CDPATH='' cd -- "$2" && pwd)
source=2be90ca6a9b04b660d34f934874ed898fa1dd200
producer=$(git -C "$producer_root" rev-parse HEAD)
test "$(git -C "$source_root" rev-parse HEAD)" = "$source"
git -C "$source_root" diff --quiet HEAD --
test -z "$(git -C "$source_root" ls-files --others --exclude-standard)"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT HUP INT TERM
sh "$source_root/android/acceptance/build-bundles-v2.sh" "$scratch/original"
for target in phone tablet; do
    case "$target" in phone) abi=armeabi-v7a ;; tablet) abi=arm64-v8a ;; esac
    stage="$scratch/original/stage-$target"
    test "$(cat "$stage/bundle-source-commit")" = "$source"
    grep -Fx "TARGET=$target" "$stage/config.sh" >/dev/null
    grep -Fx "EXPECTED_ABI=$abi" "$stage/config.sh" >/dev/null
    git -C "$source_root" show "$source:gopeed.ysh" > "$stage/payload/catfood/gopeed.ysh"
    printf '%s\n' "$producer" > "$stage/bundle-packaging-commit"
    archive="catfood-gopeed-$target-$source-$producer.tar.gz"
    tar --sort=name --mtime='UTC 2020-01-01' --owner=0 --group=0 --numeric-owner \
        -C "$stage" -czf "$output/$archive" .
    (cd "$output" && sha256sum "$archive" > "$archive.sha256" && sha256sum -c "$archive.sha256")
    # Reopen the exact deliverable in a new directory for the install contract.
    unpack="$scratch/unpacked-$target"
    mkdir "$unpack"
    tar -xzf "$output/$archive" -C "$unpack"
    test "$(cat "$unpack/bundle-source-commit")" = "$source"
    test "$(cat "$unpack/bundle-packaging-commit")" = "$producer"
    grep -Fx "TARGET=$target" "$unpack/config.sh" >/dev/null
    grep -Fx "EXPECTED_ABI=$abi" "$unpack/config.sh" >/dev/null
    for file in gopeed.ysh android/install.sh android/check.sh; do
        git -C "$source_root" show "$source:$file" > "$scratch/expected"
        cmp "$scratch/expected" "$unpack/payload/catfood/$file"
    done

    (
        export CATFOOD_ROOT="$scratch/prefix-$target" CATFOOD_CACHE="$scratch/cache-$target"
        export CATFOOD_TARGET="$target" CATFOOD_DEVICE_ABI="$abi"
        export CATFOOD_TOOLS="$scratch/tools" CATFOOD_ANDROID_DELIVERY="$scratch/delivery"
        export CATFOOD_ANDROID_PACKAGES="$scratch/packages"
        : > "$CATFOOD_TOOLS"
        : > "$CATFOOD_ANDROID_PACKAGES"
        printf 'grease\truntime\tgap:acceptance-fixture\tgap:acceptance-fixture\tisolated-alias-test\n' > "$CATFOOD_ANDROID_DELIVERY"
        installer="$unpack/payload/catfood/android/install.sh"
        sh "$installer" > "$scratch/install.log" 2>&1
        for name in gopeed gdl go_down_load; do
            test ! -e "$CATFOOD_ROOT/bin/$name"
            test ! -L "$CATFOOD_ROOT/bin/$name"
        done
        # Alias installation checks only that an executable YSH is delivered.
        # Use the actual target YSH bytes without executing ARM on the host.
        grease_archive=$(find "$unpack/payload" -maxdepth 1 -name 'grease-*.tar.gz')
        mkdir "$scratch/grease-$target"
        tar -xzf "$grease_archive" -C "$scratch/grease-$target"
        cp "$scratch/grease-$target/bin/ysh" "$CATFOOD_ROOT/bin/ysh"
        test -x "$CATFOOD_ROOT/bin/ysh"
        sh "$installer" > "$scratch/install.log" 2>&1
        cmp "$unpack/payload/catfood/gopeed.ysh" "$CATFOOD_ROOT/bin/gopeed"
        test -x "$CATFOOD_ROOT/bin/gopeed"
        for name in gdl go_down_load; do test "$(readlink "$CATFOOD_ROOT/bin/$name")" = gopeed; done
        rm "$CATFOOD_ROOT/bin/gdl"
        printf '%s\n' 'user-owned' > "$CATFOOD_ROOT/bin/gdl"
        status=0
        sh "$installer" > "$scratch/install.log" 2>&1 || status=$?
        test "$status" -eq 4
        grep -Fx 'user-owned' "$CATFOOD_ROOT/bin/gdl" >/dev/null
    )
    printf 'Extracted %s alias installation contract passed for %s packaged by %s\n' "$target" "$source" "$producer"
done
