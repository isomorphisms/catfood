#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
checker=$root/check-manifest.sh
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT HUP INT TERM

good=$temporary/good.tsv
printf '%s\n' \
    '# fixture' \
    'one https://github.com/example/one.git main none' \
    'two https://github.com/example/two.git feature/branch recursive' \
    'three https://github.com/example/three.git Idriç none' \
    'four https://github.com/example/four.git how-long+how-wide none' \
    'five https://github.com/example/five.git main skip' \
    > "$good"
CATFOOD_MANIFEST=$good sh "$checker" >/dev/null

expect_failure() {
    name=$1
    shift
    fixture=$temporary/$name.tsv
    printf '%s\n' "$@" > "$fixture"
    if CATFOOD_MANIFEST=$fixture sh "$checker" >/dev/null 2>&1; then
        printf 'manifest fixture unexpectedly passed: %s\n' "$name" >&2
        exit 1
    fi
}

expect_failure fields \
    'one https://github.com/example/one.git main'
expect_failure unsafe-name \
    '../one https://github.com/example/one.git main none'
expect_failure parent-name \
    '.. https://github.com/example/one.git main none'
expect_failure repository \
    'one git@github.com:example/one.git main none'
expect_failure branch-colon \
    'one https://github.com/example/one.git bad:branch none'
expect_failure branch-dotdot \
    'one https://github.com/example/one.git bad..branch none'
expect_failure branch-reflog \
    'one https://github.com/example/one.git bad@{branch none'
expect_failure branch-lock \
    'one https://github.com/example/one.git bad.lock none'
expect_failure branch-hidden-component \
    'one https://github.com/example/one.git feature/.hidden none'
expect_failure submodules \
    'one https://github.com/example/one.git main sometimes'
expect_failure duplicate-name \
    'one https://github.com/example/one.git main none' \
    'one https://github.com/example/two.git main none'
expect_failure duplicate-repository \
    'one https://github.com/example/one.git main none' \
    'two https://github.com/example/one.git main none'

az_repository=https://github.com/Ashtray-Archer/az.git
expect_failure transferred-duplicate "az $az_repository az none" \
    'old-az https://github.com/isomorphisms/az.git main none'
expect_failure case-duplicate "az $az_repository az none" \
    'old-az https://github.com/ashtray-archer/az.git az none'
expect_failure different-names-same-source \
    'backup https://github.com/Isomorphisms/idric-cli.git main none' \
    'idric-cli https://github.com/dilapidated-shed/idric-cli.git cli none'
az_manifest=$temporary/az.tsv
printf 'az %s az none\n' "$az_repository" > "$az_manifest"
expect_failure az-wrong-origin 'az https://github.com/isomorphisms/az.git az none'
expect_failure az-wrong-branch "az $az_repository main none"
expect_failure az-submodule-policy "az $az_repository az recursive"

# Replay ls-remote observations at the real checker's transport boundary. The
# unmerged producer revision is deliberately a failing input to this test.
mkdir "$temporary/bin"
cat > "$temporary/bin/git" <<'EOF'
#!/bin/sh
[ "$#" -eq 5 ] && [ "$1 $2 $3" = 'ls-remote --exit-code --heads' ] &&
    [ "$4" = https://github.com/Ashtray-Archer/az.git ] && [ "$5" = refs/heads/az ] || exit 97
printf '%s\t%s\n' "$OBSERVED_HEAD" "$5"
EOF
chmod +x "$temporary/bin/git"
probe_az() {
    PATH="$temporary/bin:$PATH" OBSERVED_HEAD=$1 CATFOOD_MANIFEST="$az_manifest" \
        sh "$checker" --remote > "$temporary/result" 2>&1
}
baseline=249c02b5669c1f6c9682fa5848b1b946e147a7ce
changed=5e3b55c85918d0cbdaa5f08432d5629de151286b
probe_az "$baseline"
grep -F "$baseline PINNED_KNOWN_BAD (source identity only)" "$temporary/result" >/dev/null
if probe_az "$changed"; then
    printf '%s\n' 'unreviewed producer revision was accepted' >&2; exit 1
fi
for expected in "$baseline" "$changed" bin/az test/az-test.sh ci/az-consumers.tsv \
        update-tools.ysh doctor.sh .github/workflows/followers.yml android/packages.tsv \
        tasks/product-lookup/amazon-az.sh scripts/amazon-az; do
    grep -F "$expected" "$temporary/result" >/dev/null
done

printf '%s\n' 'manifest failure fixtures passed'
