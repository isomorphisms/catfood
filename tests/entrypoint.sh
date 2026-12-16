#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT HUP INT TERM

fake_bin=$temporary/bin
log=$temporary/commands.tsv
mkdir -p "$fake_bin"

# Check all three states in isolation, including commands that print account data.
auth_bin=$temporary/auth-bin
mkdir "$auth_bin"
for command in dirname awk sh; do
    ln -s "$(command -v "$command")" "$auth_bin/$command"
done
if message=$(PATH=$auth_bin /bin/sh "$root/catfood" doctor github 2>&1); then exit 1; else code=$?; fi
test "$code" -eq 127
test "$message" = 'GitHub CLI missing'
cat > "$auth_bin/gh" <<'EOF'
#!/bin/sh
[ "$*" = 'auth status --hostname github.com' ] || exit 2
printf 'private account output\n'
printf 'private diagnostic\n' >&2
exit "$AUTH_STATUS"
EOF
chmod 0755 "$auth_bin/gh"
if message=$(AUTH_STATUS=1 PATH=$auth_bin /bin/sh "$root/catfood" doctor github 2>&1); then exit 1; else code=$?; fi
test "$code" -eq 1
test "$message" = 'GitHub CLI authentication unavailable for github.com'
if message=$(CATFOOD_ROOT="$temporary/empty" AUTH_STATUS=0 PATH=$auth_bin /bin/sh "$root/catfood" doctor github 2>&1); then exit 1; else code=$?; fi
test "$code" -eq 1
test "$message" = 'Kitchen GitHub transfer recipe missing; run ./catfood github-maintenance install'

cat > "$fake_bin/pkg" <<'EOF'
#!/bin/sh
printf 'pkg\t%s\n' "$*" >> "$CATFOOD_TEST_LOG"
EOF

for forbidden in apt-get sudo; do
    cat > "$fake_bin/$forbidden" <<'EOF'
#!/bin/sh
printf 'forbidden\t%s\n' "$0 $*" >> "$CATFOOD_TEST_LOG"
exit 99
EOF
done
chmod 0755 "$fake_bin/pkg" "$fake_bin/apt-get" "$fake_bin/sudo"

cat > "$fake_bin/lua5.5" <<'EOF'
#!/bin/sh
case ${1:-} in
    -v) printf '%s\n' 'Lua 5.5.1' >&2 ;;
    -e) printf '%s' 'catfood-lua=42' ;;
    *) exit 0 ;;
esac
EOF
cat > "$fake_bin/luac5.5" <<'EOF'
#!/bin/sh
[ "${1:-}" = -p ] && [ -f "${2:-}" ] && exit 0
[ "${1:-}" = -v ] && { printf '%s\n' 'Lua 5.5.1' >&2; exit 0; }
exit 2
EOF
chmod 0755 "$fake_bin/lua5.5" "$fake_bin/luac5.5"

manifest=$temporary/tools.tsv
printf '%s\n' \
    'catfood-fixture https://github.com/isomorphisms/catfood.git catfood none' \
    > "$manifest"

binary_assets=$temporary/runtime-binary-assets
mkdir -p "$binary_assets/miller-9.8.7-linux-amd64"
cat > "$binary_assets/jq" <<'EOF_JQ'
#!/bin/sh
[ "${1:-}" = --version ] && { printf '%s\n' 'jq-9.8.7'; exit 0; }
exit 2
EOF_JQ
cat > "$binary_assets/miller-9.8.7-linux-amd64/mlr" <<'EOF_MLR'
#!/bin/sh
[ "${1:-}" = --version ] && { printf '%s\n' 'mlr 9.8.7'; exit 0; }
exit 2
EOF_MLR
chmod 0755 "$binary_assets/jq" "$binary_assets/miller-9.8.7-linux-amd64/mlr"
tar -czf "$binary_assets/miller.tar.gz" -C "$binary_assets" miller-9.8.7-linux-amd64
jq_sha=$(sha256sum "$binary_assets/jq" | awk '{print $1}')
mlr_sha=$(sha256sum "$binary_assets/miller.tar.gz" | awk '{print $1}')
binary_manifest=$temporary/runtime-binaries.tsv
{
    printf '# command\tsource\tversion\tplatform\tmode\turl\tsha256\tentrypoint\tprobe_arg\tprobe_contains\n'
    printf 'jq\tfixture/jq\t9.8.7\tlinux-x86_64\tfile\tfile://%s\t%s\t-\t--version\t9.8.7\n' "$binary_assets/jq" "$jq_sha"
    printf 'mlr\tfixture/miller\t9.8.7\tlinux-x86_64\ttar.gz\tfile://%s\t%s\tmiller-9.8.7-linux-amd64/mlr\t--version\t9.8.7\n' "$binary_assets/miller.tar.gz" "$mlr_sha"
} > "$binary_manifest"
export CATFOOD_BINARY_MANIFEST=$binary_manifest
export CATFOOD_BINARY_PLATFORM=linux-x86_64

