#!/bin/sh
# Fresh host, real Git objects, no web server and no live fetch.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' HUP INT TERM
export CATFOOD_ROOT="$scratch/work bench" CATFOOD_CHECKOUTS="$scratch/checkouts.tsv"
source=$CATFOOD_ROOT/fixture
mkdir -p "$scratch/control" "$source/src"
cp -R "$root/ci" "$root/android" "$root/render" "$root/catfood" "$root/repository-aliases.tsv" "$scratch/control/"
controller=$scratch/control/catfood
"$root/catfood" render list > "$scratch/list"
awk '$1 !~ /^#/ && NF >= 4 {print $1}' "$root/tools.tsv" > "$scratch/expected"
{ echo grease; cat "$scratch/expected"; } > "$scratch/inventory"
cut -f1 "$scratch/list" | cmp - "$scratch/inventory"
for map in "$root"/render/*.tsv; do
    name=$(basename "$map" .tsv)
    grep -Fx "$(printf '%s\tdeclared' "$name")" "$scratch/list" >/dev/null
done

printf 'fixture https://github.com/example/fixture.git fixture none\n' > "$scratch/control/tools.tsv"
route=$scratch/control/render/fixture.tsv
printf 'start.htm\tindex.html\nsrc/app.js\tjs/app.js\n' > "$route"
git init -q "$source"
git -C "$source" remote add origin https://github.com/example/fixture.git
printf '<script src="js/app.js"></script>\n' > "$source/start.htm"
printf 'committed\n' > "$source/src/app.js"
printf 'private\n' > "$source/other"
ln -s other "$source/link"
git -C "$source" add .
git -C "$source" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm fixture
revision=$(git -C "$source" rev-parse HEAD)
printf 'dirty\n' > "$source/src/app.js"
cd "$scratch"
mkdir nested
"$controller" render fixture "$revision" "$scratch/one" > first
"$controller" render fixture "$revision" "$scratch/nested/second site" > second
cmp first second
diff -r one 'nested/second site'
[ "$(find one -type f | wc -l)" -eq 2 ]
[ "$(wc -l < first)" -eq 2 ]
[ "$(cat one/js/app.js)" = committed ]
cmp "$source/start.htm" one/index.html
awk -F '\t' -v sha="$revision" 'NF != 4 || $1 != "fixture" || $2 != sha {exit 1}
    {print $4 "  one/" $3}' first > checksums
sha256sum -c checksums

reject() {
    if "$controller" render "$@" > output 2> failure; then
        printf 'Unexpected render success: %s\n' "$*" >&2
        exit 1
    fi
    [ ! -s output ] && [ ! -e bad ] || exit 1
}
reject fixture "$revision" "$scratch/one"
reject fixture "$revision" relative
reject fixture HEAD "$scratch/bad"
reject fixture 0000000000000000000000000000000000000000 "$scratch/bad"
reject unknown "$revision" "$scratch/bad"
git -C "$source" remote set-url origin https://github.com/other/fixture.git
reject fixture "$revision" "$scratch/bad"
git -C "$source" remote set-url origin https://github.com/example/fixture.git
for row in 'link js/app.js' 'missing js/app.js' 'src/app.js ../escape' \
    'src/app.js /absolute' 'src/app.js index.html' 'src/app.js INDEX.HTML' \
    '../outside assets/app.js' 'src/app.js index.html/extra'; do
    { printf 'start.htm\tindex.html\n'; printf '%s\n' "$row" | tr ' ' '\t'; } > "$route"
    reject fixture "$revision" "$scratch/bad"
done
printf 'src/app.js\tjs/app.js\n' > "$route"
reject fixture "$revision" "$scratch/bad"
[ ! -e escape ]

# Standalone snapshots live in a separate checkout of the same repository.
# Keep the workbench at its own commit, with no index.html.
site="$scratch/browser snapshot"
git -C "$source" worktree add -q -b gh-pages "$site" "$revision"
printf '<title>Snapshot</title>\n' > "$site/index.html"
git -C "$site" add index.html
git -C "$site" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm site
snapshot=$(git -C "$site" rev-parse HEAD)
printf 'dirty\n' > "$site/index.html"
"$controller" register fixture workbench "$source" > /dev/null
"$controller" register fixture other "$site" > /dev/null
for name in analytic-continuation indras-pearls; do
    cp "$root/render/$name.tsv" "$route"
    reject fixture "$revision" "$scratch/bad"
    "$controller" render fixture "$snapshot" "$scratch/nested/$name" > receipt
    [ "$(find "nested/$name" -type f | wc -l)" -eq 1 ]
    git -C "$site" show "$snapshot:index.html" | cmp - "nested/$name/index.html"
    digest=$(sha256sum < "nested/$name/index.html")
    printf 'fixture\t%s\tindex.html\t%s\n' "$snapshot" "${digest%% *}" | cmp - receipt
done
printf 'Static rendering checks passed\n'
