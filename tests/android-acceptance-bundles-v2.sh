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

# Use ai-ci's pinned observation hooks on a disposable runner copy. Linux
# needs /bin/sh for the unmodified Android launcher. The archive supplies
# every installer input, the fixture and its policy. Only properties and
# instrumentation come from the host.
observe_migration() (
    stage=$1
    target=$2
    probe=$3
    expected=$4
    mkdir "$probe"
    cp "$root/tests/android-properties.sh" "$probe/getprop"
    chmod 0755 "$probe/getprop"
    cp "$scratch/observe.inc" "$probe/observe.inc"
    printf 'preserve-%s\n' "$target" > "$probe/unrelated"
    chmod 0751 "$probe/unrelated"
    sed -e 's|^trap cleanup EXIT HUP INT TERM$|. "$AICI_PROBE/observe.inc"|' \
        -e 's/^run_case() {/aici_original_run_case() {/' \
        -e 's|$("$workspace/bin/grease")|$(/bin/sh "$workspace/bin/grease")|' \
        "$stage/run.sh" > "$stage/host.sh"
    cd "$probe"
    status=0
    env -i PATH=/usr/bin:/bin LC_ALL=C TMPDIR="$probe" \
        CATFOOD_GETPROP="$probe/getprop" CATFOOD_TARGET="$target" \
        CATFOOD_DEVICE_ID_FILE="$probe/device-id" CATFOOD_CACHE="$probe/cache" \
        CATFOOD_DEVICE_ID="host-$target" ACCEPTANCE_RECEIPTS="$probe/receipts" \
        AICI_PROBE="$probe" AICI_OPERATION=catfood_legacy_migration AICI_HANDLER=catfood_migration_case \
        timeout 30 /bin/sh "$stage/host.sh" > runner.log 2>&1 || status=$?
    runner_status=0
    if [ "$expected" != 0 ]; then runner_status=1; fi
    test "$status" = "$runner_status" || { cat runner.log >&2; exit 1; }
    awk -F '\t' '$1=="catfood_legacy_migration" {count++; if ($2!="catfood_migration_case") exit 1}
        END {if (count!=1) exit 1}' dispatch
    work=$(cat work)
    workspace="$work/catfood-fixture/positive"
    before="$probe/positive/before"
    for name in R Rscript edric idris2 fieldmouse icu ib-smoke ick ithon osh ysh grease go_down_load gdl; do
        test "$(readlink "$before/$name")" = "$workspace/legacy/$name"
    done
    for name in az abe aa; do
        marker=az
        if [ "$name" = aa ]; then marker=aa; fi
        grep -Fxq "# catfood $marker wrapper" "$before/$name"
    done
    test "$(cat positive/status)" = "$expected"
    if [ "$expected" != 0 ]; then
        # Both known failures must stop before touching the old commands.
        case "$expected" in
            2) grep -Fq 'content.sh' runner.log ;;
            3) grep -Fq 'approved obligations digest does not match' runner.log ;;
            *) exit 1 ;;
        esac
        test ! -e protected
        diff -r --no-dereference "$before" "$workspace/bin"
        exit 0
    fi
    test "$(cat protected/status)" = 4
    for name in R Rscript edric idris2 fieldmouse icu ib-smoke ick ithon osh ysh go_down_load gdl az abe aa; do
        test ! -e "$workspace/bin/$name"
        test ! -L "$workspace/bin/$name"
    done
    launcher="$workspace/bin/grease"
    test "$(readlink "$launcher")" = "$workspace/packages/fixture-$target/4aff20c093bad5a6094ac48a9c8052f36e05a0c1/bin/grease"
    test -x "$launcher"
    printf '156a49f3f61db42daad8fb576fcf9699a60aa3251926bba91d63b13d2e93cc4a  %s\n' "$launcher" | sha256sum -c -
    /bin/sh "$launcher" > actual
    printf 'fixture-pass\n' | cmp - actual
    protected="$work/catfood-fixture/protected/bin"
    printf 'keep\n' | cmp - "$workspace/bin/keep-me"
    printf 'user-owned\n' | cmp - "$protected/grease"
    printf 'preserve-%s\n' "$target" | cmp - unrelated
    for path in "$workspace/bin/user-tool" "$protected/user-tool" "$protected/az"; do
        test ! -L "$path"
        cmp unrelated "$path"
        test "$(stat -c %a "$path")" = 751
    done
    test "$(readlink "$protected/ick")" = "$probe/unrelated"
)