termux_home=$temporary/termux-home
mkdir -p "$termux_home"
# Generic Termux is deliberately inert. No source checkout or package action
# may occur before a known device profile is established.
if HOME=$termux_home PREFIX=/data/data/com.termux/files/usr TERMUX_VERSION=0.118.3 \
    PATH=$fake_bin:$PATH CATFOOD_TEST_LOG=$log CATFOOD_TARGET=termux \
    sh "$root/catfood" >"$temporary/generic.out" 2>&1; then
    printf '%s\n' 'generic Termux unexpectedly provisioned a workbench' >&2; exit 1
fi
grep -F 'Generic Termux' "$temporary/generic.out" >/dev/null
test ! -e "$termux_home/opt"
test ! -s "$log"
# Provision the existing source/checkout tests explicitly on this host.
CATFOOD_ROOT=$termux_home/opt CATFOOD_MANIFEST=$manifest CATFOOD_DEPTH=1 \
    sh "$root/bootstrap.sh" >/dev/null
tab=$(printf '\t')
cloud_root=$termux_home/opt
mkdir -p "$cloud_root/bin"
cat > "$cloud_root/bin/ysh" <<'EOF'
#!/bin/sh
exec sh "$@"
EOF
chmod 0755 "$cloud_root/bin/ysh"

HOME=$termux_home \
PATH=$fake_bin:$PATH \
CATFOOD_TEST_LOG=$log \
CATFOOD_TARGET=cloud \
CATFOOD_ROOT=$cloud_root \
CATFOOD_MANIFEST=$manifest \
CATFOOD_DEPTH=1 \
CATFOOD_NO_PACKAGES=1 \
CATFOOD_INSTALL_YSH=0 \
CATFOOD_BUILD_TOOLS=0 \
CATFOOD_NO_PROFILE=1 \
    sh "$root/catfood" >/dev/null

test -d "$cloud_root/grease/.git"
test -d "$cloud_root/catfood-fixture/.git"
grep -F 'exec "$bin_dir/ysh"' "$cloud_root/bin/fdroid-deploy" >/dev/null
grep -F 'exec "$bin_dir/ysh"' "$cloud_root/bin/fdroid-check-deployed" >/dev/null
sh "$root/catfood" --help | grep -F 'CATFOOD_TARGET=cloud|termux' >/dev/null

help_index=$temporary/help-index
sh "$root/catfood" help > "$help_index"
grep -Fx '  grease' "$help_index" >/dev/null
awk '$1 !~ /^#/ && NF >= 4 { print $1 }' "$root/tools.tsv" | while IFS= read -r tool; do
    grep -Fx "  $tool" "$help_index" >/dev/null || {
        printf 'missing Cat Food help topic for %s\n' "$tool" >&2
        exit 1
    }
done
sh "$root/catfood" help gopeed | grep -F '# Gopeed REST API' >/dev/null
sh "$root/catfood" help ib | grep -F 'Repository: https://github.com/isomorphisms/ib.git' >/dev/null
sh "$root/catfood" help grease | grep -F 'stage-one shell bootstrap' >/dev/null

checkouts=$temporary/checkouts.tsv
canonical=$termux_home/opt/catfood-fixture

located=$(
    HOME=$termux_home \
    CATFOOD_ROOT=$termux_home/opt \
    CATFOOD_MANIFEST=$manifest \
    CATFOOD_CHECKOUTS=$checkouts \
        sh "$root/catfood" where catfood-fixture
)
test "$located" = "catfood-fixture${tab}workbench${tab}$canonical"

