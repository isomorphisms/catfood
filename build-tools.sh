#!/bin/sh
set -eu

build_locale=${CATFOOD_LOCALE:-C.UTF-8}
LANG=$build_locale
LC_ALL=$build_locale
export LANG LC_ALL

workspace=${CATFOOD_ROOT:-/opt}
build_root=${CATFOOD_BUILD_ROOT:-$workspace/.build}
jobs=${CATFOOD_JOBS:-2}
stamps=$build_root/stamps

mkdir -p "$build_root" "$stamps"

revision() {
    git -C "$1" rev-parse HEAD
}

needs_build() {
    name=$1
    repo=$2
    stamp=$stamps/$name
    rev=$(revision "$repo")
    [ ! -f "$stamp" ] || [ "$(cat "$stamp")" != "$rev" ]
}

mark_built() {
    name=$1
    repo=$2
    revision "$repo" > "$stamps/$name"
}

needs_state_build() {
    name=$1
    state=$2
    stamp=$stamps/$name
    [ ! -f "$stamp" ] || [ "$(cat "$stamp")" != "$state" ]
}

mark_state_built() {
    name=$1
    state=$2
    printf '%s\n' "$state" > "$stamps/$name"
}

grease_smoke() {
    actual=$("$1" -c 'var answer = 6 * 7; write -- "grease=$answer"')
    [ "$actual" = grease=42 ] || {
        printf 'Grease smoke returned:\n%s\n' "$actual" >&2
        return 1
    }
    actual=$("$1" -c 'false ∨ echo canonical-grease')
    [ "$actual" = canonical-grease ]
}

grease_d() (
    # The package owns the platform check, compiler lock and exact source
    # validation. Run these checks even when reusing a local build.
    git -C "$checkout" cat-file -e HEAD:host/linux-d.mk
    git -C "$checkout" diff --quiet HEAD -- host/
    # An inherited dry run or ignore-errors flag can bypass verification.
    unset MAKEFLAGS GNUMAKEFLAGS MFLAGS MAKEFILES
    make -s -C "$checkout" -f host/linux-d.mk "$1" OUTPUT="$2" JOBS="$jobs"
)

grease_d_stamp() {
    digest=$(sha256sum < "$1/bin/grease")
    printf 'grease-linux-d-v1 %s %s\n' "$state" "${digest%% *}"
}

build_grease_d() {
    package=$build_root/grease-d/$grease_head
    stamp=$stamps/grease-d-$grease_head
    if [ -e "$package" ] || [ -L "$package" ]; then
        grease_d verify "$package"
        [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$(grease_d_stamp "$package")" ] || {
            echo 'Grease D cache stamp mismatch; leaving the installation untouched' >&2
            return 1
        }
    else
        [ ! -e "$stamp" ] && [ ! -L "$stamp" ] || {
            echo 'Grease D package missing for existing stamp' >&2
            return 1
        }
        printf '%s\n' 'building Grease D from its pinned source'
        mkdir -p "$build_root/grease-d"
        grease_d package "$stage/package"
        grease_d verify "$stage/package"
        grease_smoke "$stage/package/bin/grease"
        grease_d_stamp "$stage/package" > "$stage/stamp"
        mv -T "$stage/package" "$package"
        mv -T "$stage/stamp" "$stamp"
    fi
    engine_output=$package/bin/grease
}

