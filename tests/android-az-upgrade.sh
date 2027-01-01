#!/bin/sh
# Offline, synthetic device observations. Install real ARM archives and scripts
# without running Android executables on the Linux host.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
[ "$#" -eq 2 ] || { echo 'usage: android-az-upgrade.sh BUNDLE_CACHE AZ_GIT_CHECKOUT' >&2; exit 2; }
cache=$1
az=$2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
old=$tmp/previous
mkdir -p "$old" "$tmp/bin" "$tmp/downloads"
git -C "$root" archive 9599dd1ba25227d34fe682f9e8a5e710590b24b5 android tools.tsv > "$tmp/old.tar"
tar -xf "$tmp/old.tar" -C "$old"
grep -Fx 'https://github.com/isomorphisms/az	https://github.com/Ashtray-Archer/az	1344038678' \
    "$root/repository-aliases.tsv" >/dev/null
cp "$root/tests/android-properties.sh" "$tmp/bin/getprop"
printf '#!/bin/sh\nexit 77\n' > "$tmp/bin/curl"
chmod +x "$tmp/bin/"*
export CATFOOD_GETPROP="$tmp/bin/getprop" PATH="$tmp/bin:$PATH"
unset CATFOOD_ANDROID_ONLY CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS_SHA256
hash() { result=$(sha256sum "$1") || exit 1; printf '%s\n' "${result%% *}"; }
# Preserve the entire Grease + AZ suite, including the unchanged Abe command.
# Build separate test approvals for both inventories before any installation.
prepare() {
    export CATFOOD_ANDROID_PACKAGES="$tmp/$2.packages"
    if [ "$mode" = normal ]; then
        awk '/^(az|abe|grease)-/' "$1/android/packages.tsv" > "$CATFOOD_ANDROID_PACKAGES"
    else
        cp "$1/android/packages.tsv" "$CATFOOD_ANDROID_PACKAGES"
    fi
    sh "$1/android/obligations.sh" build "$tmp/$2.approval"
    awk -F '\t' '/^(az|abe|grease)-/ && !seen[$1]++ {print $1, $6, $9, $11}' "$CATFOOD_ANDROID_PACKAGES" > "$tmp/entries"
    while read -r name revision checksum entry; do
        file=$tmp/downloads/$name-$checksum
        case $name in
            grease-*) cp "$cache/$name.tar.gz" "$file" ;;
            *) git -C "$az" show "$revision:$entry" > "$file" ;;
        esac
        test "$(hash "$file")" = "$checksum"
    done < "$tmp/entries"
}

