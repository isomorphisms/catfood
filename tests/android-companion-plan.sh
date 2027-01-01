#!/bin/sh
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
ref=1111111111111111111111111111111111111111
contract="$tmp/app.tsv"
cat > "$contract" <<'EOF'
schema	catfood-android-application-v1
repository	isomorphismes/wegert
package_id	org.isomorphisms.wegert
launcher_label	zero & infinity
min_sdk	26
packaging	shared
armeabi-v7a	supported
arm64-v8a	supported
EOF
sh "$root/android/plan-build.sh" "$contract" phone "$ref" > "$tmp/a1.tsv"
sh "$root/android/plan-build.sh" "$contract" phone "$ref" > "$tmp/replay.tsv"
cmp "$tmp/a1.tsv" "$tmp/replay.tsv"
grep -Fx 'artifact_kind	device-specific' "$tmp/a1.tsv"
grep -Fx 'packaging	split' "$tmp/a1.tsv"
grep -Fx 'launcher_label	zero & infinity' "$tmp/a1.tsv"
grep -Fx 'phone	MIRO_A1	armeabi-v7a	required	not_run' "$tmp/a1.tsv"
grep -Fx 'c67	MIRO_C67	arm64-v8a	required	not_run' "$tmp/a1.tsv"
sh "$root/android/plan-build.sh" "$contract" c67 "$ref" > "$tmp/c67.tsv"
grep -Fx 'c67	MIRO_C67	arm64-v8a	required	not_run' "$tmp/c67.tsv"
if grep -q '^phone	' "$tmp/c67.tsv"; then
    echo 'reverse A1 obligation invented for C67-only request' >&2; exit 1
fi
grep -Fx 'packaging	split' "$tmp/c67.tsv"
sh "$root/catfood" plan-android-build "$contract" c67 "$ref" > "$tmp/cli.tsv"
cmp "$tmp/c67.tsv" "$tmp/cli.tsv"
sh "$root/catfood" plan-android-build "$contract" c67 "$ref" universal > "$tmp/universal.tsv"
grep -Fx 'artifact_kind	universal' "$tmp/universal.tsv"
grep -Fx 'packaging	shared' "$tmp/universal.tsv"
grep -Fx 'phone	MIRO_A1	armeabi-v7a	required	not_run' "$tmp/universal.tsv"
grep -Fx 'c67	MIRO_C67	arm64-v8a	required	not_run' "$tmp/universal.tsv"
if sh "$root/catfood" plan-android-build "$contract" c67 "$ref" automatic >"$tmp/out" 2>"$tmp/err"; then
    echo 'unknown artifact kind accepted' >&2; exit 1
fi
grep -F 'artifact kind must be device-specific or universal' "$tmp/err"
sed 's/^arm64-v8a	supported$/arm64-v8a	incompatible/' "$contract" > "$tmp/incompatible.tsv"
sh "$root/android/plan-build.sh" "$tmp/incompatible.tsv" phone "$ref" > "$tmp/inc.tsv"
grep -Fx 'c67	MIRO_C67	arm64-v8a	incompatible	not_run' "$tmp/inc.tsv"
sed 's/^arm64-v8a	supported$/arm64-v8a	unknown/' "$contract" > "$tmp/unknown.tsv"
sh "$root/android/plan-build.sh" "$tmp/unknown.tsv" phone "$ref" > "$tmp/blocked.tsv"
grep -Fx 'c67	MIRO_C67	arm64-v8a	blocked	not_run' "$tmp/blocked.tsv"
if [ "$(grep '^contract_sha256	' "$tmp/blocked.tsv")" = "$(grep '^contract_sha256	' "$tmp/a1.tsv")" ]; then
    echo 'changed requirements reused plan identity' >&2; exit 1
fi
reject() {
    expected=$1
    candidate=$2
    if sh "$root/android/plan-build.sh" "$candidate" phone "$ref" >"$tmp/out" 2>"$tmp/err"; then
        echo "invalid $candidate was accepted" >&2; exit 1
    fi
    grep -F "$expected" "$tmp/err"
}
sed 's/^launcher_label\tzero & infinity$/launcher_label\tWegert/' "$contract" > "$tmp/rebrand.tsv"
reject 'launcher identity changed against Cat Food policy' "$tmp/rebrand.tsv"
cp "$contract" "$tmp/duplicate.tsv"
printf 'launcher_label	Wegert\n' >> "$tmp/duplicate.tsv"
reject 'duplicate application contract field' "$tmp/duplicate.tsv"
sed '/^launcher_label	/d' "$contract" > "$tmp/missing.tsv"
reject 'missing application contract field' "$tmp/missing.tsv"
sed 's/^packaging	shared$/packaging	gradle/' "$contract" > "$tmp/bad-shape.tsv"
reject 'packaging must be shared or split' "$tmp/bad-shape.tsv"
sed 's/^arm64-v8a	supported$/arm64-v8a	PASS/' "$contract" > "$tmp/forged.tsv"
reject 'invalid arm64-v8a support decision' "$tmp/forged.tsv"
for pair in "contract:$contract" "incompatible:$tmp/incompatible.tsv" "unknown:$tmp/unknown.tsv"; do
    case "$pair" in contract:*) decision=required ;; *) decision=blocked ;; esac
    "$root/catfood" plan-android-build "${pair#*:}" tablet "$ref" > "$tmp/tablet.tsv"
    grep -Fx "$(printf 'tablet\tTAB_P10\tarm64-v8a\t%s\tnot_run' "$decision")" "$tmp/tablet.tsv"
    if grep -Eq '^(phone|c67)[[:space:]]' "$tmp/tablet.tsv"; then exit 1; fi
