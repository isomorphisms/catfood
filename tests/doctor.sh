#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM

CATFOOD_ROOT=$work/workspace
CATFOOD_PREFIX=$work/prefix
CATFOOD_MANIFEST=$work/tools.tsv
CATFOOD_REQUIRE_AMAZON_JOBS=0
XDG_CONFIG_HOME=$work/config
export CATFOOD_ROOT CATFOOD_PREFIX CATFOOD_MANIFEST CATFOOD_REQUIRE_AMAZON_JOBS XDG_CONFIG_HOME
bin=$CATFOOD_ROOT/bin
mkdir -p "$bin"
# The ordinary host needs no pinned experiment checkouts.
awk '$1=="gym" || $1=="pauly-shore" || $1=="flexible-pipes"' "$root/tools.tsv" > "$CATFOOD_MANIFEST"

# All unrelated command-presence and exit-only probes pass in this fixture.
printf '%s\n' '#!/bin/sh' 'exit 0' > "$work/present"
chmod +x "$work/present"
for name in curl jq luac R Rscript edric idris2 icu ib-smoke ithon osh ysh az abe \
    fdroid-deploy fdroid-check-deployed catfood-update catfood-doctor catfood-import-config
do
    ln -s "$work/present" "$bin/$name"
done

cat > "$work/probe" <<'EOF'
#!/bin/sh
cat "$0.output"
exit "$(cat "$0.status")"
EOF
chmod +x "$work/probe"
for name in lua grease fieldmouse nhtsa-vin; do
    ln -s "$work/probe" "$bin/$name"
    printf '0\n' > "$bin/$name.status"
done
printf 'catfood-lua=42\n' > "$bin/lua.output"
printf 'grease=42\n' > "$bin/grease.output"
printf 'catfood-fieldmouse\n' > "$bin/fieldmouse.output"
printf 'nhtsa-vin 0.1.0\n' > "$bin/nhtsa-vin.output"

doctor() {
    sh "$root/doctor.sh" > "$work/doctor.log" 2>&1
}

expect_failure() {
    if doctor; then
        printf 'doctor accepted %s\n' "$1" >&2
        exit 1
    fi
    if ! grep -F "$2" "$work/doctor.log" >/dev/null; then
        cat "$work/doctor.log" >&2
        exit 1
    fi
    if grep -F 'cat food workbench is ready' "$work/doctor.log" >/dev/null; then
        cat "$work/doctor.log" >&2
        exit 1
    fi
}

doctor || { cat "$work/doctor.log" >&2; exit 1; }
grep -F 'cat food workbench is ready' "$work/doctor.log" >/dev/null
for name in gym pauly-shore flexible-pipes; do
    grep -E "^$name +acquire-only \(not installed\)" "$work/doctor.log" >/dev/null
done
for name in lua grease fieldmouse nhtsa-vin; do
    printf '7\n' > "$bin/$name.status"
    expect_failure "$name with correct output and exit 7" 'command exited 7'
    printf '0\n' > "$bin/$name.status"
done
: > "$bin/grease.output"
expect_failure 'no-op Grease' 'unexpected output'

printf 'grease=42\n' > "$bin/grease.output"
rm "$bin/nhtsa-vin"
doctor || { cat "$work/doctor.log" >&2; exit 1; }
grep -F 'NOT_BUILT (Idriç CLI source inventory only)' "$work/doctor.log" >/dev/null
printf '%s\n' 'doctor command output and exit status checks passed'
