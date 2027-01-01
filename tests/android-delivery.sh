#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

# The checked-in manifests must cover the whole current inventory, while
# readiness remains false until every intended Android runtime has a package.
sh "$root/android/check.sh" check >/dev/null
if grep -F 'coreutils' "$root/android/packages.tsv" >/dev/null; then
    printf '%s\n' 'Android package delivery must not require GNU coreutils for SHA-256' >&2
    exit 1
fi
for target in phone tablet; do
    if sh "$root/android/check.sh" ready "$target" >/dev/null 2>&1; then
        printf 'checked-in %s inventory unexpectedly claimed whole-distribution readiness\n' "$target" >&2
        exit 1
    fi
done

# The original preview used the ARM64 wire name "tablet" for a C67 phone.
# Check the distributed inventory before the fixture overrides its paths.
sh "$root/android/check.sh" gaps tablet > "$tmp/sms-tablet"
grep -Fqx 'sms-book-reader-tablet	runtime	gap:package-not-compatible-with-device	tablet' "$tmp/sms-tablet"
for device in phone c67; do
    sh "$root/android/check.sh" gaps "$device" > "$tmp/sms-$device"
    if grep -q '^sms-book-reader' "$tmp/sms-$device"; then
        echo "SMS reader preview rejected on $device" >&2
        exit 1
    fi
done
awk -F '\t' '
    $1=="sms-book-reader-phone" && $2=="armeabi-v7a" && $3==$2 && $9=="7649888908c9735950c8430cf46e662df235962fc8cd2fdc2ba3fca2edf99f9e" {phone++}
    $1=="sms-book-reader-tablet" && $2=="arm64-v8a" && $3==$2 && $9=="e46094231a9b619df23cd778da069bc72acbe7fd47bf0a0ec9ce929902e4f8e6" {c67++}
    END {exit !(phone==1 && c67==1)}
' "$root/android/packages.tsv"
printf '%s\n' 'SMS reader ARM64 preview stays on the C67 phone'

# A targeted request for an incompatible package must fail before provisioning.
sh "$root/android/obligations.sh" build "$tmp/sms-approved.tsv"
sms_digest=$(sha256sum "$tmp/sms-approved.tsv" | awk '{print $1}')
cp "$root/tests/android-properties.sh" "$tmp/sms-getprop"
chmod 0755 "$tmp/sms-getprop"
for denied in sms-book-reader-tablet sms-book-reader-phone unavailable-package; do
    if CATFOOD_TARGET=tablet CATFOOD_DEVICE_ID=synthetic-tablet CATFOOD_GETPROP="$tmp/sms-getprop" \
       CATFOOD_ROOT="$tmp/sms-root" CATFOOD_CACHE="$tmp/sms-cache" CATFOOD_ANDROID_ONLY="$denied" \
       CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$tmp/sms-approved.tsv" \
       CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256="$sms_digest" \
       sh "$root/android/install.sh" > "$tmp/sms-out" 2>&1; then
        echo "targeted install reported success on tablet for $denied" >&2
        exit 1
    fi
    grep -F "$denied is unavailable for device target tablet" "$tmp/sms-out" >/dev/null
    test ! -e "$tmp/sms-root" && test ! -e "$tmp/sms-cache" || exit 1
done

# Inventory additions cannot disappear from Android delivery by omission.
cp "$root/tools.tsv" "$tmp/tools-drift.tsv"
cp "$root/android/delivery.tsv" "$tmp/delivery-drift.tsv"
cp "$root/android/packages.tsv" "$tmp/packages-drift.tsv"
printf '%s\n' 'new-runtime https://github.com/isomorphisms/new-runtime.git main none' >> "$tmp/tools-drift.tsv"
if CATFOOD_TOOLS="$tmp/tools-drift.tsv" \
   CATFOOD_ANDROID_DELIVERY="$tmp/delivery-drift.tsv" \
   CATFOOD_ANDROID_PACKAGES="$tmp/packages-drift.tsv" \
       sh "$root/android/check.sh" check >"$tmp/inventory-drift.out" 2>&1; then
    printf '%s\n' 'an unclassified inventory addition escaped Android coverage checking' >&2
    exit 1
fi
grep -F 'missing declared inventory entry: new-runtime' "$tmp/inventory-drift.out" >/dev/null

source_ref=1111111111111111111111111111111111111111
package_ref=2222222222222222222222222222222222222222
fixture=$tmp/release
bundle=$tmp/bundle
fake_bin=$tmp/bin
backend_log=$tmp/backend.log
app_log=$tmp/app.log
pkg_log=$tmp/pkg.log
mkdir -p "$fixture" "$bundle/lib" "$bundle/data" "$fake_bin"
cp "$root/tests/android-properties.sh" "$fake_bin/getprop"
chmod +x "$fake_bin/getprop"
export CATFOOD_DEVICE_ID=synthetic-a1
export CATFOOD_GETPROP="$fake_bin/getprop"
printf '%s\n' 'direct-dex-fixture' > "$bundle/classes.dex"
printf '%s\n' 'jni-fixture' > "$bundle/lib/libapp.so"
printf '%s\n' 'non-entry-fixture' > "$bundle/data/dependency"
cat > "$bundle/catfood-package.tsv" <<EOF_RECEIPT
target	phone
abi	armeabi-v7a
source_ref	$source_ref
package_ref	$package_ref
EOF_RECEIPT
tar -C "$bundle" -czf "$fixture/app-phone.tar.gz" .
digest=$(sha256sum "$fixture/app-phone.tar.gz" | awk '{print $1}')

cat > "$fake_bin/curl" <<'EOF_CURL'
#!/bin/sh
set -eu
output=
url=
while [ "$#" -gt 0 ]; do
    case $1 in
        -o) shift; output=$1 ;;
        http://*|https://*|file://*) url=$1 ;;
    esac
    shift
done
[ -n "$output" ] && [ -n "$url" ]
case $url in
    https://example.invalid/app-phone.tar.gz) cp "$CATFOOD_TEST_RELEASE/app-phone.tar.gz" "$output" ;;
    file://*) cp "${url#file://}" "$output" ;;
    *) printf 'unexpected fixture URL: %s\n' "$url" >&2; exit 22 ;;