build_grease_python2() {
    python_source=$repo/Python-2.7.13
    python_build=$grease_build/python2
    python_prefix=$grease_build/python2-prefix
    python=$python_build/python
    engine_output=$grease_build/bin/grease-python2
    if [ ! -x "$engine_output" ] || needs_state_build grease-python2 "$state"; then
        printf '%s\n' 'building Grease from its pinned source'
        rm -rf "$python_build" "$python_prefix"
        rm -f "$grease_build/bin/python2"
        cp -R "$python_source" "$python_build"
        # Recent glibc declares sinpi. Keep CPython 2.7.13's private
        # implementation under a distinct name in the build copy only.
        sed 's/sinpi(/python2_sinpi(/g' "$python_source/Modules/mathmodule.c" \
            > "$python_build/Modules/mathmodule.c"

        # Grease's development interpreter is Python 2.  Its vendored source
        # is intentionally built outside the checkout so feeding a newer
        # Grease revision never mistakes generated files for local edits.
        (
            cd "$python_build"
            touch Include/Python-ast.h Python/Python-ast.c
            # Python 2.7.13 defines bool/true/false in Include/asdl.h.
            # Keep C23's keywords out of this vendored interpreter build only.
            CFLAGS="${CFLAGS:+$CFLAGS }-std=gnu17" \
                ./configure --prefix="$python_prefix" --without-ensurepip
            make -j"$jobs" python
            make -j"$jobs" sharedmods
            make inclinstall
        )
        ln -s "$python" "$grease_build/bin/python2"

        (
            cd "$repo"
            PATH="$grease_build/bin:$PATH"
            export PATH
            ./configure
            build/stamp.sh write-git-commit
            build/py.sh py-source
            build/py.sh pylibc
            build/py.sh posix_
            build/py.sh fanos
            build/py.sh fastfunc
        )

        {
            printf '%s\n' '#!/bin/sh'
            printf '%s\n' '# catfood Grease source launcher'
            printf 'PYTHONPATH="%s:%s/vendor"\n' "$repo" "$repo"
            printf 'export PYTHONPATH\n'
            printf 'exec "%s" "%s/bin/oils_for_unix.py" ysh "$@"\n' "$python" "$repo"
        } > "$stage/launcher"
        chmod 0755 "$stage/launcher"
        mv -f "$stage/launcher" "$engine_output"
        mark_state_built grease-python2 "$state"
    fi
}

build_grease() (
    checkout=$workspace/grease
    repo=$checkout/source
    grease_build=$build_root/grease
    output=$grease_build/bin/grease
    engine=${CATFOOD_GREASE_ENGINE:-python2}
    case $engine in
        python2) [ -e "$repo/.git" ] || exit 0 ;;
        d) [ -e "$repo/.git" ] || { echo 'Grease D requires the source submodule' >&2; exit 1; } ;;
        *) echo 'CATFOOD_GREASE_ENGINE must be python2 or d' >&2; exit 2 ;;
    esac
    grease_head=$(revision "$checkout")
    source_pin=$(git -C "$checkout" rev-parse HEAD:source)
    [ "$(revision "$repo")" = "$source_pin" ] || { echo 'Grease source pin mismatch' >&2; exit 1; }
    state="$grease_head $source_pin"
    build_root=$(cd "$build_root" && pwd -P)
    reference=$grease_build/bin/grease-python2
    for path in "$grease_build" "$grease_build/bin" "$output" "$reference" "$stamps" \
            "$stamps/grease" "$stamps/grease-python2" "$build_root/grease-d" "$stamps/grease-d-$grease_head"; do
        [ ! -L "$path" ] || { printf 'Refusing Grease symlink %s\n' "$path" >&2; exit 1; }
    done
    mkdir -p "$grease_build/bin"
    stage=$(mktemp -d "$build_root/.grease.XXXXXXXX")
    trap 'rm -rf "$stage"' EXIT

    if [ -e "$reference" ] && ! head -c 64 "$reference" | grep -Fxq '# catfood Grease source launcher'; then
        printf 'Unmanaged Grease reference %s; leaving it alone\n' "$reference" >&2
        exit 1
    fi
    # Recognise launchers from the original two-hash builder, retaining
    # their prefix and stamp across a switch to the D package.
    if [ -e "$output" ]; then
        [ -f "$output" ] || { echo 'Expected a regular Grease executable' >&2; exit 1; }
        previous=$(cat "$stamps/grease")
        if [ ! -e "$reference" ] && head -c 64 "$output" | grep -Fxq '# catfood Grease source launcher'; then
            ln "$output" "$reference"
            mark_state_built grease-python2 "$previous"
        elif [ ! "$output" -ef "$reference" ] && [ ! "$output" -ef "$build_root/grease-d/${previous%% *}/bin/grease" ]; then
            printf 'Unmanaged Grease executable %s; leaving it alone\n' "$output" >&2
            exit 1
        fi
    fi
    case $engine in
        d) build_grease_d ;;
        python2) build_grease_python2 ;;
    esac
    grease_smoke "$engine_output"
    if [ ! "$engine_output" -ef "$output" ]; then
        ln "$engine_output" "$stage/grease"
        mv -f "$stage/grease" "$output"
    fi
    printf '%s\n' "$state" > "$stage/state"
    mv -f "$stage/state" "$stamps/grease"
)

