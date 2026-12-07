#!/bin/sh
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
control="$tmp/control checkout"
mkdir -p "$control/android" "$control/ci" "$tmp/runtime/bin" "$tmp/commands"
cp "$root/catfood" "$root/provision.sh" "$root/repository-aliases.tsv" "$control/"
cp "$root/android/target.sh" "$control/android/"
cp "$root/ci/repositories.sh" "$control/ci/"
cp "$root/tests/android-properties.sh" "$tmp/commands/getprop"
chmod +x "$tmp/commands/getprop"
export CATFOOD_GETPROP="$tmp/commands/getprop" CATFOOD_ROOT="$tmp/runtime"
export CATFOOD_TEST_LOG="$tmp/calls"
unset CATFOOD_CONFIG_DIR CATFOOD_ANDROID_PACKAGES CATFOOD_ANDROID_DELIVERY CATFOOD_TOOLS CATFOOD_INSTALL_CSVKIT
for child in android/preserve-shizuku.sh install-binaries.sh install-lua.sh \
    android/install.sh android/install-crawlspace-bootstrap.sh \
    android/install-local-clients.sh android/install-csvkit.sh android/record-c67-runtime.sh; do
    cat > "$control/$child" <<'END_CHILD'
#!/bin/sh
printf '%s\n' "${0##*/}" >> "$CATFOOD_TEST_LOG"
END_CHILD
done
printf '%s\n' existing-csvkit > "$CATFOOD_ROOT/bin/csvcut"
for target in phone c67 tablet; do
    export CATFOOD_TARGET=$target
    : > "$CATFOOD_TEST_LOG"
    sh "$control/catfood" >/dev/null
    grep -Fx install.sh "$CATFOOD_TEST_LOG" >/dev/null
    if grep -Fx install-csvkit.sh "$CATFOOD_TEST_LOG"; then exit 1; fi
    test "$(cat "$CATFOOD_ROOT/bin/csvcut")" = existing-csvkit

    : > "$CATFOOD_TEST_LOG"
    CATFOOD_INSTALL_CSVKIT=1 sh "$control/catfood" >/dev/null
    test "$(grep -Fxc install-csvkit.sh "$CATFOOD_TEST_LOG")" -eq 1
done

: > "$CATFOOD_TEST_LOG"
CATFOOD_INSTALL_CSVKIT=1 CATFOOD_ANDROID_PACKAGES=selected sh "$control/catfood" >/dev/null
if grep -Fx install-csvkit.sh "$CATFOOD_TEST_LOG"; then exit 1; fi

: > "$CATFOOD_TEST_LOG"
if CATFOOD_INSTALL_CSVKIT=maybe sh "$control/catfood" > "$tmp/invalid" 2>&1; then exit 1; fi
grep -F 'CATFOOD_INSTALL_CSVKIT must be 0 or 1' "$tmp/invalid" >/dev/null
test ! -s "$CATFOOD_TEST_LOG"

# A Python 2 command with functioning pip still cannot satisfy this opt-in.
cat > "$tmp/commands/python" <<'END_PYTHON'
#!/bin/sh
case "$*" in
    '-m pip --version') exit 0 ;;
    "-c import sys; sys.exit(sys.version_info[0] != 3)") exit 1 ;;
    *) printf '%s\n' 'unexpected Python invocation' >> "$CATFOOD_TEST_LOG"; exit 2 ;;
esac
END_PYTHON
cat > "$tmp/commands/apt-get" <<'END_APT'
#!/bin/sh
[ "$*" = 'install -y --no-install-recommends python python-pip' ]
END_APT
chmod +x "$tmp/commands/"*
if PATH="$tmp/commands:$PATH" sh "$root/android/install-csvkit.sh" > "$tmp/python2" 2>&1; then exit 1; fi
grep -F 'requires an active Python 3 with pip' "$tmp/python2" >/dev/null
test ! -s "$CATFOOD_TEST_LOG"
test ! -e "$CATFOOD_ROOT/packages/csvkit"
printf '%s\n' 'PASS optional Android csvkit and Python 3 boundary'