esac
EOF_CURL

cat > "$fake_bin/pkg" <<'EOF_PKG'
#!/bin/sh
set -eu
printf '%s\n' "$*" >> "$CATFOOD_PKG_LOG"
EOF_PKG

cat > "$fake_bin/lua5.5" <<'EOF_LUA'
#!/bin/sh
case ${1:-} in
    -v) printf '%s\n' 'Lua 5.5.1' >&2 ;;
    -e) printf '%s' 'catfood-lua=42' ;;
    *) exit 0 ;;
esac
EOF_LUA
cat > "$fake_bin/luac5.5" <<'EOF_LUAC'
#!/bin/sh
[ "${1:-}" = -p ] && [ -f "${2:-}" ] && exit 0
exit 2
EOF_LUAC

cat > "$fake_bin/idris-arm-backend" <<'EOF_BACKEND'
#!/bin/sh
printf '%s\n' called >> "$CATFOOD_BACKEND_LOG"
exit 99
EOF_BACKEND

cat > "$fake_bin/app_process" <<'EOF_APP_PROCESS'
#!/bin/sh
printf 'CLASSPATH=%s\n' "${CLASSPATH:-}" >> "$CATFOOD_APP_LOG"
printf 'ARGS=%s\n' "$*" >> "$CATFOOD_APP_LOG"
case $* in
    *org.isomorphisms.reddit.RedditCli*url*)
        printf '%s\n' 'https://www.reddit.com/search/?q=computer%20science%20degree%20regret'
        ;;
    *org.isomorphisms.reddit.RedditCli*search*)
        printf '%s\n' 'reddit: missing REDDIT_ACCESS_TOKEN' >&2
        exit 2
        ;;
esac
exit 0
EOF_APP_PROCESS
chmod 0755 "$fake_bin/curl" "$fake_bin/pkg" "$fake_bin/lua5.5" "$fake_bin/luac5.5" "$fake_bin/idris-arm-backend" "$fake_bin/app_process"

# Establish a known-bad experimental backend, then prove package delivery does
# not invoke or depend on it.
if CATFOOD_BACKEND_LOG="$backend_log" "$fake_bin/idris-arm-backend" >/dev/null 2>&1; then
    printf '%s\n' 'known-bad backend fixture unexpectedly passed' >&2
    exit 1
fi
: > "$backend_log"
: > "$pkg_log"

fixture_tools=$tmp/tools.tsv
fixture_delivery=$tmp/delivery.tsv
fixture_packages=$tmp/packages.tsv
fixture_restrictions=$tmp/restrictions.tsv
cat > "$fixture_tools" <<'EOF_TOOLS'
app https://github.com/isomorphisms/app.git main none
idris-arm-backend https://github.com/isomorphisms/idris-arm-backend.git main none
EOF_TOOLS
cat > "$fixture_delivery" <<'EOF_DELIVERY'
# name	role	phone	tablet	note
grease	reference	n/a	n/a	fixture-not-under-test
app	runtime	package:app-phone	gap:not-published	fixture-runtime
idris-arm-backend	host	n/a	n/a	known-bad-experimental-backend
EOF_DELIVERY
cat > "$fixture_packages" <<EOF_PACKAGES
# package	target	abi	mode	source	source_ref	package_ref	url	sha256	command	entrypoint	main_class	jni_library	jni_property	install_requires	termux_packages	runtime_requires	package_requires
app-phone	armeabi-v7a	armeabi-v7a	dex-jni	isomorphisms/app	$source_ref	$package_ref	https://example.invalid/app-phone.tar.gz	$digest	app	classes.dex	org.isomorphisms.app.Main	lib/libapp.so	app.library	curl,sha256sum,tar	curl,catfood-runtime	-	-
EOF_PACKAGES
printf '%s\n' '# package devices reason evidence' > "$fixture_restrictions"
export CATFOOD_ANDROID_RESTRICTIONS="$fixture_restrictions"
fixture_approved=$tmp/fixture-approved.tsv
CATFOOD_TOOLS="$fixture_tools" CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
CATFOOD_ANDROID_PACKAGES="$fixture_packages" \
    sh "$root/android/obligations.sh" build "$fixture_approved"
fixture_approved_sha=$(sha256sum "$fixture_approved" | awk '{print $1}')
export CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$fixture_approved"
export CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256="$fixture_approved_sha"

CATFOOD_TOOLS="$fixture_tools" \
CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
CATFOOD_ANDROID_PACKAGES="$fixture_packages" \
    sh "$root/android/check.sh" ready phone >/dev/null

# Candidate self-consistency is not approval. Missing external material stops
# before the workspace, package manager, or acquisition path is touched.
no_approval_workspace=$tmp/no-approval-workspace
if (
    unset CATFOOD_ANDROID_APPROVED_OBLIGATIONS CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256
    PATH="$fake_bin:$PATH" \
    CATFOOD_TEST_RELEASE="$fixture" \
    CATFOOD_PKG_LOG="$pkg_log" \
    CATFOOD_DEVICE_ABI=armeabi-v7a \
    CATFOOD_TARGET=phone \
    CATFOOD_ROOT="$no_approval_workspace" \
    CATFOOD_CACHE="$tmp/no-approval-cache" \
    CATFOOD_TOOLS="$fixture_tools" \
    CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
    CATFOOD_ANDROID_PACKAGES="$fixture_packages" \
        sh "$root/android/install.sh" >"$tmp/no-approval.out" 2>&1
); then
    printf '%s\n' 'candidate manifests authorized themselves without independent material' >&2
    exit 1
fi
grep -F 'independently approved Android obligations are unavailable; no package effects' \
    "$tmp/no-approval.out" >/dev/null
test ! -e "$no_approval_workspace"
test ! -s "$pkg_log"


previous_root=$root
if [ "$#" != 0 ]; then
    [ "$#" = 2 ] && [ "$1" = --upgrade-from ] && [ -f "$2/android/install.sh" ] || exit 2
    previous_root=$2
fi

