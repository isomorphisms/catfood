#!/bin/sh
# Render the owner-provided Kitchen recipe under real Grease. Never run its output.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
checkout=$(CDPATH='' cd -- "${1:?supply the pinned Kitchen checkout}" && pwd)
grease=${2:?supply source-backed Grease}
case $grease in /*) ;; *) echo 'Grease path must be absolute' >&2; exit 2;; esac
test "$(id -u)" -ne 0
test "$("$grease" -c 'false ∨ echo canonical-grease')" = canonical-grease
read -r marker repository revision task < "$root/workspace/kitchen-transfer.sha256"
test "$(git -C "$checkout" rev-parse HEAD)" = "$revision"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
home="$tmp/private home"
bin=$tmp/bin
mkdir -p "$home/opt/bin" "$bin" "$tmp/temp"
ln -s "$grease" "$home/opt/bin/grease"
cat > "$bin/gh" <<'GH'
#!/bin/sh
echo "$*" >> "$GH_CALLS"
test "$*" = 'auth status --hostname github.com' || exit 30
test "$GH_PROMPT_DISABLED" = 1 || exit 31
printf 'private account data\n' >&2
GH
# Check the default URL-based acquisition offline using the real pinned files.
cat > "$bin/curl" <<'CURL'
#!/bin/sh
set -eu
test "$1 $2 $3 $4 $5 $6" = '--disable --fail --silent --show-error --proto =https'
test "$8" = '-o' && test "$#" -eq 9
case $7 in "$UPSTREAM/"*) ;; *) exit 32;; esac
name=${7#"$UPSTREAM/"}
case $name in 6.ysh|8.ysh|render-standalone-github-repository-organization-transfer.ysh) ;; *) exit 33;; esac
echo "$name" >> "$GETS"
cp "$INPUTS/$name" "$9"
CURL
chmod 0755 "$bin/gh" "$bin/curl"
task_run() {
    env -i HOME="$home" TMPDIR="$tmp/temp" PATH="$bin:/usr/bin:/bin" \
        CATFOOD_TARGET=c67 TERMUX_VERSION=0.118.3 GH_CALLS="$tmp/gh-calls" GETS="$tmp/gets" \
        UPSTREAM="https://raw.githubusercontent.com/$repository/$revision/$task" \
        INPUTS="$checkout/$task" /bin/sh "$root/catfood" "$@"
}
reject() {
    message=$1
    shift
    if task_run "$@" > "$tmp/result" 2>&1; then echo "Unexpected success: $*" >&2; exit 1; fi
    grep -F "$message" "$tmp/result" >/dev/null
}
reject 'recipe missing' doctor github
git -C "$tmp" init -q wrong-source
reject 'Cannot identify local Kitchen checkout' github-maintenance install "$tmp/wrong-source"
git -C "$tmp/wrong-source" -c user.name=fixture -c user.email=fixture@invalid commit -q --allow-empty -m fixture
reject 'source revision must be' github-maintenance install "$tmp/wrong-source"
git clone -qs --shared "$checkout" "$tmp/edited-input"
git -C "$tmp/edited-input" checkout -q --detach "$revision"
printf 'damaged\n' >> "$tmp/edited-input/$task/6.ysh"
reject 'failed its pinned checksums' github-maintenance install "$tmp/edited-input"
reject 'recipe missing' doctor github
test ! -e "$tmp/gets"
task_run github-maintenance install "$checkout" > "$tmp/result"
test ! -e "$tmp/gets"
task_run doctor github > "$tmp/result" 2>&1
grep -F 'GitHub CLI ready for github.com' "$tmp/result" >/dev/null
if grep -F 'private account data' "$tmp/result"; then exit 1; fi
recipe="$home/opt/packages/kitchen-github-transfer/$revision"
test "$(grep -Fc "$recipe/render-standalone-github-repository-organization-transfer.ysh" "$tmp/result")" = 1
task_run github-maintenance install > /dev/null
test ! -e "$tmp/gets"
mv "$recipe/8.ysh" "$tmp/eight"
printf 'damaged\n' > "$recipe/8.ysh"
reject 'stale or damaged' doctor github
reject 'stale or damaged' github-maintenance install
test "$(cat "$recipe/8.ysh")" = damaged
mv "$tmp/eight" "$recipe/8.ysh"
mv "$recipe" "$tmp/first-install"
task_run github-maintenance install > /dev/null
test "$(sort -u "$tmp/gets" | wc -l)" -eq 3
test "$(wc -l < "$tmp/gets")" -eq 3
diff -r "$tmp/first-install" "$recipe"
task_run doctor github > /dev/null
mv "$home/opt/bin/grease" "$tmp/working-grease"
ln -s /bin/true "$home/opt/bin/grease"
reject 'emitted unexpected program bytes' doctor github
mv -Tf "$tmp/working-grease" "$home/opt/bin/grease"
test "$(task_run github-maintenance command isomorphisms sounds dilapidated-shed)" = \
    'gh api --method POST repos/isomorphisms/sounds/transfer -f new_owner=dilapidated-shed'
reject 'Invalid GitHub' github-maintenance command '--bad' sounds example-destination
if grep -vFx 'auth status --hostname github.com' "$tmp/gh-calls"; then exit 1; fi
printf 'PASS non-root GitHub maintenance: pinned Kitchen %s, four and six argument generators, read-only doctor\n' "$revision"
