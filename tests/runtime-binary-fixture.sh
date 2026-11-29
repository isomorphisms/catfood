#!/bin/sh
# Synthetic package database, Android properties and ELF-tool observations.
catfood_runtime_fixture() {
    fixture_dir=$1
    export PREFIX=$fixture_dir/'Termux files/usr'
    export CATFOOD_TEST_TERMUX_ARCH=$2
    export CATFOOD_TEST_TERMUX_LOG=$fixture_dir/packages.log
    export CATFOOD_TEST_JQ_EXEC
    CATFOOD_TEST_JQ_EXEC=$(command -v jq || :)
    mkdir -p "$PREFIX/bin" "$PREFIX/fixtures" "$PREFIX/db" "$fixture_dir/shim"
    : > "$CATFOOD_TEST_TERMUX_LOG"

    cat > "$PREFIX/bin/pkg" <<'EOF_PKG'
#!/bin/sh
set -eu
[ "$1" = install ] && [ "$2" = -y ] && [ "$#" = 3 ]
printf '%s\n' "$*" >> "$CATFOOD_TEST_TERMUX_LOG"
case $3 in jq) command=jq; dependencies=oniguruma ;; miller) command=mlr; dependencies= ;; *) exit 2 ;; esac
cp "$PREFIX/fixtures/$command" "$PREFIX/bin/$command"
printf 'install ok installed\t9.8.7-1\t%s\t%s\n' "$CATFOOD_TEST_TERMUX_ARCH" "$dependencies" > "$PREFIX/db/$3.status"
md5sum "$PREFIX/bin/$command" > "$PREFIX/db/$3.md5sums"
EOF_PKG
    cat > "$PREFIX/bin/dpkg-query" <<'EOF_QUERY'
#!/bin/sh
case $1 in
    -W) [ -r "$PREFIX/db/$4.status" ] && cat "$PREFIX/db/$4.status" ;;
    --control-show) [ "$3" = md5sums ] && cat "$PREFIX/db/$2.md5sums" ;;
    *) exit 2 ;;
esac
EOF_QUERY
    cat > "$PREFIX/bin/dpkg" <<'EOF_DPKG'
#!/bin/sh
[ "$1" = -V ] || exit 2
if ! md5sum -c "$PREFIX/db/$2.md5sums" >/dev/null 2>&1; then
    printf 'fixture: %s package bytes differ\n' "$2"
fi
EOF_DPKG
    cat > "$PREFIX/fixtures/jq" <<'EOF_JQ'
#!/bin/sh
if [ "$1" = --version ]; then
    printf 'jq-9.8.7\n'
    exit "${CATFOOD_TEST_JQ_VERSION_EXIT:-0}"
fi
[ "$*" = '-n -c {checked: ([2, 3] | add)}' ] || exit 2
if [ -n "${CATFOOD_TEST_JQ_EXEC:-}" ]; then exec "$CATFOOD_TEST_JQ_EXEC" "$@"; fi
printf '%s\n' '{"checked":5}'
EOF_JQ
    cat > "$PREFIX/fixtures/mlr" <<'EOF_MLR'
#!/bin/sh
if [ "$1" = --version ]; then printf 'mlr 9.8.7\n'; exit 0; fi
[ "$*" = '--csv put $count += 3' ] && [ "$(cat)" = "$(printf 'count\n2')" ] || exit 2
printf 'count\n5\n'
EOF_MLR
    cat > "$fixture_dir/shim/toybox" <<'EOF_TOYBOX'
#!/bin/sh
[ "$*" = "readelf -h -l -d $5" ] || exit 2
case $CATFOOD_TEST_TERMUX_ARCH in
    arm) class=ELF32; machine=ARM; loader=/system/bin/linker ;;
    aarch64) class=ELF64; machine=AArch64; loader=/system/bin/linker64 ;;
    *) exit 2 ;;
esac
printf '  Class: %s\n  Machine: %s\n' "$class" "${CATFOOD_TEST_ELF_MACHINE:-$machine}"
if [ "${5##*/}" = jq ]; then
    printf '  INTERP\n      [Requesting program interpreter: %s]\n' "${CATFOOD_TEST_ELF_LOADER:-$loader}"
    printf '   0x1 (NEEDED) Shared library: [libc.so]\n'
fi
EOF_TOYBOX
    cat > "$fixture_dir/shim/uname" <<'EOF_UNAME'
#!/bin/sh
case $1 in
    -s) printf 'Linux\n' ;;
    -m) case $CATFOOD_TEST_TERMUX_ARCH in arm) printf 'armv7l\n' ;; aarch64) printf 'aarch64\n' ;; *) exit 2 ;; esac ;;
    *) exit 2 ;;
esac
EOF_UNAME
    cp "$root/tests/android-properties.sh" "$fixture_dir/shim/getprop"
    chmod +x "$PREFIX/bin/"* "$PREFIX/fixtures/"* "$fixture_dir/shim/"*
    export CATFOOD_GETPROP=$fixture_dir/shim/getprop
    export CATFOOD_TOYBOX=$fixture_dir/shim/toybox
    export PATH=$fixture_dir/shim:$PATH
}