# Exercise two independently approved releases in the same installation.
# Neither a clean install nor a legacy link without a v4 receipt covers this.
test_package_upgrade() (
    export CATFOOD_TARGET="$1" CATFOOD_DEVICE_ID="synthetic-$1"
    export CATFOOD_ROOT="$tmp/upgrade $1" CATFOOD_CACHE="$tmp/cache-$1"
    export CATFOOD_TOOLS="$fixture_tools" CATFOOD_ANDROID_DELIVERY="$tmp/delivery-$1.tsv"
    export CATFOOD_ANDROID_PACKAGES="$tmp/packages-$1.tsv"
    export CATFOOD_TEST_RELEASE="$tmp/release-$1" CATFOOD_PKG_LOG="$tmp/pkg-$1"
    export PATH="$fake_bin:$PATH"
    case $1 in
        phone) lane=armeabi-v7a; columns='package:sample\tgap:fixture' ;;
        c67|tablet) lane=arm64-v8a; columns='gap:fixture\tpackage:sample' ;;
    esac
    sed "s/package:app-phone	gap:not-published/$columns/" "$fixture_delivery" > "$CATFOOD_ANDROID_DELIVERY"
    mkdir -p "$CATFOOD_TEST_RELEASE/input/bin" "$CATFOOD_ROOT/bin"
    printf 'preserve me\n' > "$CATFOOD_ROOT/bin/mine"
    receipt=$CATFOOD_ROOT/receipts/$1-sample.tsv
    sample=$CATFOOD_ROOT/bin/sample
    first=3333333333333333333333333333333333333333
    second=4444444444444444444444444444444444444444
    release_fixture() {
        printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$1" > "$CATFOOD_TEST_RELEASE/input/bin/sample"
        printf 'resource-%s\n' "$1" > "$CATFOOD_TEST_RELEASE/input/data"
        tar -C "$CATFOOD_TEST_RELEASE/input" -czf "$CATFOOD_TEST_RELEASE/app-phone.tar.gz" .
        checksum=$(sha256sum "$CATFOOD_TEST_RELEASE/app-phone.tar.gz" | awk '{print $1}')
        printf 'sample\t%s\t%s\tarchive\tisomorphisms/app\t%s\t%s\thttps://example.invalid/app-phone.tar.gz\t%s\tsample\tbin/sample\t-\t-\t-\tcurl,tar\tcatfood-runtime\t-\t-\n' \
            "$lane" "$lane" "$source_ref" "$2" "$checksum" > "$CATFOOD_ANDROID_PACKAGES"
        export CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$tmp/$CATFOOD_TARGET-$1.tsv"
        sh "$root/android/obligations.sh" build "$CATFOOD_ANDROID_APPROVED_OBLIGATIONS"
        CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256=$(sha256sum "$CATFOOD_ANDROID_APPROVED_OBLIGATIONS" | awk '{print $1}')
        export CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256
    }
    candidate_root=$root
    root=$previous_root
    release_fixture original "$first"
    cp "$CATFOOD_ANDROID_PACKAGES" "$tmp/original-packages"
    sh "$root/android/install.sh" > "$tmp/first.out"
    root=$candidate_root
    test "$("$sample")" = original
    original_receipt=$(sha256sum "$receipt" | awk '{print $1}')
    cp "$receipt" "$tmp/previous-receipt"
    # An intermediate approval changes an unrelated host entry. The installed
    # package keeps its old receipt, and the latest prior approval must work.
    if [ "$1" = c67 ]; then
        root=$previous_root
        sed 's/known-bad-experimental-backend/reviewed-host-note/' "$fixture_delivery" |
            sed "s/package:app-phone	gap:not-published/$columns/" > "$CATFOOD_ANDROID_DELIVERY"
        export CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$tmp/intermediate.tsv"
        sh "$root/android/obligations.sh" build "$CATFOOD_ANDROID_APPROVED_OBLIGATIONS"
        CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256=$(sha256sum "$CATFOOD_ANDROID_APPROVED_OBLIGATIONS" | awk '{print $1}')
        test "$CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256" != "$(sha256sum "$tmp/$1-original.tsv" | awk '{print $1}')"
        sh "$root/android/install.sh" > "$tmp/intermediate.out"
        cmp "$tmp/previous-receipt" "$receipt"
        root=$candidate_root
    fi
    export CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS="$CATFOOD_ANDROID_APPROVED_OBLIGATIONS"
    export CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS_SHA256="$CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256"
    release_fixture replacement "$second"
    if sh "$root/android/check.sh" authorize "$receipt" "$1" "$CATFOOD_DEVICE_ID" installation > "$tmp/stale.out" 2>&1; then
        printf '%s\n' 'previous installation was accepted as current' >&2; exit 1
    fi
    : > "$CATFOOD_PKG_LOG"
    old_data=$CATFOOD_ROOT/packages/sample/$first/data
    printf 'altered\n' > "$old_data"
    if sh "$root/android/install.sh" > "$tmp/altered.out" 2>&1; then
        printf '%s\n' 'damaged package was replaced during upgrade' >&2; exit 1
    fi
    grep -F 'installed payload differs from pinned package bytes' "$tmp/altered.out" >/dev/null
    grep -Fx altered "$old_data" >/dev/null
    printf 'resource-original\n' > "$old_data"
    if CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS_SHA256="$CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256" \
        sh "$root/android/install.sh" > "$tmp/wrong-previous.out" 2>&1; then
        printf '%s\n' 'incorrect predecessor policy was accepted' >&2; exit 1
    fi
    # The previous archive can match while its approved runtime differs.
    # Keep the archive identical and supply a real, but inapplicable, policy.
    if [ "$1" = tablet ]; then
        sed 's/catfood-runtime	-	-$/catfood-runtime	command:tar	-/' "$tmp/original-packages" > "$tmp/different-runtime"
        CATFOOD_ANDROID_PACKAGES="$tmp/different-runtime" \
            sh "$root/android/obligations.sh" build "$tmp/different-policy"
        different_sha=$(sha256sum "$tmp/different-policy" | awk '{print $1}')
        if CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS="$tmp/different-policy" \
           CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS_SHA256="$different_sha" \
           sh "$root/android/install.sh" > "$tmp/runtime-drift.out" 2>&1; then
            printf '%s\n' 'changed runtime binding was accepted' >&2; exit 1
        fi
    fi
    if CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256="$CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS_SHA256" \
        sh "$root/android/install.sh" > "$tmp/wrong-next.out" 2>&1; then
        printf '%s\n' 'incorrect replacement policy was accepted' >&2; exit 1
    fi
    test ! -s "$CATFOOD_PKG_LOG"
    test ! -e "$CATFOOD_ROOT/downloads/sample-$checksum"
    cmp "$tmp/previous-receipt" "$receipt"
    test "$("$sample")" = original
    # Force a late device observation failure after the new command appears.
    # A rejected replacement must not strand the old receipt behind a new link.
    if [ "$1" = phone ]; then
        cat > "$tmp/changed-properties" <<'EOF_CHANGED'
