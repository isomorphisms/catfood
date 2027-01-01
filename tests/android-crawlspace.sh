#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

workspace=$tmp/workspace
home=$tmp/home
fake_bin=$tmp/bin
daemon_state=$tmp/daemon-ready
adb_log=$tmp/adb.log
forbidden_log=$tmp/forbidden.log
mkdir -p "$workspace/bin" "$home/.config/crawlspace" "$fake_bin"
printf '%s\n' fixture-token > "$home/.config/crawlspace/token"
chmod 600 "$home/.config/crawlspace/token"

# Derive the expected client and daemon identity from both shipped packages.
expected_build_id=$(awk -F '\t' '
    $1 == "crawlspace-phone" || $1 == "crawlspace-tablet" {
        abi = ($1 == "crawlspace-phone" ? "armeabi-v7a" : "arm64-v8a")
        if (seen[abi]++ || $2 != abi || $3 != abi || $6 != $7 ||
            $8 != "https://github.com/isomorphisms/crawlspace/releases/download/catfood-" $6 "/crawlspace-" abi ||
            length($6) != 40 || $6 ~ /[^0-9a-f]/ || (build != "" && build != $6)) exit 1
        build = $6
    }
    END { if (!seen["armeabi-v7a"] || !seen["arm64-v8a"]) exit 1; print build }
' "$root/android/packages.tsv")

cat > "$workspace/bin/crawlspace" <<'EOF_CLIENT'
#!/bin/sh
set -eu
state=
if [ -f "$CATFOOD_TEST_DAEMON_STATE" ]; then state=$(cat "$CATFOOD_TEST_DAEMON_STATE"); fi
case ${1:-} in
    --version)
        printf '%s\n' 'crawlspace transport=2 discovery=1'
        ;;
    --build-id)
        case $CATFOOD_TEST_CLIENT in
            old) exit 2 ;;
            stale) printf '%s\n' '0000000000000000000000000000000000000000' ;;
            error) printf '%s\n' "$CATFOOD_TEST_EXPECTED_BUILD_ID"; exit 1 ;;
            current) printf '%s\n' "$CATFOOD_TEST_EXPECTED_BUILD_ID" ;;
        esac
        ;;
    discover)
        if [ -f "$CATFOOD_TEST_DAEMON_STATE" ]; then
            cat <<'EOF_DISCOVERY'
status=ready
transport_version=2
discovery_version=1
daemon_identity=0123456789abcdef0123456789abcdef
daemon_uid=2000
authorization_scope=local-bearer-token
capability=crawlspace.discovery.v1
capability=crawlspace.run.absolute-path.v1
capability=crawlspace.runtime-identity.v1
EOF_DISCOVERY
            if [ "$state" != unbounded ]; then
                printf '%s\n' 'capability=crawlspace.run-bounded.v1'
            fi
        else
            printf '%s\n' 'status=unavailable' 'reason=daemon-absent'
            exit 69
        fi
        ;;
    identify)
        [ -f "$CATFOOD_TEST_DAEMON_STATE" ] || {
            printf '%s\n' 'status=unavailable' 'reason=daemon-absent'
            exit 69
        }
        [ "${2:-}" = 0123456789abcdef0123456789abcdef ] || exit 2
        build=$CATFOOD_TEST_EXPECTED_BUILD_ID
        if [ "$state" = stale ]; then build=0000000000000000000000000000000000000000; fi
        listener=$2
        if [ "$state" = replaced ]; then listener=fedcba9876543210fedcba9876543210; fi
        cat <<EOF_IDENTITY
status=ready
transport_version=2
identity_version=1
daemon_start_identity=$listener
daemon_pid=4321
daemon_uid=2000
daemon_authority=shell
daemon_role=native-command-bridge
build_id=$build
authorization_scope=local-bearer-token
EOF_IDENTITY
        ;;
    run)
        [ "${2:-}" = /system/bin/id ] || exit 2
        [ -f "$CATFOOD_TEST_DAEMON_STATE" ] || exit 69
        printf '%s\n' 'uid=2000(shell) gid=2000(shell)'
        ;;
    *)
        exit 2
        ;;
