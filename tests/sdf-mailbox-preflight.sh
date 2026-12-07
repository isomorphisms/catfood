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
# A wrapper that only prints a plausible version has not executed the probe.
printf '%s\n' '#!/bin/sh' 'echo 3.13.0' > "$mail_bin/python"
if mailbox_probe "$spool" >"$temporary/out" 2>"$temporary/err"; then exit 1; fi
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
# Unsupported hosts and relative spool paths refuse the SDF observation.
if CATFOOD_TEST_SYSTEM=Linux mailbox_probe "$spool" >"$temporary/out" 2>"$temporary/err"; then exit 1; fi
grep -F 'requires NetBSD' "$temporary/err" >/dev/null
if mailbox_probe relative >"$temporary/out" 2>"$temporary/err"; then exit 1; fi
grep -F 'must be absolute' "$temporary/err" >/dev/null