#!/bin/sh
if [ "$1" = ro.build.fingerprint ] &&
   [ "$(readlink "$CATFOOD_ROOT/bin/sample")" = "$CATFOOD_ROOT/packages/sample/$NEXT_REF/bin/sample" ]; then
    printf 'changed-after-switch\n'
else
    exec "$ORIGINAL_GETPROP" "$1"
fi
EOF_CHANGED
        chmod +x "$tmp/changed-properties"
        if ORIGINAL_GETPROP="$CATFOOD_GETPROP" NEXT_REF="$second" CATFOOD_GETPROP="$tmp/changed-properties" \
            sh "$root/android/install.sh" > "$tmp/changed-device.out" 2>&1; then
            printf '%s\n' 'changed device accepted during replacement' >&2; exit 1
        fi
        grep -F 'device changed during installation' "$tmp/changed-device.out" >/dev/null
        cmp "$tmp/previous-receipt" "$receipt"
        test "$("$sample")" = original
    fi
    sh "$root/android/install.sh" > "$tmp/replacement.out"
    test "$("$sample")" = replacement
    test "$(cat "$CATFOOD_ROOT/bin/mine")" = 'preserve me'
    test "$(cat "$old_data")" = resource-original
    cmp "$tmp/previous-receipt" "$CATFOOD_ROOT/receipts/history/$1-sample-$original_receipt.tsv"
    grep -Fqx "package_ref	$second" "$receipt"
    sh "$root/android/check.sh" authorize "$receipt" "$1" "$CATFOOD_DEVICE_ID" installation >/dev/null
    cp "$receipt" "$tmp/replacement-receipt"
    unset CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS_SHA256
    sh "$root/android/install.sh" > "$tmp/retry.out"
    grep -q "^sample[[:space:]]*current $second$" "$tmp/retry.out"
    cmp "$tmp/replacement-receipt" "$receipt"
    printf 'Verified successive package releases on synthetic %s\n' "$1"
)
for upgrade_target in phone c67 tablet; do test_package_upgrade "$upgrade_target"; done
if [ "$previous_root" != "$root" ]; then exit 0; fi

# One inventory entry may expose several independently packaged commands.
suite_delivery=$tmp/suite-delivery.tsv
suite_packages=$tmp/suite-packages.tsv
cat > "$suite_delivery" <<'EOF_SUITE_DELIVERY'
# name	role	phone	tablet	note
grease	reference	n/a	n/a	fixture-not-under-test
app	runtime	packages:app-phone,helper-phone	gap:not-published	fixture-command-suite
idris-arm-backend	host	n/a	n/a	known-bad-experimental-backend
EOF_SUITE_DELIVERY
cat > "$suite_packages" <<EOF_SUITE_PACKAGES
# package	target	abi	mode	source	source_ref	package_ref	url	sha256	command	entrypoint	main_class	jni_library	jni_property	install_requires	termux_packages	runtime_requires	package_requires
app-phone	armeabi-v7a	armeabi-v7a	dex-jni	isomorphisms/app	$source_ref	$package_ref	https://example.invalid/app-phone.tar.gz	$digest	app	classes.dex	org.isomorphisms.app.Main	lib/libapp.so	app.library	curl,sha256sum,tar	curl,catfood-runtime	-	-
helper-phone	armeabi-v7a	armeabi-v7a	dex-jni	isomorphisms/app	$source_ref	$package_ref	https://example.invalid/app-phone.tar.gz	$digest	helper	classes.dex	org.isomorphisms.app.Main	lib/libapp.so	app.library	curl,sha256sum,tar	curl,catfood-runtime	-	-
EOF_SUITE_PACKAGES
CATFOOD_TOOLS="$fixture_tools" \
CATFOOD_ANDROID_DELIVERY="$suite_delivery" \
CATFOOD_ANDROID_PACKAGES="$suite_packages" \
    sh "$root/android/check.sh" check >/dev/null

# DEX/JNI metadata becomes a generated shell command. Reject shell syntax in
# every manifest field that is interpolated into that wrapper.
assert_package_manifest_rejected() {
    field=$1
    value=$2
    candidate=$tmp/unsafe-packages-$field.tsv
    awk -F '\t' -v OFS='\t' -v field="$field" -v value="$value" \
        '/^[[:space:]]*($|#)/ { print; next } { $field=value; print }' \
        "$fixture_packages" > "$candidate"
    if CATFOOD_TOOLS="$fixture_tools" \
       CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
       CATFOOD_ANDROID_PACKAGES="$candidate" \
           sh "$root/android/check.sh" check >/dev/null 2>&1; then
        printf 'unsafe Android package field %s unexpectedly passed validation: %s\n' "$field" "$value" >&2
        exit 1
    fi
}
assert_package_manifest_rejected 11 'classes.dex;echo'
assert_package_manifest_rejected 12 'org.isomorphisms.app.Main$Injected'
assert_package_manifest_rejected 13 'lib/libapp.so;echo'
assert_package_manifest_rejected 14 'app.library;echo'
assert_package_manifest_rejected 16 'curl;echo'