build_idric() {
    repo=$workspace/Idric
    output=$repo/build/exec/idris2
    [ -d "$repo/.git" ] || return 0

    if [ ! -x "$output" ] || needs_build idric "$repo"; then
        printf '%s\n' 'building Idriç'
        (
            cd "$repo"
            PATH="$repo/.tools/bin:$PATH" JOBS=$jobs sh ./edric all
        )
        mark_built idric "$repo"
    fi

    "$output" --version >/dev/null
}

build_idric_net() {
    repo=$workspace/Idric-Net
    idric=$workspace/Idric
    compiler=$idric/build/exec/idris2
    [ -d "$repo/.git" ] || return 0
    [ -x "$compiler" ] || {
        printf '%s\n' 'Idric-Net needs the built Idriç compiler' >&2
        return 1
    }

    state="$(revision "$repo") $(revision "$idric")"
    if needs_state_build idric-net "$state"; then
        printf '%s\n' 'installing Idric-Net'
        (
            cd "$repo"
            PATH="$idric/.tools/bin:$PATH" \
            IDRIS2_PREFIX="$idric/bootstrap-build" \
                "$compiler" --install idric-net.ipkg
        )
        mark_state_built idric-net "$state"
    fi
}

build_fieldmouse() {
    repo=$workspace/fieldmouse
    idric=$workspace/Idric
    compiler=$idric/build/exec/idris2
    output=$repo/build/exec/fieldmouse
    [ -d "$repo/.git" ] || return 0
    [ -x "$compiler" ] || {
        printf '%s\n' 'Fieldmouse needs the built Idriç compiler' >&2
        return 1
    }

    state="$(revision "$repo") $(revision "$idric")"
    if [ ! -x "$output" ] || needs_state_build fieldmouse "$state"; then
        printf '%s\n' 'building Fieldmouse'
        rm -rf "$repo/build"
        (
            cd "$repo"
            PATH="$idric/.tools/bin:$PATH" \
            IDRIS2_PREFIX="$idric/bootstrap-build" \
                "$compiler" --build fieldmouse.ipkg
        )
        mark_state_built fieldmouse "$state"
    fi

    expected=$(printf 'sum 10.0\nok')
    actual=$("$output" -e 'var total = 0; var i = 1; while (i <= 4) { total = total + i; i = i + 1; } console.log("sum", total); if (total === 10) console.log("ok");')
    [ "$actual" = "$expected" ] || {
        printf 'Fieldmouse smoke returned:\n%s\n' "$actual" >&2
        return 1
    }
}

build_icu() {
    repo=$workspace/icu
    idric=$workspace/Idric
    compiler=$idric/build/exec/idris2
    output=$repo/build/exec/icu
    [ -d "$repo/.git" ] || return 0
    [ -x "$compiler" ] || {
        printf '%s\n' 'ICU needs the built Idriç compiler' >&2
        return 1
    }

    state="$(revision "$repo") $(revision "$idric")"
    if [ ! -x "$output" ] || needs_state_build icu "$state"; then
        printf '%s\n' 'building ICU'
        (
            cd "$repo"
            PATH="$idric/.tools/bin:$PATH" \
            IDRIS2_PREFIX="$idric/bootstrap-build" \
                make -j"$jobs" IDRIC="$compiler"
        )
        mark_state_built icu "$state"
    fi

    [ -x "$output" ] || {
        printf '%s\n' 'ICU did not produce build/exec/icu' >&2
        return 1
    }
}

build_ib() {
    repo=$workspace/ib
    idric=$workspace/Idric
    compiler=$idric/build/exec/idris2
    output=$repo/src/build/exec/ib-smoke
    [ -d "$repo/.git" ] || return 0
    [ -x "$compiler" ] || {
        printf '%s\n' 'IB needs the built Idriç compiler' >&2
        return 1
    }

    state="$(revision "$repo") $(revision "$idric")"
    if [ ! -x "$output" ] || needs_state_build ib "$state"; then
        printf '%s\n' 'building IB'
        rm -rf "$repo/src/build"
        (
            cd "$repo/src"
            PATH="$idric/.tools/bin:$PATH" \
            IDRIS2_PREFIX="$idric/bootstrap-build" \
                "$compiler" Smoke.idric -o ib-smoke
        )
        mark_state_built ib "$state"
    fi

    "$output" >/dev/null
}

