#!/bin/sh
set -eu
root=${CATFOOD_TEST_SUBJECT_ROOT:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)}
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT HUP INT TERM
mkdir -p "$temporary/bin" "$temporary/home"
fake_bin=$temporary/bin
cp "$root/tests/android-properties.sh" "$fake_bin/getprop"
cat > "$fake_bin/uname" <<'EOF'
#!/bin/sh
case $1 in
    -m) printf '%s\n' "${CATFOOD_TEST_ARCH:-aarch64}" ;;
    -s) printf '%s\n' "${CATFOOD_TEST_SYSTEM:-Linux}" ;;
    *) exit 2 ;;
esac
EOF
chmod +x "$fake_bin/getprop" "$fake_bin/uname"
probe() {
    env HOME="$temporary/home" PREFIX=/data/data/com.termux/files/usr TERMUX_VERSION=0.118.3 \
        PATH="$fake_bin:$PATH" CATFOOD_TARGET=auto "$@" sh "$root/catfood" --target
}
expect() {
    expected=$1; shift
    actual=$(probe "$@")
    [ "$actual" = "$expected" ] || { printf 'expected %s, found %s\n' "$expected" "$actual" >&2; exit 1; }
}
reject() {
    diagnostic=$1; shift
    if probe "$@" >"$temporary/out" 2>"$temporary/err"; then
        printf '%s\n' 'inconsistent identity unexpectedly accepted' >&2; exit 1
    fi
    grep -F "$diagnostic" "$temporary/err" >/dev/null
}
expect phone CATFOOD_TEST_ARCH=armv7l CATFOOD_TEST_DEVICE= CATFOOD_TEST_MODEL='MIRO A1' CATFOOD_TEST_ABI=armeabi-v7a
expect c67 CATFOOD_TEST_ARCH=aarch64 CATFOOD_TEST_DEVICE=Miro_C67 CATFOOD_TEST_MODEL='Miro C67' CATFOOD_TEST_ABI=arm64-v8a
expect tablet CATFOOD_TEST_ARCH=aarch64 CATFOOD_TEST_DEVICE=TAB_P10_ROW CATFOOD_TEST_MODEL=TAB_P10 CATFOOD_TEST_ABI=arm64-v8a
expect termux CATFOOD_TEST_ARCH=aarch64 CATFOOD_TEST_DEVICE=Other CATFOOD_TEST_MODEL=Other CATFOOD_TEST_ABI=arm64-v8a
expect termux CATFOOD_TEST_ARCH=armv7l CATFOOD_TEST_DEVICE=Other CATFOOD_TEST_MODEL=Other CATFOOD_TEST_ABI=armeabi-v7a
expect termux CATFOOD_TEST_ARCH=aarch64 CATFOOD_TEST_DEVICE= CATFOOD_TEST_MODEL= CATFOOD_TEST_ABI=
reject 'conflicting Android identity' CATFOOD_TEST_DEVICE=Miro_C67 CATFOOD_TEST_MODEL=TAB_P10 CATFOOD_TEST_ABI=arm64-v8a
reject 'conflicting Android identity' CATFOOD_TEST_DEVICE=Miro_C67 CATFOOD_TEST_MODEL=Unknown CATFOOD_TEST_ABI=arm64-v8a
reject 'identity/ABI mismatch' CATFOOD_TEST_DEVICE=Miro_C67 CATFOOD_TEST_MODEL='Miro C67' CATFOOD_TEST_ABI=armeabi-v7a
reject 'target mismatch' CATFOOD_TARGET=tablet CATFOOD_TEST_DEVICE=Miro_C67 CATFOOD_TEST_MODEL='Miro C67' CATFOOD_TEST_ABI=arm64-v8a
reject 'target mismatch' CATFOOD_TARGET=c67 CATFOOD_TEST_DEVICE=TAB_P10_ROW CATFOOD_TEST_MODEL=TAB_P10 CATFOOD_TEST_ABI=arm64-v8a
reject 'unknown Android identity' CATFOOD_TARGET=tablet CATFOOD_TEST_DEVICE=Other CATFOOD_TEST_MODEL=Other CATFOOD_TEST_ABI=arm64-v8a
reject 'cannot be selected as a build workbench' CATFOOD_TARGET=cloud
expect c67 CATFOOD_TARGET=c67 CATFOOD_TEST_DEVICE=Miro_C67 CATFOOD_TEST_MODEL='Miro C67' CATFOOD_TEST_ABI=arm64-v8a
[ "$(sh "$root/catfood" classify-android-target '' 'MIRO A1' armeabi-v7a)" = phone ]
[ "$(CATFOOD_TARGET=tablet sh "$root/catfood" classify-android-target Miro_C67 'Miro C67' arm64-v8a)" = c67 ]
if sh "$root/catfood" classify-android-target Miro_C67 TAB_P10 arm64-v8a >"$temporary/out" 2>"$temporary/err"; then exit 1; fi
grep -F 'conflicting Android identity properties' "$temporary/err" >/dev/null
# Explicit host planning selections work; host absence never proves cloud.
[ "$(CATFOOD_TARGET=container sh "$root/catfood" --target)" = container ]
[ "$(CATFOOD_TARGET=hetzner sh "$root/catfood" --target)" = cloud ]
if PREFIX= TERMUX_VERSION= CATFOOD_TEST_SYSTEM=NetBSD PATH="$fake_bin:$PATH" sh "$root/catfood" --target >"$temporary/out" 2>"$temporary/err"; then exit 1; fi
grep -F 'unsupported automatic Cat Food host' "$temporary/err" >/dev/null
if CATFOOD_TARGET=termux CATFOOD_ROOT="$temporary/untouched" sh "$root/provision.sh" >"$temporary/out" 2>"$temporary/err"; then exit 1; fi
grep -F 'Generic Termux' "$temporary/err" >/dev/null
[ ! -e "$temporary/untouched" ]
printf '%s\n' 'Cat Food device classification and contradictory-override probes pass (synthetic)'