if [ "$#" -eq 1 ]; then
    output=$(CDPATH='' cd -- "$1" && pwd)
    source=$(git -C "$root" rev-parse HEAD)
    scratch=$(mktemp -d)
    trap 'rm -rf "$scratch"' EXIT HUP INT TERM
    curl -fL --retry 3 --retry-delay 2 \
        https://raw.githubusercontent.com/isomorphisms/ai-ci/1231e751431a924376be8873466dd3685ee0f9a5/catfood-upgrade/observe.inc \
        -o "$scratch/observe.inc"
    printf '57ee97d143d22a6191bda2bfb960bccc455d7cb072511c306633017643b8b201  %s\n' "$scratch/observe.inc" | sha256sum -c -
    for target in phone tablet; do
        archive="catfood-$target-acceptance-$source.tar.gz"
        awk -v name="$archive" '
            NR != 1 || NF != 2 || length($1) != 64 || $1 !~ /^[0-9a-f]+$/ || $2 != name {exit 1}
            END {if (NR != 1) exit 1}
        ' "$output/$archive.sha256"
        (cd "$output" && sha256sum -c "$archive.sha256")
        stage="$scratch/$target"
        mkdir "$stage"
        tar -xzf "$output/$archive" -C "$stage"
        git -C "$root" show "$source:android/acceptance/run-v2.sh" > "$scratch/expected"
        cmp "$scratch/expected" "$stage/run.sh"
        test "$(cat "$stage/bundle-source-commit")" = "$source"
        # Both inherited entries and the two migration inputs are TSV.
        awk -F '\t' -v source="$source" '
            NF != 4 {exit 1}
            $1=="catfood_legacy_migration" && $3==source {migration++}
            END {if (migration!=1) exit 1}
        ' "$stage/queue.tsv"
        awk -F '\t' '
            NF != 5 || seen[$1]++ {exit 1}
            NR>1 {
                if ($1 !~ /^[A-Za-z0-9_.-]+$/ || length($4)!=64 || $4 ~ /[^0-9a-f]/) exit 1
                print $4 "  " $1
            }
            END {if (!seen["fixture-policy.tsv"] || !seen["fixture.tar.gz"]) exit 1}
        ' "$stage/payloads.tsv" > "$scratch/payloads.sha256"
        (cd "$stage/payload" && sha256sum -c "$scratch/payloads.sha256")
        grep -Fx "TARGET=$target" "$stage/config.sh" >/dev/null
        case "$target" in phone) abi=armeabi-v7a ;; tablet) abi=arm64-v8a ;; esac
        grep -Fx "EXPECTED_ABI=$abi" "$stage/config.sh" >/dev/null
        for file in gopeed.ysh android/install-local-clients.sh android/install.sh android/check.sh \
            android/target.sh android/obligations.sh android/content.sh android/application-labels.tsv \
            android/application-targets.tsv android/conversation-targets.tsv android/package-restrictions.tsv; do
            test ! -L "$stage/payload/catfood/$file"
            git -C "$root" show "$source:$file" > "$scratch/expected"
            cmp "$scratch/expected" "$stage/payload/catfood/$file"
        done
        sh "$root/tests/android-local-clients.sh" "$stage/payload/catfood"
        observe_migration "$stage" "$target" "$scratch/valid-$target" 0
        content="$stage/payload/catfood/android/content.sh"
        mv "$content" "$scratch/$target-content.sh"
        observe_migration "$stage" "$target" "$scratch/missing-$target" 2
        mv "$scratch/$target-content.sh" "$content"
        printf 'stale\n' >> "$stage/payload/fixture-policy.tsv"
        observe_migration "$stage" "$target" "$scratch/stale-$target" 3
        digest=$(awk '{print $1}' "$output/$archive.sha256")
        printf 'host-migration\t%s\t%s\t%s\tPASS\n' "$target" "$source" "$digest" >> "$scratch/results.tsv"
    done
    cp "$scratch/results.tsv" "$output/migration.tsv"
    cat "$output/migration.tsv"
fi

printf '%s\n' 'corrected Android acceptance bundle contract: PASS'
