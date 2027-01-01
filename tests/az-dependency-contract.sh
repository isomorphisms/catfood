#!/bin/sh
# Check the reviewed revision before running either installed package.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
fail() { printf 'AZ consumer check: %s\n' "$*" >&2; exit 1; }
[ "$#" = 2 ] && [ "$1" = production ] || fail "usage: $0 production AZ_CHECKOUT"
checkout=$2
grease=${CATFOOD_AZ_GREASE:-}
case "$grease" in /*) test -x "$grease" || fail 'Grease is not executable' ;; *) fail 'set CATFOOD_AZ_GREASE to an absolute path' ;; esac
sh "$root/check-manifest.sh" >/dev/null
expected=$(awk -F '\t' '$1=="az" {print $5}' "$root/ci/az-consumers.tsv")
actual=$(git -C "$checkout" rev-parse HEAD)
case "$(git -C "$checkout" remote get-url origin)" in
    https://github.com/Ashtray-Archer/az|https://github.com/Ashtray-Archer/az.git|git@github.com:Ashtray-Archer/az.git) ;;
    *) fail 'wrong AZ checkout origin' ;;
esac
[ "$actual" = "$expected" ] || fail "production moved from $expected to $actual"
git -C "$checkout" diff --exit-code HEAD -- bin/az test/az-test.sh >/dev/null || fail 'modified AZ checkout'

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
. "$root/android/content.sh"
actual_digest=$(cf_hash "$checkout/bin/az")
verify_android_pins() {
    awk -F '\t' -v rev="$expected" -v digest="$actual_digest" '
    $1 == "az-phone" || $1 == "az-tablet" {
        target=$1
        abi=(target == "az-phone" ? "armeabi-v7a" : "arm64-v8a")
        dep=(target == "az-phone" ? "grease-phone" : "grease-tablet")
        url="https://raw.githubusercontent.com/Ashtray-Archer/az/" rev "/bin/az"
        if (++seen[target] != 1 || NF != 18 ||
            $2 != abi || $3 != abi || $4 != "file" ||
            $5 != "Ashtray-Archer/az" ||
            $6 != rev || $7 != rev || $8 != url ||
            $9 != digest || $10 != "az" || $11 != "bin/az" ||
            $18 != dep) {
            print "AZ Android package drift: " target " is not bound to the accepted source bytes" > "/dev/stderr"
            invalid=1
        }
        found++
    }
    END {
        if (found != 2 || seen["az-phone"] != 1 || seen["az-tablet"] != 1) {
            print "AZ Android package drift: exactly one package per ABI lane required" > "/dev/stderr"
            invalid=1
        }
        if (invalid) exit 1
    }' "$1"
}
verify_android_pins "$root/android/packages.tsv" || exit 1
sh "$root/android/check.sh" check >/dev/null

# Reject a plausible-looking package that retains a valid 64-hex digest
# but no longer matches the actual approved AZ source bytes.
awk -F '\t' 'BEGIN {OFS="\t"} $1 == "az-phone" {$9="0000000000000000000000000000000000000000000000000000000000000000"} {print}' \
    "$root/android/packages.tsv" > "$tmp/digest-mutant.tsv"
if verify_android_pins "$tmp/digest-mutant.tsv" >/dev/null 2>&1; then
    echo "AZ Android package drift: altered SHA-256 was admitted" >&2
    exit 1
fi
# A transferred or unrelated source URL is not equivalent to canonical,
# revision-pinned publication provenance.
awk -F '\t' 'BEGIN {OFS="\t"} $1 == "az-tablet" {$8="https://raw.githubusercontent.com/isomorphisms/az/" $6 "/bin/az"} {print}' \
    "$root/android/packages.tsv" > "$tmp/origin-mutant.tsv"
if verify_android_pins "$tmp/origin-mutant.tsv" >/dev/null 2>&1; then
    echo "AZ Android package drift: noncanonical package URL was admitted" >&2
    exit 1
fi

# A Linux host exercises the packaged scripts, not the Android CPU or installer.
mkdir -p "$tmp/bin" "$tmp/home"
cp "$root/tests/fixtures/az-curl.sh" "$tmp/bin/curl"
chmod +x "$tmp/bin/curl"
ln -s "$grease" "$tmp/bin/grease"
export PATH="$tmp/bin:$PATH" HOME="$tmp/home"
export AZ_SEARCH_STATUS_FILE="$tmp/status.tsv" CATFOOD_AZ_PAGE="$tmp/page.html"
export AZ_SEARCH_PROVIDER=html AZ_SECRET_FILE="$tmp/no-secret" AZ_PARTNER_TAG=macguyver03-20
check_search() {
    export CATFOOD_AZ_STATUS=$1
    printf '%s\n' "$5" > "$CATFOOD_AZ_PAGE"
    rm -f "$AZ_SEARCH_STATUS_FILE"
    code=0
    "$stable" search 'catfood contract' > "$tmp/results" 2>"$tmp/err" || code=$?
    [ "$code" = "$2" ] || { cat "$tmp/err" >&2; fail "expected $3 exit $2, got $code"; }
    grep -Fx "$(printf 'status\t%s' "$3")" "$AZ_SEARCH_STATUS_FILE" >/dev/null
    grep -Fx "$(printf 'asin_count\t%s' "$4")" "$AZ_SEARCH_STATUS_FILE" >/dev/null
    grep -Fx "$(printf 'http_status\t%s' "$1")" "$AZ_SEARCH_STATUS_FILE" >/dev/null
    if [ "$4" = 0 ]; then
        if grep -q '^B0' "$tmp/results"; then fail "product on $3"; fi
    else
        printf 'asin\tamount\tcurrency\tbuy_url\ttitle\nB000CCFXYY\t\t\thttps://www.amazon.com/dp/B000CCFXYY?tag=macguyver03-20\t\n' > "$tmp/expected"
        cmp "$tmp/expected" "$tmp/results"
    fi
}
for package in az-phone az-tablet; do
    prefix=$tmp/$package
    destination=$prefix/packages/$package/$expected
    cf_extract "$checkout/bin/az" file bin/az "$destination"
    chmod +x "$destination/bin/az"
    mkdir -p "$prefix/bin" "$prefix/test"
    stable=$prefix/bin/az
    ln -s "$destination/bin/az" "$stable"
    [ "$(cf_hash "$stable")" = "$actual_digest" ] || fail "$package installed bytes"
    check_search 200 0 EXTRACTED_UNVERIFIED 1 '<div data-asin="B000CCFXYY"></div>'
    check_search 200 3 CONFIRMED_EMPTY 0 '<div id="search">No results for fixture</div>'
    check_search 200 5 CHALLENGE 0 '<title>Robot Check</title><div data-asin="B000CCFXYY"></div>'
    check_search 503 22 HTTP_ERROR 0 '<div data-asin="B000CCFXYY"></div>'
    check_search 000 7 TRANSPORT_ERROR 0 ''
    # The upstream suite supplies both HTML and Creators fixtures. Its test
    # resolves ../bin/az relative to itself, so run it inside each prefix.
    cp "$checkout/test/az-test.sh" "$prefix/test/"
    AZ_SHELL=/usr/bin/env bash "$prefix/test/az-test.sh"
    printf 'PASS %s on host, AZ %s sha256 %s\n' "$package" "$actual" "$actual_digest"
done
