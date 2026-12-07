#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
runner="$root/android/acceptance/run-v2.sh"
builder="$root/android/acceptance/build-bundles-v2.sh"

sh -n "$runner"
sh -n "$builder"

grep -Fq 'parser_mode=osh' "$runner"
grep -Fq 'parser_mode=ysh' "$runner"
grep -Fq 'ln -sf ysh' "$runner"
grep -Fq 'chmod 0444 "$dex" "$library"' "$runner"
grep -Fq '# catfood aa wrapper' "$runner"
grep -Fq 'run_case grease_readable_osh' "$runner"
grep -Fq 'run_case grease_ib_ysh_mapped_index' "$runner"
grep -Fq 'run_case cloud_storage_osh_help' "$runner"

grep -Fq 'c5b69d7fa0ea7672c9b9bf5dbce5367cee31325f' "$builder"
grep -Fq 'a9212ae25d7498ac080ad40e6cadd5b192e596dfdfc726c8f6492ba5c71f780c' "$builder"
grep -Fq 'run-v2.sh' "$builder"

if [ "$#" -eq 1 ]; then
    output=$(CDPATH='' cd -- "$1" && pwd)
    source=$(git -C "$root" rev-parse HEAD)
    scratch=$(mktemp -d)
    trap 'rm -rf "$scratch"' EXIT HUP INT TERM
    for target in phone tablet; do
        archive="catfood-$target-acceptance-$source.tar.gz"
        awk -v name="$archive" '
            NR != 1 || NF != 2 || length($1) != 64 || $1 !~ /^[0-9a-f]+$/ || $2 != name {exit 1}
            END {if (NR != 1) exit 1}
        ' "$output/$archive.sha256"
        (cd "$output" && sha256sum -c "$archive.sha256")
        stage="$scratch/$target"
        mkdir "$stage"
        tar -xzf "$output/$archive" -C "$stage" ./bundle-source-commit ./config.sh \
            ./payload/catfood/gopeed.ysh ./payload/catfood/android/install-local-clients.sh
        test "$(cat "$stage/bundle-source-commit")" = "$source"
        grep -Fx "TARGET=$target" "$stage/config.sh" >/dev/null
        case "$target" in phone) abi=armeabi-v7a ;; tablet) abi=arm64-v8a ;; esac
        grep -Fx "EXPECTED_ABI=$abi" "$stage/config.sh" >/dev/null
        for file in gopeed.ysh android/install-local-clients.sh; do
            git -C "$root" show "$source:$file" > "$scratch/expected"
            cmp "$scratch/expected" "$stage/payload/catfood/$file"
        done
        sh "$root/tests/android-local-clients.sh" "$stage/payload/catfood"
    done
fi

printf '%s\n' 'corrected Android acceptance bundle contract: PASS'