esac
EOF_CLIENT
chmod 0755 "$workspace/bin/crawlspace"

cat > "$fake_bin/adb" <<'EOF_ADB'
#!/bin/sh
set -eu
printf '%s\n' "$*" >> "$CATFOOD_TEST_ADB_LOG"
case ${1:-} in
    get-state)
        printf '%s\n' device
        ;;
    push)
        ;;
    shell)
        case "$*" in
            *'./crawlspace serve '*)
                : > "$CATFOOD_TEST_DAEMON_STATE"
                ;;
        esac
        ;;
    *)
        exit 2
        ;;
esac
EOF_ADB
chmod 0755 "$fake_bin/adb"

for forbidden in cc gcc clang make cmake javac gradle d8; do
    cat > "$fake_bin/$forbidden" <<'EOF_FORBIDDEN'
#!/bin/sh
printf '%s\n' "$0 $*" >> "$CATFOOD_TEST_FORBIDDEN_LOG"
exit 98
EOF_FORBIDDEN
    chmod 0755 "$fake_bin/$forbidden"
done

: > "$adb_log"
: > "$forbidden_log"
bootstrap() {
    HOME="$home" \
    PATH="$fake_bin:$PATH" \
    CATFOOD_ROOT="$workspace" \
    CATFOOD_ADB="$adb" \
    CATFOOD_TEST_ADB_LOG="$adb_log" \
    CATFOOD_TEST_DAEMON_STATE="$daemon_state" \
    CATFOOD_TEST_EXPECTED_BUILD_ID="$expected_build_id" \
    CATFOOD_TEST_CLIENT="${client_mode:-current}" \
    CATFOOD_TEST_FORBIDDEN_LOG="$forbidden_log" \
        sh "$root/android/bootstrap-crawlspace.sh" "$@"
}

adb=$fake_bin/adb
bootstrap >/dev/null
grep -F 'push ' "$adb_log" >/dev/null
test -f "$daemon_state"

# A live daemon cannot compensate for a stale client, even in optional mode.
: > "$adb_log"
for client_mode in old stale error; do
    result=0
    bootstrap --if-connected >"$tmp/rejected" 2>&1 || result=$?
    test "$result" -eq 3
    grep -F 'Crawl Space client build' "$tmp/rejected" >/dev/null
    test ! -s "$adb_log"
done
client_mode=current

# Only a matching, bounded listener can be reused. A start replaces the
# fixture state so the second invocation must succeed without touching ADB.
for prior in stale unbounded replaced; do
    printf '%s\n' "$prior" > "$daemon_state"
    bootstrap >/dev/null
    grep -F 'push ' "$adb_log" >/dev/null
    : > "$adb_log"
    bootstrap >/dev/null
    test ! -s "$adb_log"
done
test ! -s "$forbidden_log"

# Missing ADB remains pending only in optional mode.
rm -f "$daemon_state"
adb=$tmp/missing-adb
pending=$(bootstrap --if-connected)
printf '%s\n' "$pending" | grep -F 'PENDING:' >/dev/null
test ! -s "$forbidden_log"

result=0
bootstrap >/dev/null 2>&1 || result=$?
test "$result" -eq 127

# Cat Food owns the A1 helper. C67 and tablet keep bootstrap deferred.
CATFOOD_ROOT="$workspace" CATFOOD_TARGET=phone CATFOOD_CRAWLSPACE_BOOTSTRAP=0 \
    sh "$root/android/install-crawlspace-bootstrap.sh" >/dev/null
test -x "$workspace/bin/crawlspace-bootstrap"
grep -F '# Cat Food Crawl Space phone bootstrap.' "$workspace/bin/crawlspace-bootstrap" >/dev/null

for deferred_target in c67 tablet; do
    deferred_workspace=$tmp/$deferred_target
    mkdir -p "$deferred_workspace/bin"
    CATFOOD_ROOT="$deferred_workspace" CATFOOD_TARGET="$deferred_target" \
        sh "$root/android/install-crawlspace-bootstrap.sh" >/dev/null
    test ! -e "$deferred_workspace/bin/crawlspace-bootstrap"
done

printf '%s\n' 'Cat Food Crawl Space runtime-only delivery and bootstrap contract passes'
