#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=${TMPDIR:-/tmp}/catfood-runtime-binaries-test.$$
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/assets/miller-9.8.7-linux-amd64" "$tmp/work" "$tmp/cache"

cat > "$tmp/assets/jq" <<'EOF'
#!/bin/sh
case "${1:-}" in
    --version) printf '%s\n' 'jq-9.8.7' ;;
    *) printf '%s\n' '{"ok":true}' ;;
esac
EOF
chmod +x "$tmp/assets/jq"

cat > "$tmp/assets/miller-9.8.7-linux-amd64/mlr" <<'EOF'
#!/bin/sh
case "${1:-}" in
    --version) printf '%s\n' 'mlr 9.8.7' ;;
    *) printf '%s\n' 'a=1' ;;
esac
EOF
chmod +x "$tmp/assets/miller-9.8.7-linux-amd64/mlr"
printf '%s\n' test > "$tmp/assets/miller-9.8.7-linux-amd64/README.md"
tar -czf "$tmp/assets/miller.tar.gz" -C "$tmp/assets" miller-9.8.7-linux-amd64

jq_sha=$(sha256sum "$tmp/assets/jq" | awk '{print $1}')
mlr_sha=$(sha256sum "$tmp/assets/miller.tar.gz" | awk '{print $1}')
manifest="$tmp/runtime-binaries.tsv"
tab=$(printf '\t')
{
    printf '# command\tsource\tversion\tplatform\tmode\turl\tsha256\tentrypoint\tprobe_arg\tprobe_contains\n'
    printf 'jq\tfixture/jq\t9.8.7\tlinux-x86_64\tfile\tfile://%s\t%s\t-\t--version\t9.8.7\n'         "$tmp/assets/jq" "$jq_sha"
    printf 'mlr\tfixture/miller\t9.8.7\tlinux-x86_64\ttar.gz\tfile://%s\t%s\tmiller-9.8.7-linux-amd64/mlr\t--version\t9.8.7\n'         "$tmp/assets/miller.tar.gz" "$mlr_sha"
} > "$manifest"

CATFOOD_BINARY_PLATFORM=linux-x86_64 CATFOOD_BINARY_MANIFEST="$manifest" CATFOOD_ROOT="$tmp/work" CATFOOD_CACHE="$tmp/cache" sh "$root/install-binaries.sh" >/dev/null

[ "$("$tmp/work/bin/jq" --version)" = "jq-9.8.7" ]
[ "$("$tmp/work/bin/mlr" --version)" = "mlr 9.8.7" ]
grep -Fqx "installation_result${tab}PASS" "$tmp/work/receipts/runtime-binary-linux-x86_64-jq.tsv"
grep -Fqx "runtime_probe_result${tab}PASS" "$tmp/work/receipts/runtime-binary-linux-x86_64-mlr.tsv"

bad="$tmp/bad.tsv"
sed "s/${jq_sha}/0000000000000000000000000000000000000000000000000000000000000000/"     "$manifest" > "$bad"
rm -rf "$tmp/bad-work" "$tmp/bad-cache"
mkdir -p "$tmp/bad-work" "$tmp/bad-cache"
if CATFOOD_BINARY_PLATFORM=linux-x86_64    CATFOOD_BINARY_MANIFEST="$bad"    CATFOOD_ROOT="$tmp/bad-work"    CATFOOD_CACHE="$tmp/bad-cache"    sh "$root/install-binaries.sh" >/dev/null 2>&1; then
    printf '%s\n' 'runtime-binary installer accepted a bad SHA-256' >&2
    exit 1
fi

mkdir -p "$tmp/collision/bin"
printf '#!/bin/sh\nexit 0\n' > "$tmp/collision/bin/jq"
chmod +x "$tmp/collision/bin/jq"
if CATFOOD_BINARY_PLATFORM=linux-x86_64    CATFOOD_BINARY_MANIFEST="$manifest"    CATFOOD_ROOT="$tmp/collision"    CATFOOD_CACHE="$tmp/cache-collision"    sh "$root/install-binaries.sh" >/dev/null 2>&1; then
    printf '%s\n' 'runtime-binary installer overwrote an unowned command' >&2
    exit 1