# A workspace path is local configuration, not manifest syntax. The installed
# wrapper must preserve it literally instead of embedding it as shell source.
workspace="$tmp/workspace with \$literal"
cache=$tmp/cache
mkdir -p "$workspace/bin" "$workspace/grease/source/bin" "$workspace/Idric" "$cache"
ln -s "$workspace/grease/source/bin/ysh" "$workspace/bin/grease"
ln -s "$workspace/Idric/edric" "$workspace/bin/edric"
cat > "$workspace/bin/az" <<'EOF_OLD_AZ'
#!/bin/sh
# catfood az wrapper
exit 99
EOF_OLD_AZ
chmod 0755 "$workspace/bin/az"

PATH="$fake_bin:$PATH" \
CATFOOD_TEST_RELEASE="$fixture" \
CATFOOD_BACKEND_LOG="$backend_log" \
CATFOOD_APP_LOG="$app_log" \
CATFOOD_PKG_LOG="$pkg_log" \
CATFOOD_APP_PROCESS="$fake_bin/app_process" \
CATFOOD_DEVICE_ABI=armeabi-v7a \
CATFOOD_TARGET=phone \
CATFOOD_ROOT="$workspace" \
CATFOOD_CACHE="$cache" \
CATFOOD_TOOLS="$fixture_tools" \
CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
CATFOOD_ANDROID_PACKAGES="$fixture_packages" \
    sh "$root/android/install.sh" >/dev/null

test ! -e "$workspace/bin/grease"
test ! -L "$workspace/bin/grease"
test ! -e "$workspace/bin/edric"
test ! -L "$workspace/bin/edric"
test ! -e "$workspace/bin/az"
test -x "$workspace/bin/app"
test -f "$workspace/packages/app-phone/$package_ref/classes.dex"
test -f "$workspace/packages/app-phone/$package_ref/lib/libapp.so"
test "$(stat -c '%a' "$workspace/packages/app-phone/$package_ref/classes.dex")" = 444
test "$(stat -c '%a' "$workspace/packages/app-phone/$package_ref/lib/libapp.so")" = 444
test -f "$workspace/receipts/phone-app-phone.tsv"
grep -F '# catfood android dex-jni wrapper' "$workspace/bin/app" >/dev/null
grep -F "source_ref	$source_ref" "$workspace/receipts/phone-app-phone.tsv" >/dev/null
grep -F "package_ref	$package_ref" "$workspace/receipts/phone-app-phone.tsv" >/dev/null
grep -F 'build_result	NOT_VERIFIED' "$workspace/receipts/phone-app-phone.tsv" >/dev/null
grep -F 'package_result	PASS' "$workspace/receipts/phone-app-phone.tsv" >/dev/null
grep -F 'publication_result	PASS' "$workspace/receipts/phone-app-phone.tsv" >/dev/null
grep -F 'installation_result	PASS' "$workspace/receipts/phone-app-phone.tsv" >/dev/null
grep -F 'launch_result	NOT_VERIFIED' "$workspace/receipts/phone-app-phone.tsv" >/dev/null
grep -F 'runtime_result	NOT_VERIFIED' "$workspace/receipts/phone-app-phone.tsv" >/dev/null
grep -F 'emulator_result	NOT_VERIFIED' "$workspace/receipts/phone-app-phone.tsv" >/dev/null
grep -F 'physical_device_result	NOT_VERIFIED' "$workspace/receipts/phone-app-phone.tsv" >/dev/null
CATFOOD_TOOLS="$fixture_tools" \
CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
CATFOOD_ANDROID_PACKAGES="$fixture_packages" \
    sh "$root/android/check.sh" receipt "$workspace/receipts/phone-app-phone.tsv" >/dev/null

receipt_before_retry=$(sha256sum "$workspace/receipts/phone-app-phone.tsv" | awk '{print $1}')
PATH="$fake_bin:$PATH" \
CATFOOD_TEST_RELEASE="$fixture" \
CATFOOD_BACKEND_LOG="$backend_log" \
CATFOOD_APP_LOG="$app_log" \
CATFOOD_PKG_LOG="$pkg_log" \
CATFOOD_APP_PROCESS="$fake_bin/app_process" \
CATFOOD_DEVICE_ABI=armeabi-v7a \
CATFOOD_TARGET=phone \
CATFOOD_ROOT="$workspace" \
CATFOOD_CACHE="$cache" \
CATFOOD_TOOLS="$fixture_tools" \
CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
CATFOOD_ANDROID_PACKAGES="$fixture_packages" \
    sh "$root/android/install.sh" >"$tmp/current-retry.out"
grep "^app-phone[[:space:]]*current $package_ref$" "$tmp/current-retry.out" >/dev/null
test "$(sha256sum "$workspace/receipts/phone-app-phone.tsv" | awk '{print $1}')" = "$receipt_before_retry"

# A package generation is an immutable tree, not merely an entrypoint. A
# changed non-entry dependency must stop the next attempt before package
# management or acquisition, without deleting either the changed bytes or the
# independently retained receipt.
installed_dependency="$workspace/packages/app-phone/$package_ref/data/dependency"
receipt_before=$(sha256sum "$workspace/receipts/phone-app-phone.tsv" | awk '{print $1}')
pkg_before=$(sha256sum "$pkg_log" | awk '{print $1}')
chmod u+w "$installed_dependency"
printf '%s\n' 'mutated-non-entry-fixture' > "$installed_dependency"
chmod 0444 "$installed_dependency"
if PATH="$fake_bin:$PATH" \
   CATFOOD_TEST_RELEASE="$fixture" \
   CATFOOD_BACKEND_LOG="$backend_log" \
   CATFOOD_APP_LOG="$app_log" \
   CATFOOD_PKG_LOG="$pkg_log" \
   CATFOOD_APP_PROCESS="$fake_bin/app_process" \
   CATFOOD_DEVICE_ABI=armeabi-v7a \
   CATFOOD_TARGET=phone \
   CATFOOD_ROOT="$workspace" \
   CATFOOD_CACHE="$cache" \
   CATFOOD_TOOLS="$fixture_tools" \
   CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
   CATFOOD_ANDROID_PACKAGES="$fixture_packages" \
       sh "$root/android/install.sh" >"$tmp/non-entry-mutation.out" 2>&1; then
    printf '%s\n' 'mutated installed non-entry dependency unexpectedly remained current' >&2
    exit 1
