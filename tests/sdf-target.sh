#!/bin/sh
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT HUP INT TERM
mkdir -p "$temporary/bin" "$temporary/home"
cat > "$temporary/bin/uname" <<'FAKE_UNAME'
#!/bin/sh
case $1 in
    -s) printf '%s\n' "${CATFOOD_TEST_SYSTEM:-NetBSD}" ;;
    -m) printf '%s\n' "${CATFOOD_TEST_ARCH:-amd64}" ;;
    -r) printf '%s\n' 9.3 ;;
    *) exit 2 ;;
esac
FAKE_UNAME
chmod 0700 "$temporary/bin/uname"
probe() {
    env HOME="$temporary/home" PREFIX= TERMUX_VERSION= \
        CATFOOD_TARGET=sdf PATH="$temporary/bin:$PATH" \
        "$@" sh "$root/catfood" --target
}
[ "$(probe)" = sdf ]
if probe CATFOOD_TEST_SYSTEM=Linux >"$temporary/out" 2>"$temporary/err"; then
    printf '%s\n' 'SDF accepted Linux' >&2; exit 1
fi
grep -F 'requires observed NetBSD/amd64' "$temporary/err" >/dev/null
if probe CATFOOD_TEST_ARCH=aarch64 >"$temporary/out" 2>"$temporary/err"; then
    printf '%s\n' 'SDF accepted non-amd64' >&2; exit 1
fi
grep -F 'requires observed NetBSD/amd64' "$temporary/err" >/dev/null
if env HOME="$temporary/home" PREFIX= TERMUX_VERSION= \
    CATFOOD_TARGET=auto PATH="$temporary/bin:$PATH" \
    sh "$root/catfood" --target >"$temporary/out" 2>"$temporary/err"; then
    printf '%s\n' 'NetBSD was silently classified as SDF' >&2; exit 1
fi
grep -F 'unsupported automatic Cat Food host' "$temporary/err" >/dev/null

# Doctor must not turn a missing toolchain into a success or create paths.
missing_sources=$temporary/home/code
missing_runtime=$temporary/home/opt
if env HOME="$temporary/home" PREFIX= TERMUX_VERSION= \
    CATFOOD_TARGET=sdf CATFOOD_ROOT="$missing_sources" \
    CATFOOD_SDF_RUNTIME_ROOT="$missing_runtime" \
    PATH="$temporary/bin:$PATH" \
    sh "$root/sdf/doctor.sh" core >"$temporary/out" 2>"$temporary/err"; then
    printf '%s\n' 'SDF doctor accepted absent compiler' >&2; exit 1
fi
grep -F 'compiler:idric' "$temporary/out" | grep -F 'NOT_BUILT_OR_UNVERIFIED' >/dev/null
[ ! -e "$missing_sources" ] && [ ! -e "$missing_runtime" ]

# The probe itself never installs packages or changes personal directories.
if env HOME="$temporary/home" PREFIX= TERMUX_VERSION= \
    CATFOOD_TARGET=sdf PATH="$temporary/bin:$PATH" \
    sh "$root/sdf/preflight.sh" >"$temporary/out" 2>"$temporary/err"; then
    grep -F 'SDF build preflight passed' "$temporary/out" >/dev/null
else
    grep -F 'SDF build preflight blocked' "$temporary/err" >/dev/null
fi
[ ! -e "$temporary/home/code" ] && [ ! -e "$temporary/home/opt" ]
# Mailbox inspection must work without a build toolchain or an unversioned Python.
mail_bin=$temporary/mail-bin
mkdir -p "$mail_bin" "$temporary/home/Mail" "$temporary/home/mail"
for utility in awk dirname hostname id; do
    ln -s "$(command -v "$utility")" "$mail_bin/$utility"
done
ln -s "$temporary/bin/uname" "$mail_bin/uname"
shell=$(command -v sh)
spool="$temporary/mailbox fixture"
printf '%s\n' 'private body sentinel' > "$spool"
mailbox_probe() {
    env HOME="$temporary/home" PREFIX= TERMUX_VERSION= PATH="$mail_bin" \
        "$shell" "$root/sdf/preflight.sh" mailbox "$1"
}
if mailbox_probe "$spool" >"$temporary/out" 2>"$temporary/err"; then exit 1; fi
grep -F 'working Python 3.9+ required' "$temporary/err" >/dev/null
grep -F "command:python3$(printf '\t')MISSING" "$temporary/out" >/dev/null
printf '%s\n' '#!/bin/sh' 'echo 2.7.18' > "$mail_bin/python"
printf '%s\n' '#!/bin/sh' 'echo 3.13.0' 'exit 1' > "$mail_bin/python3"
chmod 0700 "$mail_bin/python" "$mail_bin/python3"
if mailbox_probe "$spool" >"$temporary/out" 2>"$temporary/err"; then exit 1; fi
grep -F 'working Python 3.9+ required' "$temporary/err" >/dev/null
ln -s "$(command -v python3)" "$mail_bin/python3.13"
mailbox_probe "$spool" >"$temporary/out" 2>"$temporary/err"
grep -Fqx "mailbox_python$(printf '\t')$mail_bin/python3.13" "$temporary/out"
grep -Fqx "readable_spool$(printf '\t')$spool" "$temporary/out"
if grep -F 'private body sentinel' "$temporary/out" "$temporary/err"; then exit 1; fi
if mailbox_probe "$temporary/absent" >"$temporary/out" 2>"$temporary/err"; then exit 1; fi
grep -F 'spool absent or unreadable' "$temporary/err" >/dev/null
[ "$(cat "$spool")" = 'private body sentinel' ]
[ -d "$temporary/home/Mail" ] && [ -d "$temporary/home/mail" ]
[ ! -e "$temporary/home/code" ] && [ ! -e "$temporary/home/opt" ]
# The installer may never replace an old stable command with a bad download.
mkdir -p "$temporary/home/opt/bin" "$temporary/home/bin"
printf '%s\n' '#!/bin/sh' 'echo old-grease' > "$temporary/home/opt/bin/grease"
chmod 0700 "$temporary/home/opt/bin/grease"
cat > "$temporary/bin/curl" <<'FAKE_CURL'
#!/bin/sh
while [ "$#" -gt 0 ]; do
    if [ "$1" = -o ]; then shift; output=$1; fi
    shift
done
printf '%s\n' 'deliberately corrupt release' > "$output"
FAKE_CURL
chmod 0700 "$temporary/bin/curl"
if env HOME="$temporary/home" PREFIX= TERMUX_VERSION= \
    CATFOOD_TARGET=sdf PATH="$temporary/bin:$PATH" \
    sh "$root/sdf/install-grease.sh" >"$temporary/install.out" 2>"$temporary/install.err"; then
    printf '%s\n' 'Grease accepted a corrupt artifact' >&2; exit 1
fi
grep -F 'digest mismatch' "$temporary/install.err" >/dev/null
[ "$("$temporary/home/opt/bin/grease")" = old-grease ]
[ ! -f "$temporary/home/opt/receipts/grease-netbsd-9.3-amd64.tsv" ]
printf '%s\n' 'SDF target, non-mutation and Grease checksum rejection pass (synthetic only)'
