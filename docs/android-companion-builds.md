# Android companion build plan (candidate v1)

## Maintained native applications

Flexible Pipes runs these commands on the build host for each registered package.
The application supplies its tracked contract at the requested source commit.
Crystal has four packages. Each material needs its own plan and output map.

    ./catfood plan-maintained-android CONTRACT SOURCE_SHA > android-plan.tsv

This command starts at the primary phone and requests split packaging.
Build each required row. Record the APKs in the same two-column UTF-8 map
that AICI consumes. Its header is `target` and `apk`, separated by a tab.
Each row names a target and the absolute path to its signed APK.

    ./catfood check-maintained-android CONTRACT SOURCE_SHA android-plan.tsv apk-map.tsv

The checker uses the workbench Ithon command (`ITHON` or `ithon` on PATH)
and GNU readelf. It replays the full plan, checks exact target coverage and
inspects the stripped native libraries. For two supported ABIs it requires
both a phone APK and a C67 APK. Unresolved compatibility blocks success.
An explicitly incompatible C67 stays visible in the plan and must have no APK
row. The primary phone must always be supported.

The coverage report binds the plan and APK digests. Pass those same bytes to
the independent AICI checks for source, package identity, signing and companion
acceptance. Keep publication and physical acceptance separate. Adding a label
here does not register a recipe in Flexible Pipes or publish a package.

On a Linux x86-64 build host with `ANDROID_NDK_HOME` set, run
`ithon tests/android-maintained.pi` from this repository's root to exercise
the guard with unsigned ZIP fixtures containing stripped NDK stubs.

## Explicit requests and diagnostics

Cat Food owns the target and companion policy; the application repository owns its
requirements. This operation makes an immutable, read-only plan and never builds,
packages, installs, publishes, or claims physical hardware acceptance.

On a host with a verified Cat Food checkout, run:

    ./catfood plan-android-build /path/to/app/ci/android-application.tsv phone FULL_SOURCE_SHA

The input is an eight-key, two-column UTF-8 TSV. Required keys:
schema=catfood-android-application-v1, repository=owner/name,
package_id, launcher_label, min_sdk, packaging=shared|split,
armeabi-v7a=supported|incompatible|unknown and
arm64-v8a=supported|incompatible|unknown. The equals signs here
describe values: actual file fields are separated by tabs.

A phone request emits A1 plus C67 obligations. Compatible C67 is required;
unsupported C67 remains incompatible, and unresolved C67 remains blocked.
A C67-only request does not infer a reverse A1 obligation. A `tablet` request
emits only `TAB_P10` with ABI `arm64-v8a` and a device-specific artifact.
Unknown or incompatible ARM64 support leaves this requested build blocked.
Current firmware, storage and physical operation require observations on the
tablet itself. The approved phone-pair workflow can still be explicitly
requested with the `universal` artifact kind.

The plan includes Cat Food commit, authoritative matrix hash, app requirement
hash, and exact source SHA. The resolver reads both policy files from the
recorded Cat Food commit and refuses differing working copies. It snapshots the
application contract once for both parsing and hashing. Downstream stages must hash the whole plan and
bind that digest to their own artifact and validation receipts. The plan is
not an authorized release, even if its requirements claim support.

The application owns its declarations; AICI/FP must independently check approved
Cat Food policy, required artifact-group ABI set (shared or split), finished APK
label, signing, package, update identity, source provenance and output hashes.
Physical A1, C67 and tablet evidence are independent. Existing code covers
plan creation, not finished-APK qualification or publication.

## Run the registered APK producer on a build host

Use Flexible Pipes' named `android-native-apk` pipeline for a registered
application. Cat Food supplies the target plan. The application supplies its
registered build recipe. AICI governs ICK eligibility and evidenced NDK
fallback and independently checks the finished APKs. Flexible Pipes runs the
recipe and records the result of the build and companion gate.

From the verified Flexible Pipes checkout, run:

    python3 scripts/run-pipeline-legacy.py android-native-apk --runs-root "$FP_RUNS_DIR"

Set `FP_RUNS_DIR` to the absolute directory for run receipts. Export these
producer inputs before invoking the runner:

| Inputs | Values |
| --- | --- |
| `FP_ANDROID_REPOSITORY`, `FP_ANDROID_APP_ROOT`, `FP_ANDROID_SOURCE_SHA` | Registered owner/repository, its verified checkout, and its full 40-character commit |
| `FP_CATFOOD_CHECKOUT`, `FP_AICI_CHECKOUT`, `FP_ANDROID_NDK_CHECKOUT` | Pinned policy and packager checkouts accepted on the `catfood`, `ai-ci` and `android-NDK` branches, respectively |
| `FP_ANDROID_ICK_OBJECT`, `FP_ANDROID_ICK_OBJECT_SHA256` | The source-built ICK AArch64 object and its SHA-256 |
| `FP_ANDROID_OUTPUT_DIR` | A new absolute path for the paired APKs, target map and companion receipt |
| `ANDROID_HOME`, `ANDROID_NDK_HOME` | Build-host SDK and NDK installations |

The pinned [Flexible Pipes registry](https://github.com/isomorphisms/flexible-pipes/blob/543b18ae60d7da1c4cef5538e50b1f44a6842691/registry/android-native-applications.tsv)
contains `isomorphismes/wegert` for paired A1 and C67 APKs. A producer for
Pauli needs a reviewed registration in Flexible Pipes. With otherwise valid
inputs, an unregistered application fails with `application not uniquely
registered`. Use the [Flexible Pipes producer contract](https://github.com/isomorphisms/flexible-pipes/blob/543b18ae60d7da1c4cef5538e50b1f44a6842691/docs/android-native-apk.md)
and its [runner](https://github.com/isomorphisms/flexible-pipes/blob/543b18ae60d7da1c4cef5538e50b1f44a6842691/scripts/run-pipeline-legacy.py)
on the build host. The phone or tablet consumes verified artifacts.

A [Wegert hosted run](https://github.com/isomorphismes/wegert/actions/runs/39350182597/job/118392861563)
executed the registered pipeline at Flexible Pipes revision
`e2bb726483368140c04e1dbff4031493f5aece23`. Its retained
[stage receipt](https://github.com/isomorphismes/wegert/actions/runs/39350182597/artifacts/12234636047)
records a passing companion gate for the test-signed pair. Release signing,
publication and physical execution require separate receipts.

The Pauli follow-up spans [Cat Food #123](https://github.com/isomorphisms/catfood/issues/123),
[Flexible Pipes #44](https://github.com/isomorphisms/flexible-pipes/issues/44),
and [AICI #225](https://github.com/isomorphisms/ai-ci/issues/225).
[Kitchen #37](https://github.com/isomorphisms/kitchen/issues/37) owns the
pasteable manual fallback.