fi
grep -F 'installed content or approved obligation failed revalidation; no package effects' \
    "$tmp/non-entry-mutation.out" >/dev/null
grep -Fx 'mutated-non-entry-fixture' "$installed_dependency" >/dev/null
test "$(sha256sum "$workspace/receipts/phone-app-phone.tsv" | awk '{print $1}')" = "$receipt_before"
test "$(sha256sum "$pkg_log" | awk '{print $1}')" = "$pkg_before"

# Restore the fixture bytes for the independent receipt-validation mutations
# below. This is test teardown, not installer repair.
chmod u+w "$installed_dependency"
printf '%s\n' 'non-entry-fixture' > "$installed_dependency"
chmod 0444 "$installed_dependency"

assert_receipt_rejected() {
    name=$1
    expected=$2
    candidate=$3
    if CATFOOD_TOOLS="$fixture_tools" \
       CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
       CATFOOD_ANDROID_PACKAGES="$fixture_packages" \
           sh "$root/android/check.sh" receipt "$candidate" >"$tmp/$name.out" 2>&1; then
        printf 'invalid evidence receipt unexpectedly passed: %s\n' "$name" >&2
        exit 1
    fi
    grep -F "$expected" "$tmp/$name.out" >/dev/null
}

rewrite_receipt() {
    field=$1
    value=$2
    output=$3
    awk -F '\t' -v OFS='\t' -v field="$field" -v value="$value" \
        '$1 == field { $2=value } { print }' \
        "$workspace/receipts/phone-app-phone.tsv" > "$output"
}

# Evidence stages are mandatory and cannot be promoted through another stage.
missing_stage_receipt=$tmp/missing-stage-receipt.tsv
grep -v '^launch_result	' "$workspace/receipts/phone-app-phone.tsv" > "$missing_stage_receipt"
assert_receipt_rejected missing-stage 'missing required field: launch_result' "$missing_stage_receipt"

promoted_runtime_receipt=$tmp/promoted-runtime-receipt.tsv
sed \
    -e 's/^runtime_result	NOT_VERIFIED$/runtime_result	PASS/' \
    -e 's/^runtime_evidence	-$/runtime_evidence	package-was-installed/' \
    "$workspace/receipts/phone-app-phone.tsv" > "$promoted_runtime_receipt"
assert_receipt_rejected promoted-runtime 'runtime PASS requires launch PASS' "$promoted_runtime_receipt"

rewrite_receipt package_lane arm64-v8a "$tmp/wrong-identity.tsv"
assert_receipt_rejected wrong-identity 'package_lane does not match packages.tsv' "$tmp/wrong-identity.tsv"
rewrite_receipt build_result PENDING "$tmp/invalid-result.tsv"
assert_receipt_rejected invalid-result 'invalid build_result: PENDING' "$tmp/invalid-result.tsv"
rewrite_receipt build_evidence build.log "$tmp/unverified-with-evidence.tsv"
assert_receipt_rejected unverified-with-evidence \
    'build_evidence must be - when build_result is NOT_VERIFIED' "$tmp/unverified-with-evidence.tsv"
rewrite_receipt installation_evidence - "$tmp/pass-without-evidence.tsv"
assert_receipt_rejected pass-without-evidence \
    'installation_evidence must identify evidence' "$tmp/pass-without-evidence.tsv"
rewrite_receipt package_evidence sha256:bad "$tmp/wrong-package-evidence.tsv"
assert_receipt_rejected wrong-package-evidence \
    'package PASS must cite the declared SHA-256' "$tmp/wrong-package-evidence.tsv"
rewrite_receipt publication_evidence https://example.invalid/other "$tmp/wrong-publication-evidence.tsv"
assert_receipt_rejected wrong-publication-evidence \
    'publication PASS must cite the declared URL' "$tmp/wrong-publication-evidence.tsv"

sed \
    -e 's/^package_result	PASS$/package_result	FAIL/' \
    -e 's/^package_evidence	.*$/package_evidence	package-check-failed/' \
    "$workspace/receipts/phone-app-phone.tsv" > "$tmp/promoted-installation.tsv"
assert_receipt_rejected promoted-installation \
    'installation PASS requires package PASS' "$tmp/promoted-installation.tsv"

sed \
    -e 's/^installation_result	PASS$/installation_result	FAIL/' \
    -e 's|^installation_evidence	.*$|installation_evidence	installation-failed|' \
    -e 's/^launch_result	NOT_VERIFIED$/launch_result	PASS/' \
    -e 's/^launch_evidence	-$/launch_evidence	launch.log/' \
    "$workspace/receipts/phone-app-phone.tsv" > "$tmp/promoted-launch.tsv"
assert_receipt_rejected promoted-launch 'launch PASS requires installation PASS' "$tmp/promoted-launch.tsv"

sed \
    -e 's/^physical_device_result	NOT_VERIFIED$/physical_device_result	PASS/' \
    -e 's/^physical_device_evidence	-$/physical_device_evidence	device.log/' \
    "$workspace/receipts/phone-app-phone.tsv" > "$tmp/promoted-device.tsv"
assert_receipt_rejected promoted-device \
    'emulator/physical-device PASS requires runtime PASS' "$tmp/promoted-device.tsv"

cp "$workspace/receipts/phone-app-phone.tsv" "$tmp/unknown-field.tsv"
printf 'combined_success\tPASS\n' >> "$tmp/unknown-field.tsv"
assert_receipt_rejected unknown-field 'unknown field: combined_success' "$tmp/unknown-field.tsv"

rewrite_receipt schema catfood-android-evidence-v0 "$tmp/old-schema.tsv"
assert_receipt_rejected old-schema 'unsupported schema: catfood-android-evidence-v0' "$tmp/old-schema.tsv"
cp "$workspace/receipts/phone-app-phone.tsv" "$tmp/duplicate-field.tsv"
printf 'runtime_result\tPASS\n' >> "$tmp/duplicate-field.tsv"
assert_receipt_rejected duplicate-field 'duplicate field: runtime_result' "$tmp/duplicate-field.tsv"
rewrite_receipt package absent-phone "$tmp/unknown-package.tsv"
assert_receipt_rejected unknown-package \
    'package is not declared in packages.tsv: absent-phone' "$tmp/unknown-package.tsv"
