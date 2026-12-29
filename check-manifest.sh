#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
. "$root/ci/repositories.sh"
manifest=${CATFOOD_MANIFEST:-$root/tools.tsv}

awk '
    function unsafe_branch(branch) {
        return branch == "" || branch == "@" ||
               branch ~ /^-/ || branch ~ /^\./ || branch ~ /\.$/ ||
               branch ~ /^\// || branch ~ /\/$/ ||
               branch ~ /[[:cntrl:]]/ ||
               index(branch, "..") || index(branch, "@{") ||
               index(branch, "//") || index(branch, "/.") ||
               branch ~ /[.]lock(\/|$)/ ||
               index(branch, "~") || index(branch, "^") ||
               index(branch, ":") || index(branch, "?") ||
               index(branch, "*") || index(branch, "[") ||
               index(branch, "\\")
    }

    /^[[:space:]]*($|#)/ { next }
    FILENAME == ARGV[1] {
        # Verified transfers bind either spelling to one repository ID.
        identity[tolower($1)] = identity[tolower($2)] = $3
        next
    }

    NF != 4 {
        printf "%s:%d: expected four fields, found %d\n", FILENAME, NR, NF > "/dev/stderr"
        failed = 1
        next
    }

    $1 == "." || $1 == ".." || $1 !~ /^[[:alnum:]_.-]+$/ {
        printf "%s:%d: unsafe checkout name: %s\n", FILENAME, NR, $1 > "/dev/stderr"
        failed = 1
    }

    $2 !~ /^https:\/\/github[.]com\/[^/]+\/[^/]+[.]git$/ {
        printf "%s:%d: repository must be an explicit GitHub HTTPS .git URL: %s\n", FILENAME, NR, $2 > "/dev/stderr"
        failed = 1
    }

    unsafe_branch($3) {
        printf "%s:%d: unsafe branch name: %s\n", FILENAME, NR, $3 > "/dev/stderr"
        failed = 1
    }

    $4 != "none" && $4 != "recursive" && $4 != "skip" {
        printf "%s:%d: submodules must be none, recursive, or skip: %s\n", FILENAME, NR, $4 > "/dev/stderr"
        failed = 1
    }

    seen_name[$1]++ {
        printf "%s:%d: duplicate checkout name: %s\n", FILENAME, NR, $1 > "/dev/stderr"
        failed = 1
    }

    {
        key = tolower($2)
        sub(/[.]git$/, "", key)
        if (key in identity) key = identity[key]
    }
    seen_repository[key]++ {
        printf "%s:%d: duplicate repository: %s\n", FILENAME, NR, $2 > "/dev/stderr"
        failed = 1
    }

    END { exit failed }
' "$catfood_repository_aliases" "$manifest"

# The workbench follows this branch. Its separately reviewed head records the
# observed producer material, including known-bad revisions.
az_contract=$(awk -v default_manifest="$root/tools.tsv" '
    /^[[:space:]]*($|#)/ { next }
    FILENAME == ARGV[1] {
        if (++pins != 1 || NF != 6 || $1 != "az" || length($5) != 40 ||
            $5 ~ /[^0-9a-f]/ || $6 != "PINNED_KNOWN_BAD") {
            print "AZ dependency contract: invalid production baseline in " FILENAME > "/dev/stderr"
            failed = 1
        }
        repository=$2; branch=$3; submodules=$4; revision=$5; status=$6
        next
    }
    $1 == "az" {
        rows++
        if ($2 != repository || $3 != branch || $4 != submodules) {
            print "AZ dependency drift: expected " repository " " branch " " submodules ", observed " $2 " " $3 " " $4 > "/dev/stderr"
            print "Review tools.tsv, repository-aliases.tsv and ci/az-consumers.tsv" > "/dev/stderr"
            failed = 1
        }
    }
    END {
        if (pins != 1 || (ARGV[2] == default_manifest && rows != 1)) {
            print "AZ dependency contract: missing production baseline or workbench manifest row" > "/dev/stderr"
            failed = 1
        }
        if (failed) exit 1
        print revision, status
    }
' "$root/ci/az-consumers.tsv" "$manifest")

case ${1:-} in
    '')
        ;;
    --remote)
        command -v git >/dev/null 2>&1 || {
            printf '%s\n' 'remote manifest checking needs git' >&2
            exit 127
        }

        failures=0
        while read -r name repository branch submodules || [ -n "${name:-}" ]; do
            case ${name:-} in
                ''|'#'*) continue ;;
            esac

            if ! remote=$(git ls-remote --exit-code --heads "$repository" "refs/heads/$branch"); then
                printf '%-32s missing remote branch %s\n' "$name" "$branch" >&2
                failures=1
                continue
            fi
            if [ "$name" = az ]; then
                expected=${az_contract% *}
                ref=refs/heads/$branch
                if [ "$remote" != "$(printf '%s\t%s' "$expected" "$ref")" ]; then
                    printf 'AZ dependency drift: expected %s %s at %s; observed %s\n' "$repository" "$ref" "$expected" "$remote" >&2
                    printf '%s\n' \
                        'Review upstream bin/az and test/az-test.sh against the recorded source.' \
                        'Review ci/az-consumers.tsv, update-tools.ysh launchers, doctor.sh and .github/workflows/followers.yml keyless HTML and credentialed token/catalog price fixtures. Check challenge/empty search separately.' \
                        'Review android/packages.tsv ABI-specific pins and the Kitchen tasks/product-lookup/amazon-az.sh and Flexible Pipes scripts/amazon-az consumers.' >&2
                    failures=1
                    continue
                fi
                printf '%-32s %s %s %s (source identity only)\n' "$name" "$branch" "$expected" "${az_contract#* }"
            else
                printf '%-32s %s\n' "$name" "$branch"
            fi
        done < "$manifest"
        [ "$failures" -eq 0 ]
        ;;
    *)
        printf 'usage: %s [--remote]\n' "$0" >&2
        exit 2
        ;;
esac

printf '%s\n' 'cat food manifest is valid'
