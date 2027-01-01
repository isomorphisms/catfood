#!/bin/sh
set -eu

root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$root/android/target.sh"
. "$root/android/content.sh"
tools=${CATFOOD_TOOLS:-"$root/tools.tsv"}
delivery=${CATFOOD_ANDROID_DELIVERY:-"$root/android/delivery.tsv"}
packages=${CATFOOD_ANDROID_PACKAGES:-"$root/android/packages.tsv"}
restrictions=${CATFOOD_ANDROID_RESTRICTIONS:-"$root/android/package-restrictions.tsv"}
awk -F '\t' '
    /^[[:space:]]*($|#)/ {next}
    NF != 4 || seen[$1]++ || $1 !~ /^[[:alnum:]_.-]+$/ ||
        $2 !~ /^(phone|c67|tablet)(,(phone|c67|tablet))*$/ || $3 == "" || $4 == "" {exit 1}
' "$restrictions" || { printf '%s\n' 'invalid Android package restrictions' >&2; exit 1; }

# Producer policy is independent of publication and physical acceptance.
awk -F '\t' '
    FNR == 1 {next}
    FILENAME == ARGV[1] {
        if (NF != 4 || seen[$1]++) exit 1
        if (($1 == "phone" && $2 == "MIRO_A1" && $3 == "armeabi-v7a" && $4 == "primary") ||
            ($1 == "c67" && $2 == "MIRO_C67" && $3 == "arm64-v8a" && $4 == "paired")) {
            abi[$2]=$3; priority[$2]=$4; count++; next
        }
        # Tablet is a separate active build target, not a conversation phone.
        if ($1 == "tablet" && $2 == "TAB_P10" && $3 == "arm64-v8a" && $4 == "active") {
            count++; next
        }
        exit 1
    }
    FILENAME == ARGV[2] {
        if (NF != 7 || !($1 in abi) || abi[$1] != $2 || priority[$1] != $5 || conversation[$1]++) exit 1
        conversations++
    }
    END {if (count != 3 || conversations != 2) exit 1}
' "$root/android/application-targets.tsv" "$root/android/conversation-targets.tsv" || {
    printf '%s\n' 'A1-primary/C67-paired producer policy mismatch' >&2
    exit 1
}

for file in "$tools" "$delivery" "$packages"; do
    [ -f "$file" ] || {
        printf 'Cat Food Android manifest is missing: %s\n' "$file" >&2
        exit 1
    }
done

awk -v tools="$tools" -v delivery="$delivery" -v packages="$packages" '
function fail(message) {
    print message > "/dev/stderr"
    failed = 1
}
function is_commit(value) {
    return length(value) == 40 && value ~ /^[0-9a-f]+$/
}
function split_dependencies(value, owner, target,    count, i, values) {
    if (value == "-") return
    count = split(value, values, ",")
    for (i = 1; i <= count; i++) {
        if (values[i] == "" || values[i] == owner) {
            fail(packages ": invalid package dependency for " owner ": " value)
            continue
        }
        dependency[owner SUBSEP values[i]] = target
        reaches[owner SUBSEP values[i]] = 1
        depended_on[values[i]] = 1
    }
}
function reference_package(package, target, name) {
    if (!package_seen[package])
        fail(delivery ": unknown package " package " for " name)
    else if (package_target[package] != target)
        fail(delivery ": package " package " targets " package_target[package] ", not " target)
    direct_reference[package] = 1
}
function reference_package_list(value, target, name,    count, i, values) {
    count = split(value, values, ",")
    for (i = 1; i <= count; i++) reference_package(values[i], target, name)
}

BEGIN {
    FS = "\t"
    expected["grease"] = 1
}