build_ithon() {
    repo=$workspace/ithon
    build=$build_root/ithon
    output=$build/python
    [ -d "$repo/.git" ] || return 0

    if [ ! -x "$output" ] || needs_build ithon "$repo"; then
        printf '%s\n' 'building Ithon'
        rm -rf "$build"
        mkdir -p "$build"
        (
            cd "$build"
            "$repo/configure" --with-pydebug
            make -j"$jobs"
            ./python -m test -v test_ithon_syntax
        )
        mark_built ithon "$repo"
    fi

    "$output" -c 'x ← 42; assert x == 42'
}

build_ir() {
    repo=$workspace/ir
    source=$build_root/ir-source
    build=$source/code
    runtime=$workspace/r
    output=$runtime/bin/R
    library=$build_root/r-library
    [ -d "$repo/.git" ] || return 0

    if [ ! -x "$output" ] || needs_build ir "$repo"; then
        printf '%s\n' 'building IR'
        rm -rf "$source" "$runtime"
        mkdir -p "$source"

        # Build a committed snapshot in place.  IR's configured base-package
        # DESCRIPTION files declare UTF-8; keeping them beside the Rd sources
        # lets the bootstrap documentation parser honor that declaration while
        # leaving the live checkout clean for future refreshes.
        git -C "$repo" archive HEAD code |
            tar --no-same-owner -x -C "$source"

        (
            cd "$build"
            sh ./configure \
                --prefix="$runtime" \
                --with-x=no \
                --without-tcltk \
                --without-recommended-packages \
                --disable-java
            grep -Fx 'Encoding: UTF-8' src/library/base/DESCRIPTION >/dev/null
            grep -Fx 'Encoding: UTF-8' src/library/stats/DESCRIPTION >/dev/null
            make -j"$jobs"
            make install
        )
        mark_built ir "$repo"
    fi

    mkdir -p "$library"
    R_LIBS_USER="$library" \
        "$output" --vanilla --slave \
        -e 'answer ← 8 ÷ 2; stopifnot((answer = 4))'
}

# Amazon.jobs is an opt-in host build until the exact Idriç/contrib build
# and independent AICI acceptance are qualified. Never substitute Python.
build_amazon_jobs() {
    [ "${CATFOOD_BUILD_AMAZON_JOBS:-0}" = 1 ] || return 0

    repo=$workspace/idric-cli
    idric=$workspace/Idric
    compiler=$idric/build/exec/idris2
    output=$repo/build/exec/amazon-jobs
    [ -d "$repo/.git" ] || {
        printf '%s\n' 'Cat Food Amazon.jobs: idric-cli checkout absent' >&2
        return 1
    }
    [ -x "$compiler" ] || {
        printf '%s\n' 'Cat Food Amazon.jobs: Idriç compiler absent' >&2
        return 1
    }

    state="$(revision "$repo") $(revision "$idric")"
    if [ ! -x "$output" ] || needs_state_build amazon-jobs "$state"; then
        # ./edric all bootstraps the compiler but does not install contrib.
        # Install the contributor JSON package into the same compiler prefix
        # before compiling this application; no Python/jq fallback is allowed.
        (
            cd "$idric"
            PATH="$idric/.tools/bin:$PATH" \
            make -C _/libs/contrib install \
              IDRIS2="$compiler" \
              IDRIS2_PREFIX="$idric/bootstrap-build" \
              IDRIS2_PATH="$idric/_/libs/contrib/build/ttc:$idric/_/libs/base/build/ttc"
        )
        printf '%s\n' 'building Amazon.jobs Idriç CLI (opt-in)'
        (
            cd "$repo"
            PATH="$idric/.tools/bin:$PATH" \
            IDRIS2_PREFIX="$idric/bootstrap-build" \
                "$compiler" -p contrib checkpoints/amazon-jobs/AmazonJobs.idric -o amazon-jobs
        )
        [ -x "$output" ] || {
            printf '%s\n' 'Amazon.jobs build produced no executable' >&2
            return 1
        }
        "$output" --self-test
        mark_state_built amazon-jobs "$state"
    fi
    "$output" --self-test >/dev/null
}

build_grease
build_idric
build_amazon_jobs
build_fieldmouse
build_idric_net
build_icu
build_ib
build_ithon
build_ir

printf '%s\n' 'cat food core tools are built'