done
if "$root/catfood" plan-android-build "$contract" tablet "$ref" universal > "$tmp/out" 2> "$tmp/err"; then
    echo 'tablet was silently joined to a universal phone artifact' >&2; exit 1
fi
test ! -s "$tmp/out"
grep -F 'tablet plans support the device-specific artifact kind only' "$tmp/err"
if "$root/catfood" plan-android-build "$contract" unobserved "$ref" > "$tmp/out" 2> "$tmp/err"; then
    echo 'unknown tablet selector accepted' >&2; exit 1
fi
if sh "$root/android/plan-build.sh" "$contract" phone main >/dev/null 2>&1; then
    echo 'moving application ref was accepted' >&2; exit 1
fi
# Replay through the public entrypoint in two independent checkouts. Registry
# edits in a working tree or index cannot authorize an application rename.
git -c advice.detachedHead=false clone -q --depth 1 --no-local "$root" "$tmp/other"
"$root/catfood" plan-android-build "$contract" phone "$ref" > "$tmp/public.tsv"
"$tmp/other/catfood" plan-android-build "$contract" phone "$ref" > "$tmp/other.tsv"
cmp "$tmp/public.tsv" "$tmp/other.tsv"

# Exercise the FastChat launcher from outside the checkout. Preserve its mode
# in the source archive and keep the tablet plan independent of the phones.
launcher="$tmp/other/catfood"
test -x "$launcher"
git -C "$tmp/other" archive --format=tar -o "$tmp/launcher.tar" HEAD catfood
mkdir "$tmp/packed"
tar -xf "$tmp/launcher.tar" -C "$tmp/packed"
test -x "$tmp/packed/catfood"
cmp "$launcher" "$tmp/packed/catfood"
cat > "$tmp/fastchat.tsv" <<'EOF'
schema	catfood-android-application-v1
repository	isomorphisms/fastchat
package_id	org.isomorphisms.fastchat.diskstreaming.arena
launcher_label	FastChat live disk
min_sdk	26
packaging	split
armeabi-v7a	supported
arm64-v8a	supported
EOF
printf 'tablet\tTAB_P10\tarm64-v8a\trequired\tnot_run\n' > "$tmp/tablet.rows"
printf 'phone\tMIRO_A1\tarmeabi-v7a\trequired\tnot_run\nc67\tMIRO_C67\tarm64-v8a\trequired\tnot_run\n' > "$tmp/phone.rows"
for target in tablet phone; do
    "$launcher" plan-android-build "$tmp/fastchat.tsv" "$target" "$ref" > "$tmp/public.tsv"
    grep -Fx "requested_target	$target" "$tmp/public.tsv"
    grep -Fx "source_sha	$ref" "$tmp/public.tsv"
    grep -Fx 'launcher_label	FastChat live disk' "$tmp/public.tsv"
    sed '1,/^target	device	abi	obligation	acceptance$/d' "$tmp/public.tsv" > "$tmp/actual.rows"
    cmp "$tmp/$target.rows" "$tmp/actual.rows"
done

sed 's/zero & infinity$/Wegert/' "$root/android/application-labels.tsv" > "$tmp/other/android/application-labels.tsv"
if "$tmp/other/catfood" plan-android-build "$tmp/rebrand.tsv" phone "$ref" > "$tmp/out" 2> "$tmp/err"; then
    echo 'uncommitted launcher policy authorized a rebrand' >&2; exit 1
fi
test ! -s "$tmp/out"
grep -F 'policy differs from Cat Food commit' "$tmp/err"
git -C "$tmp/other" restore android/application-labels.tsv
printf '# locally changed target material\n' >> "$tmp/other/android/application-targets.tsv"
git -C "$tmp/other" add android/application-targets.tsv
if "$tmp/other/catfood" plan-android-build "$contract" c67 "$ref" > "$tmp/out" 2> "$tmp/err"; then
    echo 'staged target material received committed policy identity' >&2; exit 1
fi
test ! -s "$tmp/out"
grep -F 'policy differs from Cat Food commit' "$tmp/err"

# Restore the policy before removing only the launcher's execute bit.
git -C "$tmp/other" restore --staged --worktree android/application-targets.tsv
chmod a-x "$launcher"
status=0
"$launcher" plan-android-build "$tmp/fastchat.tsv" tablet "$ref" > "$tmp/out" 2> "$tmp/err" || status=$?
test "$status" -eq 126
test ! -s "$tmp/out"
printf '%s\n' 'Cat Food companion plan contract: PASS (synthetic only)'