make_checkout() {
    checkout_path=$1
    checkout_origin=$2
    mkdir -p "$checkout_path"
    git -C "$checkout_path" init -q
    git -C "$checkout_path" remote add origin "$checkout_origin"
}

acceptance=$temporary/ib-phone-smoke
cache_checkout=$temporary/cache/catfood-fixture
stale=$temporary/stale/catfood-fixture
mismatched=$temporary/mismatched/catfood-fixture
rejected=$temporary/rejected/catfood-fixture

make_checkout "$acceptance" https://github.com/isomorphisms/catfood
make_checkout "$cache_checkout" https://github.com/isomorphisms/catfood.git
make_checkout "$stale" https://github.com/isomorphisms/catfood.git
make_checkout "$mismatched" https://github.com/isomorphisms/catfood.git
make_checkout "$rejected" https://github.com/isomorphisms/not-catfood.git

register_checkout() {
    role=$1
    checkout_path=$2
    HOME=$termux_home \
    CATFOOD_ROOT=$termux_home/opt \
    CATFOOD_MANIFEST=$manifest \
    CATFOOD_CHECKOUTS=$checkouts \
        sh "$root/catfood" register catfood-fixture "$role" "$checkout_path" >/dev/null
}

register_checkout acceptance "$acceptance"
register_checkout cache "$cache_checkout"
register_checkout test "$stale"
register_checkout other "$mismatched"

rm -rf "$stale"
git -C "$mismatched" remote set-url origin https://github.com/isomorphisms/not-catfood.git

if HOME=$termux_home \
    CATFOOD_ROOT=$termux_home/opt \
    CATFOOD_MANIFEST=$manifest \
    CATFOOD_CHECKOUTS=$checkouts \
    sh "$root/catfood" register catfood-fixture other "$rejected" >/dev/null 2>&1; then
    printf '%s\n' 'checkout registration accepted a mismatched Git origin' >&2
    exit 1
fi

locations=$temporary/locations.tsv
HOME=$termux_home \
CATFOOD_ROOT=$termux_home/opt \
CATFOOD_MANIFEST=$manifest \
CATFOOD_CHECKOUTS=$checkouts \
    sh "$root/catfood" where catfood-fixture > "$locations"

grep -Fx "catfood-fixture${tab}acceptance${tab}$acceptance" "$locations" >/dev/null
grep -Fx "catfood-fixture${tab}cache${tab}$cache_checkout" "$locations" >/dev/null
grep -Fx "catfood-fixture${tab}workbench${tab}$canonical" "$locations" >/dev/null
test "$(wc -l < "$locations" | tr -d ' ')" -eq 3
if grep -F "$stale" "$locations" >/dev/null || grep -F "$mismatched" "$locations" >/dev/null; then
    printf '%s\n' 'checkout lookup reported stale or mismatched registered state' >&2
    exit 1
fi

HOME=$termux_home \
CATFOOD_ROOT=$termux_home/opt \
CATFOOD_MANIFEST=$manifest \
CATFOOD_CHECKOUTS=$checkouts \
    sh "$root/catfood" where > "$locations"
grep -Fx "catfood-fixture${tab}acceptance${tab}$acceptance" "$locations" >/dev/null
grep -Fx "catfood-fixture${tab}cache${tab}$cache_checkout" "$locations" >/dev/null
grep -Fx "catfood-fixture${tab}workbench${tab}$canonical" "$locations" >/dev/null

if HOME=$termux_home \
    CATFOOD_ROOT=$termux_home/opt \
    CATFOOD_MANIFEST=$manifest \
    CATFOOD_CHECKOUTS=$checkouts \
    sh "$root/catfood" where missing-tool >/dev/null 2>&1; then
    printf '%s\n' 'checkout lookup accepted an unknown tool' >&2
    exit 1
fi

rm -rf "$canonical" "$acceptance" "$cache_checkout"
if HOME=$termux_home \
    CATFOOD_ROOT=$termux_home/opt \
    CATFOOD_MANIFEST=$manifest \
    CATFOOD_CHECKOUTS=$checkouts \
    sh "$root/catfood" where catfood-fixture >/dev/null 2>&1; then
    printf '%s\n' 'checkout lookup reported only stale or mismatched locations as current' >&2
    exit 1
fi

printf '%s\n' 'cat food cloud, generic Termux, inventory help, and verified checkout location entrypoints pass'