# The C67 support-runtime observation binds the executable digest, not just
# a jq-looking version string or a stale platform receipt.
probe_root=$temporary/c67-probe
. "$root/tests/runtime-binary-fixture.sh"
catfood_runtime_fixture "$temporary/termux" aarch64
export CATFOOD_TARGET=c67 CATFOOD_ROOT="$probe_root" CATFOOD_CACHE="$temporary/c67-cache" CATFOOD_DEVICE_ID=synthetic-c67
sh "$root/install-binaries.sh" >/dev/null
probe_sha=$(sha256sum "$PREFIX/bin/jq" | awk '{print $1}')
sh "$root/android/record-c67-runtime.sh" >/dev/null
grep -Fqx 'package_lane	arm64-v8a' "$probe_root/receipts/c67-runtime.tsv"
grep -Fqx "native_probe_sha256$(printf '\t')$probe_sha" "$probe_root/receipts/c67-runtime.tsv"
grep -Fqx 'scope	synthetic' "$probe_root/receipts/c67-runtime.tsv"
printf '\n# changed executable\n' >> "$PREFIX/bin/jq"
if sh "$root/android/record-c67-runtime.sh" >"$temporary/digest.out" 2>&1; then
    printf '%s\n' 'C67 runtime observation accepted a changed executable' >&2; exit 1
fi
grep -F 'runtime executable differs from its installation receipt' "$temporary/digest.out" >/dev/null

# Query the checked-in MIRO policy without an Android user, package manager or settings service.
for target in phone c67; do
    for tier in safe attention aggressive; do
        "$root/catfood" quiet plan "$target" "$tier" > "$temporary/$target-$tier.tsv"
    done
    "$root/catfood" quiet plan "$target" > "$temporary/default-plan.tsv"
    cmp "$temporary/default-plan.tsv" "$temporary/$target-attention.tsv"
done
for tier in safe attention aggressive; do
    plan=$temporary/c67-$tier.tsv
    cmp "$temporary/phone-$tier.tsv" "$plan"
    awk -F '\t' '
        NR == 1 { next }
        NF != 4 || seen[$3]++ { exit 1 }
        $3 == "com.amazon.mShop.android.shopping" && $4 == "preserve" { protected=1 }
        $1 == "setting" && $4 == 0 { settings++ }
        $1 == "service" && $3 == "notification/do-not-disturb" && $4 == "enabled" { dnd=1 }
        END { if (!protected || settings != 4 || !dnd) exit 1 }
    ' "$plan"
done
for package in us.sliide.harp com.particlenews.newsbreak com.huub.flamingo; do
    if grep -F "$package" "$temporary/c67-safe.tsv" >/dev/null; then exit 1; fi
    grep -Fx "package	attention	$package	uninstall-for-user" "$temporary/c67-attention.tsv" >/dev/null
done
if "$root/catfood" quiet plan tablet || "$root/catfood" quiet plan c67 other; then exit 1; fi
printf '%s\n' 'MIRO first-run policy tier and protected-package checks pass'

# Refusal must precede package acquisition even for a recognized phone.
cat > "$fake_bin/sh" <<'EOF'
#!/bin/sh
case ${1:-} in
    */ensure-transfer-support.sh) touch "$CATFOOD_TEST_SUPPORT_CALLED"; exit 90 ;;
esac
exec /bin/sh "$@"
EOF
chmod +x "$fake_bin/sh"
if env PREFIX=/data/data/com.termux/files/usr PATH="$fake_bin:$PATH" CATFOOD_TARGET=phone \
    CATFOOD_ROOT="$temporary/outside/not-created" CATFOOD_TEST_SUPPORT_CALLED="$temporary/support-called" \
    sh "$root/catfood" ensure-grease > "$temporary/private.out" 2> "$temporary/private.err"; then
    echo 'invalid Grease destination accepted' >&2; exit 1
fi
grep -F 'Termux-private storage' "$temporary/private.err" >/dev/null
test ! -e "$temporary/support-called"
test ! -e "$temporary/outside/not-created"

. "$root/android/target.sh"
mkdir -p "$temporary/private/user files" "$temporary/public"
ln -s "$temporary/private" "$temporary/private-alias"
ln -s "$temporary/public" "$temporary/private/shared"
ln -s "$temporary/missing" "$temporary/private/dangling"
result=$(catfood_android_private_root "$temporary/private" "$temporary/private-alias/user files/opt/bin")
test "$result" = "$temporary/private/user files/opt/bin"
test ! -e "$result"
for requested in "$temporary/private/shared/new" "$temporary/private/dangling/new" "$temporary/public"; do
    if catfood_android_private_root "$temporary/private" "$requested" > "$temporary/resolved"; then
        echo 'nonprivate runtime root accepted' >&2; exit 1
    fi
    test ! -s "$temporary/resolved"
done