grep -Fx 'install -y catfood-runtime' "$pkg_log" >/dev/null
if grep -F 'install -y curl' "$pkg_log" >/dev/null; then
    printf '%s\n' 'Android delivery reinstalled an already available curl command' >&2
    exit 1
fi
test ! -s "$backend_log"
CATFOOD_APP_LOG="$app_log" CATFOOD_APP_PROCESS="$fake_bin/app_process" \
    "$workspace/bin/app" fixture-argument
grep -F "CLASSPATH=$workspace/packages/app-phone/$package_ref/classes.dex" "$app_log" >/dev/null
grep -F 'ARGS=-Dapp.library=' "$app_log" >/dev/null
grep -F 'runtime_result	NOT_VERIFIED' "$workspace/receipts/phone-app-phone.tsv" >/dev/null
grep -F 'physical_device_result	NOT_VERIFIED' "$workspace/receipts/phone-app-phone.tsv" >/dev/null

# The installed Reddit physical acceptance promotes only launch/runtime/device
# evidence after executing the stable command and checking the exact install receipt.
reddit_tools=$tmp/reddit-tools.tsv
reddit_delivery=$tmp/reddit-delivery.tsv
reddit_packages=$tmp/reddit-packages.tsv
cat > "$reddit_tools" <<'EOF_REDDIT_TOOLS'
reddit https://github.com/isomorphisms/app.git main none
EOF_REDDIT_TOOLS
cat > "$reddit_delivery" <<'EOF_REDDIT_DELIVERY'
# name	role	phone	tablet	note
grease	reference	n/a	n/a	fixture-not-under-test
reddit	runtime	package:reddit-phone	gap:not-under-test	fixture-reddit
EOF_REDDIT_DELIVERY
cat > "$reddit_packages" <<EOF_REDDIT_PACKAGES
# package	target	abi	mode	source	source_ref	package_ref	url	sha256	command	entrypoint	main_class	jni_library	jni_property	install_requires	termux_packages	runtime_requires	package_requires
reddit-phone	armeabi-v7a	armeabi-v7a	dex-jni	isomorphisms/app	$source_ref	$package_ref	https://example.invalid/app-phone.tar.gz	$digest	reddit	classes.dex	org.isomorphisms.reddit.RedditCli	lib/libapp.so	reddit.library	curl,sha256sum,tar	-	-	-
EOF_REDDIT_PACKAGES
reddit_approved=$tmp/reddit-approved.tsv
CATFOOD_TOOLS="$reddit_tools" CATFOOD_ANDROID_DELIVERY="$reddit_delivery" \
CATFOOD_ANDROID_PACKAGES="$reddit_packages" \
    sh "$root/android/obligations.sh" build "$reddit_approved"
export CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$reddit_approved"
export CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256
CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256=$(sha256sum "$reddit_approved" | awk '{print $1}')

reddit_workspace=$tmp/reddit-workspace
mkdir -p "$reddit_workspace"
PATH="$fake_bin:$PATH" \
CATFOOD_TEST_RELEASE="$fixture" \
CATFOOD_APP_PROCESS="$fake_bin/app_process" \
CATFOOD_DEVICE_ABI=armeabi-v7a \
CATFOOD_TARGET=phone \
CATFOOD_ROOT="$reddit_workspace" \
CATFOOD_CACHE="$tmp/reddit-cache" \
CATFOOD_TOOLS="$reddit_tools" \
CATFOOD_ANDROID_DELIVERY="$reddit_delivery" \
CATFOOD_ANDROID_PACKAGES="$reddit_packages" \
    sh "$root/android/install.sh" >/dev/null

CATFOOD_TARGET=phone \
CATFOOD_ROOT="$reddit_workspace" \
CATFOOD_GETPROP="$fake_bin/getprop" \
CATFOOD_APP_PROCESS="$fake_bin/app_process" \
CATFOOD_REDDIT_EVIDENCE="$tmp/reddit-evidence" \
CATFOOD_TOOLS="$reddit_tools" \
CATFOOD_ANDROID_DELIVERY="$reddit_delivery" \
CATFOOD_ANDROID_PACKAGES="$reddit_packages" \
    sh "$root/android/acceptance/reddit-installed.sh" >/dev/null

reddit_physical_receipt="$tmp/reddit-evidence/phone-reddit-physical.tsv"
test -f "$reddit_physical_receipt"
grep -F 'launch_result	NOT_VERIFIED' "$reddit_physical_receipt" >/dev/null
grep -F 'runtime_result	NOT_VERIFIED' "$reddit_physical_receipt" >/dev/null
grep -F 'physical_device_result	NOT_VERIFIED' "$reddit_physical_receipt" >/dev/null
grep -F 'emulator_result	NOT_VERIFIED' "$reddit_physical_receipt" >/dev/null
test -f "$tmp/reddit-evidence/execution.tsv"
grep -F 'schema	catfood-execution-observation-v1' "$tmp/reddit-evidence/execution.tsv" >/dev/null
grep -F 'scope	synthetic' "$tmp/reddit-evidence/execution.tsv" >/dev/null
grep -F 'launch_observation	PASS' "$tmp/reddit-evidence/execution.tsv" >/dev/null
grep -F 'runtime_observation	PASS' "$tmp/reddit-evidence/execution.tsv" >/dev/null
grep -F 'acceptance_authorization	NOT_VERIFIED' "$tmp/reddit-evidence/execution.tsv" >/dev/null
CATFOOD_TOOLS="$reddit_tools" \
CATFOOD_ANDROID_DELIVERY="$reddit_delivery" \
CATFOOD_ANDROID_PACKAGES="$reddit_packages" \
    sh "$root/android/check.sh" receipt "$reddit_physical_receipt" >/dev/null

# The normal device provisioner must enter the same runtime-only path. It may
# install manifest-declared commodity Termux packages, but it must not clone
# sources, bootstrap a compiler/toolchain, or use a compiler backend.
for forbidden in git make clang cmake javac gradle d8; do
    cat > "$fake_bin/$forbidden" <<'EOF_FORBIDDEN'