upgrade() (
    export CATFOOD_TARGET="$1" CATFOOD_DEVICE_ID="synthetic-$1"
    export CATFOOD_ROOT="$tmp/$1 $2" CATFOOD_CACHE="$tmp/cache"
    case $1 in phone) lane=phone ;; *) lane=tablet ;; esac
    package=az-$lane
    receipts=$CATFOOD_ROOT/receipts
    command=$CATFOOD_ROOT/bin/az
    mkdir -p "$CATFOOD_ROOT/bin"
    printf 'user data\n' > "$CATFOOD_ROOT/bin/mine"
    cp -R "$tmp/downloads" "$CATFOOD_ROOT/"
    export CATFOOD_ANDROID_PACKAGES="$tmp/old.packages"
    export CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$tmp/old.approval"
    CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256=$(hash "$tmp/old.approval")
    export CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256
    if [ "$2" = normal ]; then
        sh "$old/android/install.sh" > /dev/null
    else
        for previous in grease-$lane az-$lane abe-$lane; do
            CATFOOD_ANDROID_ONLY=$previous sh "$old/android/install.sh" > /dev/null
        done
    fi
    receipt=$receipts/$1-$package.tsv
    prior=$(hash "$receipt")
    grease=$(hash "$receipts/$1-grease-$lane.tsv")
    abe=$(hash "$receipts/$1-abe-$lane.tsv")
    abe_link=$(readlink "$CATFOOD_ROOT/bin/abe")
    abe_hash=$(hash "$abe_link")
    original=$(readlink "$command")
    old_hash=$(hash "$original")
    export CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS="$tmp/old.approval"
    export CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS_SHA256="$CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256"
    export CATFOOD_ANDROID_PACKAGES="$tmp/new.packages"
    export CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$tmp/new.approval"
    CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256=$(hash "$tmp/new.approval")
    if [ "$2" = targeted ]; then export CATFOOD_ANDROID_ONLY=$package; fi
    status=0
    CATFOOD_ANDROID_PACKAGES="$tmp/unrelated.packages" \
        CATFOOD_ANDROID_APPROVED_OBLIGATIONS="$tmp/unrelated.approval" \
        CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256=$(hash "$tmp/unrelated.approval") \
        sh "$root/android/install.sh" > "$tmp/unrelated.log" 2>&1 || status=$?
    test "$status" = 3
    grep -F 'failed revalidation' "$tmp/unrelated.log" >/dev/null
    test "$(hash "$receipt")" = "$prior"
    test "$(readlink "$command")" = "$original"
    if [ "$1/$2" = c67/normal ]; then
        # Neither a corrupt installed dependency nor a failed transfer may
        # invalidate the previous AZ receipt or lose its working command.
        engine=$(readlink "$CATFOOD_ROOT/bin/ysh")
        cp "$engine" "$tmp/engine"
        printf 'altered' >> "$engine"
        status=0
        sh "$root/android/install.sh" > "$tmp/altered.log" 2>&1 || status=$?
        test "$status" = 3
        cp "$tmp/engine" "$engine"
        digest=$(awk -v p="$package" '$1==p {print $9}' "$tmp/new.packages")
        download=$CATFOOD_ROOT/downloads/$package-$digest
        mv "$download" "$tmp/missing"
        status=0
        sh "$root/android/install.sh" > "$tmp/missing.log" 2>&1 || status=$?
        test "$status" = 77
        test "$(hash "$receipt")" = "$prior"
        test "$(hash "$receipts/$1-grease-$lane.tsv")" = "$grease"
        test "$(readlink "$command")" = "$original"
        mv "$tmp/missing" "$download"
    fi
    sh "$root/android/install.sh" > /dev/null
    revision=$(awk -v package="$package" '$1==package {print $7}' "$tmp/new.packages")
    test "$(readlink "$command")" = "$CATFOOD_ROOT/packages/$package/$revision/bin/az"
    git -C "$az" show "$revision:bin/az" > "$tmp/expected"
    cmp "$tmp/expected" "$command"
    test "$(hash "$command")" != "$old_hash"
    test "$(hash "$original")" = "$old_hash"
    test "$(hash "$receipts/history/$1-$package-$prior.tsv")" = "$prior"
    test "$(hash "$receipts/$1-grease-$lane.tsv")" = "$grease"
    test "$(readlink "$CATFOOD_ROOT/bin/abe")" = "$abe_link"
    test "$(hash "$abe_link")" = "$abe_hash"
    if [ "$2" = targeted ]; then test "$(hash "$receipts/$1-abe-$lane.tsv")" = "$abe"; fi
    test "$(cat "$CATFOOD_ROOT/bin/mine")" = 'user data'
    sh "$root/android/check.sh" authorize "$receipt" "$1" "$CATFOOD_DEVICE_ID" installation >/dev/null
    current=$(hash "$receipt")
    unset CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS_SHA256
    sh "$root/android/install.sh" > /dev/null
    test "$(hash "$receipt")" = "$current"
    printf 'PASS synthetic %s %s %s -> %s\n' "$1" "$2" "$old_hash" "$revision"
)
for mode in normal targeted; do
    if [ "$mode" = normal ]; then
        # Install the entire suite in order. Targeted runs below instead
        # retain the complete production inventories in both approvals.
        export CATFOOD_TOOLS="$tmp/tools" CATFOOD_ANDROID_DELIVERY="$tmp/delivery"
        export CATFOOD_ANDROID_RESTRICTIONS="$tmp/restrictions"
        : > "$CATFOOD_ANDROID_RESTRICTIONS"
        awk '$1=="az"' "$root/tools.tsv" > "$CATFOOD_TOOLS"
        awk '$1=="az" || $1=="grease"' "$root/android/delivery.tsv" > "$CATFOOD_ANDROID_DELIVERY"
    else
        unset CATFOOD_TOOLS CATFOOD_ANDROID_DELIVERY CATFOOD_ANDROID_RESTRICTIONS
    fi
    prepare "$old" old
    prepare "$root" new
    # Same new bytes and revision, independently projected unrelated owner.
    sed 's@Ashtray-Archer/az@unrelated/az@g' "$tmp/new.packages" > "$tmp/unrelated.packages"
    CATFOOD_ANDROID_PACKAGES="$tmp/unrelated.packages" \
        sh "$root/android/obligations.sh" build "$tmp/unrelated.approval"
    for target in phone c67 tablet; do upgrade "$target" "$mode"; done
done