fi

# Correct printed version with a failed process must stay failed.
failing="$tmp/assets/failing-jq"
printf '#!/bin/sh\nprintf "jq-9.8.7\\n"\nexit 7\n' > "$failing"
failing_sha=$(sha256sum "$failing" | awk '{print $1}')
sed -e "s|$tmp/assets/jq|$failing|" -e "s/$jq_sha/$failing_sha/" "$manifest" > "$tmp/failing.tsv"
if CATFOOD_BINARY_MANIFEST="$tmp/failing.tsv" CATFOOD_ROOT="$tmp/failing-work" CATFOOD_CACHE="$tmp/failing-cache" \
       sh "$root/install-binaries.sh" > "$tmp/failure.log" 2>&1; then
    printf '%s\n' 'runtime-binary installer accepted exit seven with matching version' >&2
    exit 1
fi
grep -F "asset $failing_sha, exit 7" "$tmp/failure.log" >/dev/null
test ! -e "$tmp/failing-work/bin/jq"

. "$root/tests/runtime-binary-fixture.sh"
catfood_runtime_fixture "$tmp/c67" aarch64
export CATFOOD_TARGET=c67
export CATFOOD_BINARY_MANIFEST="$root/runtime-binaries.tsv"
export CATFOOD_ROOT="$tmp/c67-work"
export CATFOOD_CACHE="$tmp/c67-cache"
install_c67() {
    sh "$root/install-binaries.sh"
}
reject_c67() (
    diagnostic=$1; shift
    if env "$@" sh "$root/install-binaries.sh" > "$tmp/c67-failure.log" 2>&1; then
        printf 'expected runtime-binary refusal: %s\n' "$diagnostic" >&2
        exit 1
    fi
    grep -F "$diagnostic" "$tmp/c67-failure.log"
)
reject_c67 'contradicts observed android-aarch64' CATFOOD_BINARY_PLATFORM=linux-aarch64
reject_c67 'requires declared Termux jq and Miller rows' CATFOOD_BINARY_MANIFEST="$manifest"
reject_c67 'needs the declared Termux support package jq' CATFOOD_NO_PACKAGES=1
[ ! -s "$CATFOOD_TEST_TERMUX_LOG" ]
test ! -e "$CATFOOD_ROOT/bin/jq"

install_c67 >/dev/null
[ "$(readlink "$CATFOOD_ROOT/bin/jq")" = "$PREFIX/bin/jq" ]
[ "$(readlink "$CATFOOD_ROOT/bin/mlr")" = "$PREFIX/bin/mlr" ]
expected_package_installs=$(printf 'install -y jq\ninstall -y miller')
[ "$(cat "$CATFOOD_TEST_TERMUX_LOG")" = "$expected_package_installs" ]
c67_receipt=$CATFOOD_ROOT/receipts/runtime-binary-android-aarch64-jq.tsv
cp "$c67_receipt" "$tmp/accepted-c67.tsv"
install_c67 >/dev/null
cmp "$tmp/accepted-c67.tsv" "$c67_receipt"
CATFOOD_TEST_ELF_MACHINE=AArch64 install_c67 >/dev/null
cmp "$tmp/accepted-c67.tsv" "$c67_receipt"
reject_c67 'wrong ELF class or ABI' CATFOOD_TEST_ELF_MACHINE=ARM
reject_c67 'wrong ELF loader: /lib/ld-linux-aarch64.so.1' CATFOOD_TEST_ELF_LOADER=/lib/ld-linux-aarch64.so.1
reject_c67 'version probe exited 7' CATFOOD_TEST_JQ_VERSION_EXIT=7
printf '\n# changed jq package executable\n' >> "$PREFIX/bin/jq"
reject_c67 'package byte verification failed'
cmp "$tmp/accepted-c67.tsv" "$c67_receipt"
[ "$(cat "$CATFOOD_TEST_TERMUX_LOG")" = "$expected_package_installs" ]

printf '%s\n' 'runtime-binary contracts PASS (Linux and modeled Termux)'