#!/bin/sh
printf '%s\n' "$0 $*" >> "$CATFOOD_BACKEND_LOG"
exit 98
EOF_FORBIDDEN
    chmod 0755 "$fake_bin/$forbidden"
done
: > "$backend_log"
: > "$pkg_log"

. "$root/tests/runtime-binary-fixture.sh"
catfood_runtime_fixture "$tmp/runtime-binary-fixture" arm

provision_workspace=$tmp/provision-workspace
export CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$fixture_approved"
export CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256="$fixture_approved_sha"
PATH="$fake_bin:$PATH" \
CATFOOD_TEST_RELEASE="$fixture" \
CATFOOD_BACKEND_LOG="$backend_log" \
CATFOOD_APP_LOG="$app_log" \
CATFOOD_PKG_LOG="$pkg_log" \
CATFOOD_APP_PROCESS="$fake_bin/app_process" \
CATFOOD_DEVICE_ABI=armeabi-v7a \
CATFOOD_TARGET=phone \
CATFOOD_ROOT="$provision_workspace" \
CATFOOD_CACHE="$tmp/provision-cache" \
CATFOOD_TOOLS="$fixture_tools" \
CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
CATFOOD_ANDROID_PACKAGES="$fixture_packages" \
    sh "$root/provision.sh" >/dev/null
test -x "$provision_workspace/bin/app"
test "$("$provision_workspace/bin/jq" --version)" = "jq-9.8.7"
test "$("$provision_workspace/bin/mlr" --version)" = "mlr 9.8.7"
grep -Fx 'install -y catfood-runtime' "$pkg_log" >/dev/null
if grep -F 'install -y curl' "$pkg_log" >/dev/null; then
    printf '%s\n' 'Android provisioner reinstalled an already available curl command' >&2
    exit 1
fi
test "$(cat "$CATFOOD_TEST_TERMUX_LOG")" = "$(printf 'install -y jq\ninstall -y miller')"
test ! -s "$backend_log"
if find "$provision_workspace" -type d -name .git -print -quit | grep . >/dev/null; then
    printf '%s\n' 'Android provisioner created a source checkout' >&2
    exit 1
fi

# A missing deliverable remains an explicit gap and blocks readiness, but the
# installer still refuses to repair it through a source build fallback.
missing_delivery=$tmp/missing-delivery.tsv
empty_packages=$tmp/empty-packages.tsv
cat > "$missing_delivery" <<'EOF_MISSING'
# name	role	phone	tablet	note
grease	reference	n/a	n/a	fixture-not-under-test
app	runtime	gap:not-published	gap:not-published	fixture-runtime
idris-arm-backend	host	n/a	n/a	known-bad-experimental-backend
EOF_MISSING
head -n 1 "$fixture_packages" > "$empty_packages"
if CATFOOD_TOOLS="$fixture_tools" \
   CATFOOD_ANDROID_DELIVERY="$missing_delivery" \
   CATFOOD_ANDROID_PACKAGES="$empty_packages" \
       sh "$root/android/check.sh" ready phone >/dev/null 2>&1; then
    printf '%s\n' 'missing runtime deliverable did not block readiness' >&2
    exit 1
fi
: > "$backend_log"
missing_approved=$tmp/missing-approved.tsv
CATFOOD_TOOLS="$fixture_tools" CATFOOD_ANDROID_DELIVERY="$missing_delivery" \
CATFOOD_ANDROID_PACKAGES="$empty_packages" \
    sh "$root/android/obligations.sh" build "$missing_approved"
export CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$missing_approved"
export CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256
CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256=$(sha256sum "$missing_approved" | awk '{print $1}')
PATH="$fake_bin:$PATH" \
CATFOOD_BACKEND_LOG="$backend_log" \
CATFOOD_DEVICE_ABI=armeabi-v7a \
CATFOOD_TARGET=phone \
CATFOOD_ROOT="$tmp/missing-workspace" \
CATFOOD_CACHE="$tmp/missing-cache" \
CATFOOD_TOOLS="$fixture_tools" \
CATFOOD_ANDROID_DELIVERY="$missing_delivery" \
CATFOOD_ANDROID_PACKAGES="$empty_packages" \
    sh "$root/android/install.sh" > "$tmp/missing.out"
grep -F 'Whole-inventory readiness remains PENDING' "$tmp/missing.out" >/dev/null
grep -F 'No source build fallback was attempted' "$tmp/missing.out" >/dev/null
test ! -s "$backend_log"

# An invalid digest is a package failure, not a reason to build locally.
bad_packages=$tmp/bad-packages.tsv
sed "s/$digest/0000000000000000000000000000000000000000000000000000000000000000/" \
    "$fixture_packages" > "$bad_packages"
bad_approved=$tmp/bad-approved.tsv
CATFOOD_TOOLS="$fixture_tools" CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
CATFOOD_ANDROID_PACKAGES="$bad_packages" \
    sh "$root/android/obligations.sh" build "$bad_approved"
export CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$bad_approved"
export CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256
CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256=$(sha256sum "$bad_approved" | awk '{print $1}')
if PATH="$fake_bin:$PATH" \
   CATFOOD_TEST_RELEASE="$fixture" \
   CATFOOD_PKG_LOG="$pkg_log" \
   CATFOOD_APP_PROCESS="$fake_bin/app_process" \
   CATFOOD_DEVICE_ABI=armeabi-v7a \
   CATFOOD_TARGET=phone \
   CATFOOD_ROOT="$tmp/bad-workspace" \
   CATFOOD_CACHE="$tmp/bad-cache" \
   CATFOOD_TOOLS="$fixture_tools" \
   CATFOOD_ANDROID_DELIVERY="$fixture_delivery" \
   CATFOOD_ANDROID_PACKAGES="$bad_packages" \
       sh "$root/android/install.sh" >/dev/null 2>&1; then
    printf '%s\n' 'bad package digest unexpectedly installed' >&2
    exit 1
fi

printf '%s\n' 'whole-inventory Android delivery architecture passes its fixtures'
