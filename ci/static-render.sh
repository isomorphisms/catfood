# Sourced by the stage-zero Cat Food entrypoint. Never execute a producer
# from a checkout or copy an entire repository into a public directory.
render_error() {
    printf 'catfood render: %s\n' "$*" >&2
    exit 1
}

render_list() {
    names=$(awk '$1 !~ /^#/ && NF >= 4 { print $1 }' "${CATFOOD_MANIFEST:-$root/tools.tsv}") || return 1
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        state=undeclared
        if [ -f "$root/render/$name.tsv" ]; then state=declared; fi
        printf '%s\t%s\n' "$name" "$state"
    done <<INVENTORY
grease
$names
INVENTORY
}

render_stage() (
    export LC_ALL=C
    tool=$1
    revision=$2
    destination=$3
    case $tool in ''|*[!a-zA-Z0-9_.-]*|.|..) render_error 'invalid tool name' ;; esac
    lookup_tool "$tool" || render_error "unknown tool $tool"
    route=$root/render/$tool.tsv
    [ -f "$route" ] || render_error "no render route for $tool"
    case $revision in *[!0-9a-f]*) render_error 'expected lowercase commit ID' ;; esac
    [ "${#revision}" -eq 40 ] || render_error 'expected full commit ID'
    case $destination in /*) ;; *) render_error 'destination must be absolute' ;; esac
    if [ -e "$destination" ] || [ -L "$destination" ]; then
        render_error 'destination already exists'
    fi

    # A tool can be registered in several roles. Select by revision, even
    # if other checkouts of the same tool are present.
    candidates=$(where_inventory "$tool") || render_error "no verified checkout for $tool"
    tab=$(printf '\t')
    checkout=
    while IFS="$tab" read -r name role path; do
        head=$(source_closure_git -C "$path" rev-parse --verify HEAD)
        if [ "$head" = "$revision" ]; then
            checkout=$path
            break
        fi
    done <<CANDIDATES
$candidates
CANDIDATES
    [ -n "$checkout" ] || render_error "no verified $tool checkout at $revision"

    temp=$(mktemp -d "$(dirname "$destination")/.catfood-render.XXXXXXXX")
    trap 'rm -rf "$temp"' EXIT
    trap 'exit 1' HUP INT TERM
    mkdir "$temp/site"
    # Validate both columns before using either as a path. A route cannot
    # supply flags, pathspecs, hidden directories or a second index.
    awk -F '\t' '
        function valid(path) {
            return path ~ /^[A-Za-z0-9_][A-Za-z0-9_.-]*(\/[A-Za-z0-9_][A-Za-z0-9_.-]*)*$/
        }
        NF != 2 || !valid($1) || !valid($2) || seen[tolower($2)]++ {
            print "Invalid or duplicate render path at row " NR > "/dev/stderr"
            failed = 1
        }
        $2 == "index.html" { index_count++ }
        { print }
        END { exit (failed || index_count != 1) }
    ' "$route" > "$temp/paths" || render_error 'expected a file map with one index.html'
    while IFS="$tab" read -r source public; do
        entry=$(source_closure_git -C "$checkout" ls-tree "$revision" -- "$source")
        case $entry in
            '100644 blob '*|'100755 blob '*) ;;
            *) render_error "missing or non-regular file $source" ;;
        esac
        target=$temp/site/$public
        mkdir -p "$(dirname "$target")"
        source_closure_git -C "$checkout" cat-file blob "$revision:$source" > "$target"
        [ -s "$target" ] || render_error "empty asset $source"
        digest=$(sha256sum < "$target")
        printf '%s\t%s\t%s\t%s\n' "$tool" "$revision" "$public" "${digest%% *}" >> "$temp/receipt"
    done < "$temp/paths"
    # The temporary tree is on the destination filesystem. Never merge it
    # with another site's contents, even if the destination just appeared.
    mv -nT "$temp/site" "$destination"
    [ ! -d "$temp/site" ] || render_error 'destination appeared during staging'
    cat "$temp/receipt"
)