FILENAME == packages {
    if ($0 ~ /^[[:space:]]*($|#)/) next
    if (package_row_seen[$0]++) {
        fail(packages ":" FNR ": duplicate package row")
        next
    }
    if (NF != 18) {
        fail(packages ":" FNR ": expected 18 tab-separated fields, found " NF)
        next
    }
    id=$1; target=$2; abi=$3; mode=$4; source=$5; source_ref=$6; package_ref=$7
    url=$8; digest=$9; command=$10; entrypoint=$11; main_class=$12; jni_library=$13
    jni_property=$14; install_requires=$15; termux_packages=$16; runtime_requires=$17; package_requires=$18

    if (id !~ /^[[:alnum:]_.-]+$/) fail(packages ":" FNR ": unsafe package id: " id)
    if (target != "armeabi-v7a" && target != "arm64-v8a") fail(packages ":" FNR ": invalid target: " target)
    if (target != abi)
        fail(packages ":" FNR ": ABI does not match target: " target " / " abi)
    if (mode != "archive" && mode != "file" && mode != "dex-jni") fail(packages ":" FNR ": invalid mode: " mode)
    if (source !~ /^[[:alnum:]_.-]+\/[[:alnum:]_.-]+$/) fail(packages ":" FNR ": source must be owner/repository: " source)
    if (!is_commit(source_ref)) fail(packages ":" FNR ": source_ref must be a full commit: " source_ref)
    if (!is_commit(package_ref)) fail(packages ":" FNR ": package_ref must be a full commit: " package_ref)
    if (url !~ /^https:\/\//) fail(packages ":" FNR ": package URL must be HTTPS: " url)
    if (length(digest) != 64 || digest !~ /^[0-9a-f]+$/) fail(packages ":" FNR ": sha256 must be 64 lowercase hex characters")
    if (command !~ /^[[:alnum:]_.-]+$/) fail(packages ":" FNR ": unsafe command: " command)
    if (entrypoint == "" || entrypoint !~ /^[[:alnum:]_.+\/-]+$/ || entrypoint ~ /^\// || entrypoint ~ /(^|\/)\.\.($|\/)/)
        fail(packages ":" FNR ": unsafe entrypoint: " entrypoint)
    if (install_requires == "" || termux_packages == "" || runtime_requires == "" || package_requires == "")
        fail(packages ":" FNR ": dependency fields must be explicit; use - for none")
    if (install_requires != "-" && install_requires !~ /^[[:alnum:]_.+-]+(,[[:alnum:]_.+-]+)*$/)
        fail(packages ":" FNR ": invalid install_requires: " install_requires)
    if (termux_packages != "-" && termux_packages !~ /^[[:alnum:]_.+-]+(,[[:alnum:]_.+-]+)*$/)
        fail(packages ":" FNR ": invalid termux_packages: " termux_packages)
    if (runtime_requires != "-" && runtime_requires !~ /^(command:[[:alnum:]_.+-]+|path:\/[^,]+)(,(command:[[:alnum:]_.+-]+|path:\/[^,]+))*$/)
        fail(packages ":" FNR ": invalid runtime_requires: " runtime_requires)
    if (package_requires != "-" && package_requires !~ /^[[:alnum:]_.-]+(,[[:alnum:]_.-]+)*$/)
        fail(packages ":" FNR ": invalid package_requires: " package_requires)

    if (mode == "dex-jni") {
        if (main_class == "-" || jni_library == "-" || jni_property == "-")
            fail(packages ":" FNR ": dex-jni row must name class, JNI library, and property")
        if (main_class !~ /^[[:alnum:]_.]+$/)
            fail(packages ":" FNR ": unsafe DEX main class: " main_class)
        if (jni_library !~ /^[[:alnum:]_.+\/-]+$/ || jni_library ~ /^\// || jni_library ~ /(^|\/)\.\.($|\/)/)
            fail(packages ":" FNR ": unsafe JNI library path: " jni_library)
        if (jni_property !~ /^[[:alnum:]_.-]+$/)
            fail(packages ":" FNR ": unsafe JNI property: " jni_property)
    } else if (main_class != "-" || jni_library != "-" || jni_property != "-") {
        fail(packages ":" FNR ": non-DEX package must use - for DEX/JNI fields")
    }

    command_key=target SUBSEP command
    if (command_owner[command_key] != "" && command_owner[command_key] != id)
        fail(packages ":" FNR ": command " command " has multiple packages for " target)
    command_owner[command_key] = id

    if (package_seen[id]) {
        common = target FS abi FS mode FS source FS source_ref FS package_ref FS url FS digest FS main_class FS jni_library FS jni_property FS install_requires FS termux_packages FS runtime_requires FS package_requires
        if (package_common[id] != common) fail(packages ":" FNR ": package metadata changes across rows: " id)
    } else {
        package_seen[id] = 1
        package_target[id] = target
        package_abi[id] = abi
        package_common[id] = target FS abi FS mode FS source FS source_ref FS package_ref FS url FS digest FS main_class FS jni_library FS jni_property FS install_requires FS termux_packages FS runtime_requires FS package_requires
        split_dependencies(package_requires, id, target)
    }
    package_commands[id]++
    next
}

FILENAME == tools {
    if ($0 ~ /^[[:space:]]*($|#)/) next
    # tools.tsv is space separated by design.
    split($0, fields, /[[:space:]]+/)
    name=fields[1]
    if (name == "") next
    if (expected[name]) fail(tools ":" FNR ": duplicate inventory name: " name)
    expected[name] = 1
    next
}

FILENAME == delivery {
    if ($0 ~ /^[[:space:]]*($|#)/) next
    if (NF != 5) {
        fail(delivery ":" FNR ": expected five tab-separated fields, found " NF)
        next
    }
    name=$1; role=$2
    if (!expected[name]) fail(delivery ":" FNR ": entry is not in tools.tsv or the grease bootstrap: " name)
    if (covered[name]) fail(delivery ":" FNR ": duplicate delivery entry: " name)
    covered[name] = 1
    role_for[name] = role

    if (role != "runtime" && role != "host" && role != "reference" && role != "review")
        fail(delivery ":" FNR ": invalid role for " name ": " role)

    for (column = 3; column <= 4; column++) {
        target = (column == 3 ? "armeabi-v7a" : "arm64-v8a")
        disposition = $column
        if (role == "host" || role == "reference") {
            if (disposition != "n/a") fail(delivery ":" FNR ": " role " entry " name " must be n/a for " target)
            continue
        }
        if (disposition ~ /^gap:[[:alnum:]_.-]+$/) continue
        if (disposition ~ /^package:[[:alnum:]_.-]+$/) {
            package = disposition
            sub(/^package:/, "", package)
            reference_package(package, target, name)
            continue
        }
        if (disposition ~ /^packages:[[:alnum:]_.-]+(,[[:alnum:]_.-]+)+$/) {
            package_list = disposition
            sub(/^packages:/, "", package_list)
            reference_package_list(package_list, target, name)
            continue
        }
        fail(delivery ":" FNR ": runtime/review entry " name " needs package:<id>, packages:<id>,<id>, or gap:<reason> for " target)
    }
    next
}

END {
    for (name in expected) if (!covered[name]) fail(delivery ": missing declared inventory entry: " name)
    for (key in dependency) {
        split(key, pair, SUBSEP)
        owner=pair[1]; wanted=pair[2]
        if (!package_seen[wanted]) fail(packages ": package " owner " depends on missing package " wanted)
        else if (package_target[wanted] != dependency[key]) fail(packages ": package " owner " depends on package for a different target: " wanted)
    }
    for (id in package_seen) {
        if (!direct_reference[id] && !depended_on[id]) fail(packages ": orphan package is not reachable from delivery.tsv: " id)
        if (package_commands[id] < 1) fail(packages ": package has no command rows: " id)
    }
    # Validate the complete selected package graph.  The dependency rows have
    # already been checked for missing and cross-lane nodes; transitive closure
    # now rejects every cycle length rather than only direct self-reference.
    for (middle in package_seen)
        for (from in package_seen)
            if (reaches[from SUBSEP middle])
                for (to in package_seen)
                    if (reaches[middle SUBSEP to]) reaches[from SUBSEP to] = 1
    for (id in package_seen)
        if (reaches[id SUBSEP id]) fail(packages ": package dependency cycle reaches " id)
    exit failed
}
' "$packages" "$tools" "$delivery"

command=${1:-check}

check_receipt() {
    receipt=$1
    [ -f "$receipt" ] || {
        printf 'Cat Food Android evidence receipt is missing: %s\n' "$receipt" >&2
        exit 1
    }

    awk -v packages="$packages" -v receipt="$receipt" -v expected_target="${2:-}" -v expected_device="${3:-}" '
    function fail(message) {
        print receipt ": " message > "/dev/stderr"
        failed = 1
    }
    function remember_package() {
        id=$1
        if (!(id in package_seen)) {
            package_seen[id] = 1
            package_target[id]=$2
            package_abi[id]=$3
            package_mode[id]=$4
            package_source[id]=$5
            package_source_ref[id]=$6
            package_ref[id]=$7
            package_url[id]=$8
            package_sha256[id]=$9
            package_termux_packages[id]=$16
            package_runtime_requires[id]=$17
            package_requires[id]=$18
        }
    }
    function require_field(name) {
        required[name] = 1
        if (!(name in value)) fail("missing required field: " name)
    }
    function require_identity(name, expected) {
        require_field(name)
        if ((name in value) && value[name] != expected)
            fail(name " does not match packages.tsv: " value[name])
    }
    function check_stage(stage,    result_key, evidence_key, result, evidence) {
        result_key = stage "_result"
        evidence_key = stage "_evidence"
        require_field(result_key)
        require_field(evidence_key)
        result = value[result_key]
        evidence = value[evidence_key]
        if (result != "PASS" && result != "FAIL" && result != "SKIP" && result != "NOT_VERIFIED")
            fail("invalid " result_key ": " result)
        if (result == "NOT_VERIFIED" && evidence != "-")
            fail(evidence_key " must be - when " result_key " is NOT_VERIFIED")
        if (result != "NOT_VERIFIED" && evidence == "-")
            fail(evidence_key " must identify evidence or a reason when " result_key " is " result)
    }

    BEGIN { FS = "\t" }

    FILENAME == packages {
        if ($0 ~ /^[[:space:]]*($|#)/) next
        remember_package()
        next
    }

    FILENAME == receipt {
        if ($0 ~ /^[[:space:]]*($|#)/) next
        if (NF != 2) {
            fail("expected two tab-separated fields on line " FNR)
            next
        }
        if ($1 in value) fail("duplicate field: " $1)
        value[$1] = $2
        next
    }

    END {
        require_field("schema")
        require_field("package")
        if (value["schema"] != "catfood-android-evidence-v2" &&
            value["schema"] != "catfood-android-evidence-v3" &&
            value["schema"] != "catfood-android-evidence-v4")
            fail("unsupported schema: " value["schema"])

        package = value["package"]
        if (!(package in package_seen)) {
            fail("package is not declared in packages.tsv: " package)
        } else {
            require_identity("package_lane", package_target[package])
            require_identity("abi", package_abi[package])
            require_identity("mode", package_mode[package])
            require_identity("source", package_source[package])
            require_identity("source_ref", package_source_ref[package])
            require_identity("package_ref", package_ref[package])
            require_identity("url", package_url[package])
            require_identity("sha256", package_sha256[package])
            require_identity("termux_packages", package_termux_packages[package])
            require_identity("runtime_requires", package_runtime_requires[package])
            require_identity("package_requires", package_requires[package])
        }

        check_stage("build")
        check_stage("package")
        check_stage("publication")
        check_stage("installation")
        check_stage("launch")
        check_stage("runtime")
        check_stage("emulator")
        check_stage("physical_device")

        if (value["package_result"] == "PASS" &&
            value["package_evidence"] != "sha256:" value["sha256"])
            fail("package PASS must cite the declared SHA-256")
        if (value["publication_result"] == "PASS" &&
            value["publication_evidence"] != value["url"])
            fail("publication PASS must cite the declared URL")
        if (value["installation_result"] == "PASS" && value["package_result"] != "PASS")
            fail("installation PASS requires package PASS")
        if (value["launch_result"] == "PASS" && value["installation_result"] != "PASS")
            fail("launch PASS requires installation PASS")
        if (value["runtime_result"] == "PASS" && value["launch_result"] != "PASS")
            fail("runtime PASS requires launch PASS")
        if ((value["emulator_result"] == "PASS" || value["physical_device_result"] == "PASS") &&
            value["runtime_result"] != "PASS")
            fail("emulator/physical-device PASS requires runtime PASS")

        split("target device_target device_class device_id device_product device_model device_fingerprint", device_fields, / /)
        for (i in device_fields) require_field(device_fields[i])
        t=value["target"]
        if (t != "phone" && t != "c67" && t != "tablet") fail("invalid physical target")
        if (value["device_target"] != t) fail("target/device_target mismatch")
        if (value["device_class"] != (t == "tablet" ? "tablet" : "phone")) fail("device class mismatch")
        if (value["abi"] != (t == "phone" ? "armeabi-v7a" : "arm64-v8a")) fail("target/ABI mismatch")
        if (value["device_id"] !~ /^[[:alnum:]_.-]+$/ || value["device_id"] == "-") fail("invalid device_id")
        if (expected_target != "" && t != expected_target) fail("receipt belongs to another target")
        if (expected_device != "" && value["device_id"] != expected_device) fail("receipt belongs to another device instance")
        if (value["device_fingerprint"] == "" ||
            (value["physical_device_result"] == "PASS" && value["device_fingerprint"] == "-"))
            fail("physical acceptance requires a device fingerprint")

        if (value["schema"] == "catfood-android-evidence-v3" ||
            value["schema"] == "catfood-android-evidence-v4") {
            if (value["device_fingerprint"] == "-") fail("current installation requires a firmware fingerprint")
            split("content_sha256 launcher_sha256 dependency_sha256 profile_sha256 installation_procedure_sha256", bindings, / /)
            for (i in bindings) {
                require_field(bindings[i]); allowed[bindings[i]]=1
                if (length(value[bindings[i]]) != 64 || value[bindings[i]] ~ /[^0-9a-f]/) fail("invalid byte binding: " bindings[i])
            }
            require_field("evidence_scope"); allowed["evidence_scope"]=1
            require_field("executor_path"); allowed["executor_path"]=1
            if (value["evidence_scope"] != "synthetic" && value["evidence_scope"] != "physical-observation") fail("invalid evidence scope")
        }
        if (value["schema"] == "catfood-android-evidence-v3") {
            require_field("plan_sha256"); allowed["plan_sha256"]=1
            if (length(value["plan_sha256"]) != 64 || value["plan_sha256"] ~ /[^0-9a-f]/) fail("invalid byte binding: plan_sha256")
        }
        if (value["schema"] == "catfood-android-evidence-v4") {
            split("approved_material_sha256 package_obligation_sha256", obligation_bindings, / /)
            for (i in obligation_bindings) {
                require_field(obligation_bindings[i]); allowed[obligation_bindings[i]]=1
                if (length(value[obligation_bindings[i]]) != 64 || value[obligation_bindings[i]] ~ /[^0-9a-f]/) fail("invalid obligation binding: " obligation_bindings[i])
            }
        }

        allowed["schema"] = allowed["package"] = 1
        split("target package_lane device_target device_class device_id device_product device_model device_fingerprint abi mode source source_ref package_ref url sha256 termux_packages runtime_requires package_requires", identity, / /)
        for (i in identity) allowed[identity[i]] = 1
        split("build package publication installation launch runtime emulator physical_device", stages, / /)
        for (i in stages) {
            allowed[stages[i] "_result"] = 1
            allowed[stages[i] "_evidence"] = 1
        }
        for (name in value) if (!(name in allowed)) fail("unknown field: " name)
        exit failed
    }
    ' "$packages" "$receipt" || return $?
    receipt_product=$(awk -F '\t' '$1 == "device_product" {print $2}' "$receipt")
    receipt_model=$(awk -F '\t' '$1 == "device_model" {print $2}' "$receipt")
    receipt_abi=$(awk -F '\t' '$1 == "abi" {print $2}' "$receipt")
    receipt_target=$(awk -F '\t' '$1 == "target" {print $2}' "$receipt")
    receipt_package=$(awk -F '\t' '$1 == "package" {print $2}' "$receipt")
    catfood_android_package_allowed "$receipt_package" "$receipt_target" || {
        printf '%s\n' 'package is restricted to another device target' >&2
        return 1
    }
    receipt_observed=$(catfood_android_profile "$receipt_product" "$receipt_model" "$receipt_abi") || return $?
    [ "$receipt_observed" = "$receipt_target" ] || {
        printf '%s\n' 'receipt device identity does not match target' >&2
        return 1
    }
}

validate_evidence() {
    cf_validated_receipt=$1
    cf_validated_schema=$(cf_field "$cf_validated_receipt" schema)
    case $cf_validated_schema in
        catfood-android-evidence-v3|catfood-android-evidence-v4) ;;
        *) printf '%s\n' 'historical receipt is a declaration; acceptance NOT_VERIFIED (use schema to inspect)' >&2; return 1 ;;
    esac
    recorded_procedure=$(cf_field "$cf_validated_receipt" installation_procedure_sha256)
    previous_profile=
    if [ "$recorded_procedure" != "$(cf_procedure_hash)" ]; then
        # Only the predecessor check can inspect earlier v4 installations.
        # Compare the exact procedure/profile pair, then recheck the bytes
        # and observe the device through the current code in every case.
        case "$command:$recorded_procedure" in
            predecessor:14b893293e7340bef7c88441a7b9f28e44c9165690a21e1a3a85f40d6180cc4a)
                # c631b81d867a, before the tablet build target was added.
                previous_profile=f132b3e965b1142f7ab176e05efa8c80b6ed514064cf4354732140388aad3f0c ;;
            predecessor:8cc7e6eb1d61bba1da3d73e18edfd77fbbf3366deee131832af4ef91c99614f4)
                # 5e1b1464299d, before explicit package selection rejected ineligible targets.
                previous_profile=7fe6ac19f624f47cfc608a937e82fe0302830b40a242124d919bbb57a967afe4 ;;
            predecessor:916b152a4b39055c61ffe972addbc1d457c75741a97d4528dffd94a1cff3a8ce)
                # 7a3b022bd531
                previous_profile=7fe6ac19f624f47cfc608a937e82fe0302830b40a242124d919bbb57a967afe4 ;;
            *) printf '%s\n' 'installation procedure changed; acceptance NOT_VERIFIED' >&2; return 1 ;;
        esac
    fi
    if [ "$(cf_field "$cf_validated_receipt" build_result)" = PASS ]; then
        printf '%s\n' 'BLOCKED: build PASS requires independent authenticated producer decision' >&2; return 1
    fi
    if [ "$(cf_field "$cf_validated_receipt" installation_result)" = PASS ]; then
        cf_validate_content "$cf_validated_receipt" "$previous_profile" "$command" || return
    fi
    for cf_stage in launch runtime emulator physical_device; do
        if [ "$(cf_field "$cf_validated_receipt" "${cf_stage}_result")" = PASS ]; then
            printf '%s\n' 'unverified execution claim: independent execution witness or fresh procedure required' >&2
            return 1
        fi
    done
}

case "$command" in
    check)
        printf '%s\n' 'Cat Food Android delivery manifests are structurally valid'
        ;;
    gaps|ready)
        target=${2:-}
        case "$target" in phone|c67|tablet) ;; *) printf 'usage: %s %s phone|c67|tablet\n' "$0" "$command" >&2; exit 2 ;; esac
        if [ "$target" = phone ]; then column=3; else column=4; fi
        unresolved=$(
            awk -F '\t' -v column="$column" '
                /^[[:space:]]*($|#)/ { next }
                $2 == "review" || $column ~ /^gap:/ { print $1 "\t" $2 "\t" $column "\t" $5 }
            ' "$delivery"
            lane=$(catfood_android_delivery_target "$target")
            awk -F '\t' -v lane="$lane" '$2 == lane && !seen[$1]++ {print $1}' "$packages" |
            while IFS= read -r package; do
                if ! catfood_android_package_allowed "$package" "$target"; then
                    printf '%s\truntime\tgap:package-not-compatible-with-device\t%s\n' "$package" "$target"
                fi
            done
        )
        if [ -n "$unresolved" ]; then
            printf '%s\n' "$unresolved"
            if [ "$command" = ready ]; then
                printf 'Cat Food %s distribution is NOT READY: unresolved inventory remains\n' "$target" >&2
                exit 1
            fi
        elif [ "$command" = ready ]; then
            printf 'Cat Food %s distribution manifest is ready for package/runtime acceptance\n' "$target"
        fi
        ;;
    schema|receipt)
        [ "$#" -ge 2 ] && [ "$#" -le 4 ] || { printf 'usage: %s receipt RECEIPT [TARGET [DEVICE_ID]]\n' "$0" >&2; exit 2; }
        check_receipt "$2" "${3:-}" "${4:-}"
        if [ "$command" = receipt ]; then validate_evidence "$2"; fi
        printf 'Cat Food Android %s is valid; runtime/physical acceptance NOT_VERIFIED\n' "$command"
        ;;
    predecessor)
        [ "$#" -eq 4 ] && [ -n "$3" ] && [ -n "$4" ] || exit 2
        check_receipt "$2" "$3" "$4"
        [ "$(cf_field "$2" schema)" = catfood-android-evidence-v4 ] || exit 1
        [ "$(cf_field "$2" installation_result)" = PASS ] || exit 1
        validate_evidence "$2"
        cf_observe_receipt "$2"
        ;;
    authorize)
        [ "$#" -eq 5 ] || { printf '%s\n' 'usage: check.sh authorize RECEIPT TARGET DEVICE_ID installation' >&2; exit 2; }
        check_receipt "$2" "$3" "$4"
        validate_evidence "$2"
        [ "$5" = installation ] || { printf '%s\n' 'recorded runtime/physical PASS cannot authorize a fresh execution' >&2; exit 1; }
        [ "$(cf_field "$2" installation_result)" = PASS ] || exit 1
        cf_observe_receipt "$2"
        printf 'installation\tPASS\nscope\t%s\nruntime\tNOT_VERIFIED\nphysical_device\tNOT_VERIFIED\n' "$(cf_field "$2" evidence_scope)"
        ;;
    *)
        printf 'usage: %s [check | gaps phone|c67|tablet | ready phone|c67|tablet | schema|receipt RECEIPT [TARGET [DEVICE_ID]] | authorize RECEIPT TARGET DEVICE_ID installation]\n' "$0" >&2
        exit 2
        ;;
esac
