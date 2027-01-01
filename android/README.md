# Android delivery

Phone, C67, and tablet are runtime targets, not build hosts.

The device path is intentionally short:

1. `delivery.tsv` accounts for every row of the workbench inventory plus the separately bootstrapped Grease entry. A repository that exposes several independently packaged commands may use `packages:<id>,<id>` for a target.
2. `packages.tsv` names only artifacts that actually exist, with exact source commit, packaging commit, target ABI, URL, SHA-256, commands, and dependency declarations.
3. `check.sh` rejects inventory drift and invalid package/disposition relationships. `check.sh ready phone|c67|tablet` is the manifest-level readiness gate; `c67` evaluates the existing arm64-v8a/tablet package lane while retaining C67 device identity separately. Current gaps still make whole-distribution readiness fail.
4. `obligations.sh` makes a canonical projection of the complete package graph, runtime requirements, package restrictions, inventory dispositions, and target policy. `install.sh` requires that projection plus its exact SHA-256 from an independent approval source before any package-manager or acquisition effect.
5. `install.sh` installs explicitly declared commodity Termux dependencies, downloads and verifies published Cat Food packages, installs their runtime files, and reports unresolved inventory. It never clones sources, bootstraps a compiler/toolchain, or repairs a missing package by building locally.

The candidate repository may generate material for review with
`sh android/obligations.sh build OUTPUT`, but generation is not approval. A
caller supplies both `CATFOOD_ANDROID_APPROVED_OBLIGATIONS` and
`CATFOOD_ANDROID_APPROVED_OBLIGATIONS_SHA256`. Canonical ordering makes harmless
row order irrelevant. Deleting or changing a required runtime, package edge, or
device restriction fails comparison with the approved material. The complete
selected package graph is checked for missing and cross-lane nodes and for
self, two-node, and longer cycles before installation begins.

`runtime`, `host`, `reference`, and `review` are distinct inventory roles. `review` means the role is not settled yet; it is explicit debt and blocks readiness. Runtime entries must be `package:<id>`, `packages:<id>,<id>`, or `gap:<reason>` independently for the ARMv7 `phone` and AArch64 `tablet` package lanes. The physical `c67` target consumes the AArch64 lane without being relabeled as a tablet. Host/reference entries are `n/a`; this is classification, not evidence that an intended application was successfully delivered.

## Upgrading an installed package

For an upgrade, supply the replacement approval as usual. When the approved
package changes, also set `CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS` to the
previously approved projection and `CATFOOD_ANDROID_PREVIOUS_OBLIGATIONS_SHA256`
to its independently supplied digest. Keep these with the release. Never
derive the approved digest from the installed receipt. A fresh installation
or retry of the current version needs only its own approval.

An intervening approval can change unrelated entries. The previous package
and its dependency and device requirements must still match the receipt.

The installer checks the old archive, installed files, launchers, dependencies
and observed device against the previous approval before switching commands.
It accepts the current installer and the reviewed v4 procedures from
[November](https://github.com/isomorphisms/catfood/commit/c631b81d867a44342f8aeac5a4ac61a00c9510b6)
and [December](https://github.com/isomorphisms/catfood/commit/7a3b022bd53147fb53ccbfa17e73340dd9b2a592)
for this inspection. Only the current procedure and approval can authorize
the replacement. Keep the package name, mode, command names and launcher
order stable. The one allowed source transfer is the [recorded AZ move](../repository-aliases.tsv)
from `isomorphisms/az` to `Ashtray-Archer/az` for `az-phone` and `az-tablet`.
Renaming or retiring a command requires a separate migration.

For a targeted AZ upgrade, set `CATFOOD_ANDROID_ONLY=az-phone` on the A1 or
`CATFOOD_ANDROID_ONLY=az-tablet` on the C67 or TAB_P10. The installer
rechecks unchanged dependencies against the incoming approval. It preserves
the Grease receipt byte for byte because the old AZ installation records
its digest. If a final check fails before the new receipt is committed,
the installer restores that package’s previous launchers. Each package commits
separately. This does not recover from power loss.

The [delivery test](../tests/android-delivery.sh) runs the old command, changes
the package revision and bytes, runs the replacement and retries it. It also
checks damaged content, incorrect policy digests and a late change to the
observed device. The archive workflow repeats these tests with each pinned
earlier installer on three simulated device profiles. The [AZ regression](../tests/android-az-upgrade.sh)
uses the old and current AZ scripts and both Grease archives. It checks
the resulting commands and receipts on the host without executing ARM code.

## Termux packages

`termux_packages` is an explicit comma-separated list of commodity dependencies that Cat Food is allowed to obtain with `pkg install -y` on the Android device. `-` means none. This is intended for ordinary Termux runtime facilities such as `curl`, `libiconv`, `coreutils`, or `tar`; it is not a source-build escape hatch.

Cat Food installs those declared packages before checking `install_requires` and `runtime_requires`. Package-manager use is therefore visible in the manifest instead of being an implicit repair step. Compiler toolchains and unfinished compiler backends remain build-host concerns unless a future delivery decision explicitly changes that boundary.

The normal `./catfood` path selects the Termux jq and Miller support-package rows in [`runtime-binaries.tsv`](../runtime-binaries.tsv) before Android product delivery begins. It uses the installed Termux package database to check each executable, verifies its ABI and Bionic loader, and exercises JSON or CSV computation. For an absent support package it invokes Termux's `pkg install` unless package acquisition is disabled. The receipt records the package version and dependencies, executable SHA-256, ELF metadata and probe result. A failed probe stops the provisioner at that stage. Consumers such as `az` continue to declare `command:jq` as a runtime requirement.

## Package modes

`archive` and `file` install ordinary runtime artifacts. `file` is appropriate for an interpreted command whose exact source file is itself the runtime artifact. `dex-jni` is the direct Android path for code that runs under ART and needs native code: the archive contains the declared DEX entrypoint and JNI library plus `catfood-package.tsv`. The embedded receipt must match target, ABI, source commit, and packaging commit before installation. The stable command invokes `/system/bin/app_process` (or the test override) directly.

The `dex-jni` mode is a delivery/runtime shape, not a third build toolchain.
Build-host compile/link stages follow the shared AICI ICK-or-NDK contract. Use
qualified ICK for a stage when the exact required target/runtime surface is
proven. Use Android NDK only when that stage records the exact ICK revision and
a specific evidenced ICK capability gap. A hybrid ICK-object/NDK-link producer
records two stages rather than relabeling the whole build.

An existing reviewed DEX payload or common trampoline may remain a package
component, but this does not authorize new application-code generation through
Java, Kotlin, Gradle, d8, RefC, generated-C lowering, or another undeclared
compiler path. Experimental ICK work becomes relevant only when it supplies the
capability that a maintained producer actually needs; missing capability remains
an explicit gap rather than a device prerequisite or a silent fallback.

Cat Food may expose a control-plane helper from its own checked-out version after that helper's interpreter has been delivered. The current example is `gopeed` with aliases `gdl` and `go_down_load`, installed only after YSH is available. This does not turn the separately installed Gopeed Android app into a Cat Food package and does not satisfy the `gopeed` runtime gap in `delivery.tsv`.

## SMS reader preview

The [pinned mock reader](https://github.com/Ashtray-Archer/sms-book-reader/releases/tag/sms-preview-3ef8aa7896fec64c0e29572ae8f325219df2bb64)
uses local sample passages. It has no SMS gateway. The A1 selects
`sms-book-reader-phone`. The C67 selects the historical ARM64 package
`sms-book-reader-tablet`. The device restriction blocks that package on
TAB_P10 even though it supports the same ABI.

The preview keeps one bookmark per reader and book. For a new reader set
`SMS_READER_HOME` to `$CATFOOD_ROOT/state/sms-book-reader` with the verified
private installation root for that phone. Use the same setting on every launch.
An unset or empty variable selects `$HOME/.local/state/sms-book-reader`.
Existing installations can continue using the previous location. Check both
directories before switching. If both hold saved positions, choose the
authoritative reader records first. Cat Food does not move or overwrite them.

## Device profiles

Device profiles identify model facts; ABI lanes identify artifacts. Neither establishes a physical-instance run. `package-restrictions.tsv` retains package-specific device requirements (the Mali-G57 runner and the two SMS reader previews).

[`profiles/`](profiles/README.md) contains the source-bound machine-readable
profiles for A1, C67, and TAB_P10. `./catfood android-profile` projects only the
facts required by a named operation and fails on missing, stale, wrong-scope,
wrong-instance, or conflicting evidence before effects. The separate
`android-profile-request` adapter binds one maintained diagnostic request to
the exact profile and approved-obligation bytes before command preparation.

- [MIRO C67 physical profile](devices/miro-c67.md) — physical Android 14 /
  API 34, arm64-v8a with 32-bit compatibility, MT6765/Cortex-A53, PowerVR
  GE8320, 720x1600 at 60/90 Hz, and retained peripheral observations.

## Build an application APK

On the workbench, follow the [registered Flexible Pipes producer instructions](../docs/android-companion-builds.md#run-the-registered-apk-producer-on-a-build-host) to build the paired A1 and C67 APKs for a registered application.

## Installable APK acquisition

On a workbench, use `catfood acquire-android-apk REPOSITORY SOURCE_SHA TARGET
AICI_CHECKOUT OUTPUT_DIRECTORY` for a named-device APK handoff. `TARGET` is
`phone` or `c67`, and `SOURCE_SHA` is the exact requested source revision.
The workbench supplies Grease, a pinned ICK-built AICI signing verifier and the
Android SDK build-tools at the paths configured for AICI's delivery check.
The workbench also needs Ithon and GNU readelf to inspect release ELF sections.

`apk-delivery.tsv` records reviewed producer outputs. Add a row after verifying
the producer workflow revision and its receipt for the exact APK published as a
direct release asset. The approved row binds the source revision, package ID,
version, verifier revision, APK digest, byte count and asset URL. The table starts
empty. Each repository, source revision and target combination has at most one
row. A row from an unreviewed producer or Cat Food branch grants no authority.

The resolver reads the committed Cat Food index and target matrix. It extracts
the signing check and identities from the recorded AICI revision, downloads to
a private per-call directory, rehashes the bytes and runs the AICI release-lane
check. Before handoff, the resolver scans all ELF members of the downloaded APK
for static symbol tables and debugging sections, including ELF assets outside
the native library directory. The receipt reports the ELF member count and
total uncompressed native bytes. Pre-strip sizes must come from the producer.
Only a successful call prints `apk_path` and the bound receipt. Use those
bytes for handoff and verify the digest again at the attachment boundary.
`MISSING_DELIVERY` means the exact requested producer output is needed. The
consumer can send that status to the build coordinator. When a reviewed build is
recorded in `apk-builds.tsv`, the diagnostic includes `BUILT_BUT_UNPUBLISHED`
and its evidence path. If only other source revisions are known for that target,
it reports `STALE_SOURCE`. An indexed asset that fails retrieval reports
`PUBLISHED_BUT_UNRETRIEVABLE`. The build catalog never supplies a download
or confers producer acceptance. A file from an earlier
call has no bearing on the result of a later request.

For a human-requested beta, append the literal `experimental` to the same
command. This selects the separately reviewed `apk-experimental.tsv` catalog
and requires the stable AICI test signer. The receipt identifies the build and
publication runs, package and version, exact device ABI, signer, byte count and
APK digest. Full AICI acceptance and physical execution retain independent
status fields. For Young Tableaux RC2 use the actual build source
`d218064ed9615903c1af9e734d3a159771d93961` with `phone` or `c67`.
The publisher tagged a later merge commit. See the
[paired host verification record](qualification/young-tableaux-rc2-host-retrieval.tsv).

## Evidence boundaries

A current version 4 package receipt records device target, class, instance ID,
observed identity and firmware, ABI lane, exact package identity, the approved
material and per-package obligation binding, complete installed-tree bytes,
launchers, runtime/package dependencies, target profile, and installation
procedure. It also records one result/evidence pair for each of `build`,
`package`, `publication`, `installation`, `launch`, `runtime`, `emulator`, and
`physical_device`. Results use the shared `PASS`, `FAIL`, `SKIP`, and
`NOT_VERIFIED` vocabulary. Every stage is mandatory, `NOT_VERIFIED` carries no
invented evidence, and a later stage cannot pass merely because an earlier
stage passed. Validate current bytes and obligations with
`sh android/check.sh receipt RECEIPT`; use `schema` only to inspect historical
version 2 declarations.

The installer can prove a matching package digest and its own completed
installation. A fresh successful download also proves that exact package URL
was published at install time. It cannot prove the producer build, application
launch, runtime behavior, emulator execution, or physical-device execution, so
those remain `NOT_VERIFIED`. Fresh runtime observations are separate evidence;
they do not rewrite the immutable installation receipt. A package installed on
one Android target does not accept another physical target; in particular, C67
and tablet may share `arm64-v8a` artifacts without sharing device facts or
acceptance.

Existing package generations and prior receipts are evidence, not scratch
space. A corrupt or stale installed tree fails validation before package
effects and is left in place. Superseded receipts are copied to `receipts/history`;
a candidate rejected after device re-observation is retained under
`receipts/failed`.

Known gaps remain visible. Installing all currently published packages is not a whole-distribution readiness claim while `check.sh ready <target>` still fails.
## Reconciled generations

The current target/delivery branch carries the exact PowerVR and Reddit packages, Grease multicall commands, paired published Ish archives, device inventory commands and Shizuku export snapshots. See [the retirement record](../docs/android-generation-retirement.md) for exact prior heads, content comparisons, one successor per retired PR and outstanding acceptance. Inventory inspection/comparison never removes packages; preserving an export does not provision or start Shizuku. C67 retains its physical identity while sharing the AArch64 package lane.

Maintained applications normally produce paired A1+C67 builds using
`application-targets.tsv`, with A1 primary. `conversation-targets.tsv` retains
program-specific build details and is mechanically checked against that policy.
The build planner defaults named-device requests to `artifact_kind=device-specific`
and `packaging=split`, even if the application contract prefers a shared APK.
Each required row specifies its own ABI: A1 gets `armeabi-v7a`, C67 gets
`arm64-v8a`. A C67-only request does not create an A1 obligation. The optional
final `universal` argument to `plan-android-build` explicitly selects shared
packaging and all supported maintained application targets. It does not add
emulator architectures to the maintained target matrix.

This is a planning boundary. Finished signed APK inspection, source/signature
provenance, producer propagation, and direct delivery remain separately required
under Cat Food #146, Flexible Pipes #234, and AI-CI #304. A plan is not an APK
or an accepted delivery receipt. The independent companion verifier must replay
the explicit artifact kind before universal plans can be admitted; the previous
three-argument replay intentionally cannot accept the new universal plan.

Old v1/v2 receipts remain historical declarations; version 3 receipts preserve
the retained byte-seal schema, while new installation currentness uses version
4 approved obligations. No launch/runtime/physical result is carried forward
implicitly.

## Mathematical glyph coverage

The [Young Tableaux pixel test](../tests/android-math-glyphs/check.c) paints
`λ μ ν ℕ ² ₁ − ÷ ×` in the pinned application's native `raster_text` path. It
checks each character's shape and its position in the line, including raised
and lowered digits. A second build marks the ASCII hyphen so its use in place
of U+2212 remains detectable even though the shipped bitmaps look identical.
The [host job](../.github/workflows/android-math-glyphs.yml) runs against the
specified renderer revision. Android window presentation, device output, and
other font engines need their own evidence.

## MIRO first-run policy

`catfood quiet plan phone|c67 [safe|attention|aggressive]` prints the notification
policy and the exact package actions for the selected cleanup tier. The default
package tier is `attention`. Each tier includes the preceding one. Unlisted
packages are audit-only. The four notification settings and Do Not Disturb
apply at every tier. Both phone models currently use the same policy.

The plan reads checked-in facts only. A Kitchen or Flexible Pipes task applying
it needs the actual device and Android user, prior values for restoration and
verified Android authority. Device-local application and restoration remain
tracked in [issue 83](https://github.com/isomorphisms/catfood/issues/83).

The [runtime delivery progress record](../docs/runtime-delivery-progress.md)
retains whole-inventory discovery and the unresolved shared producer work.
After installation, `android/acceptance/ish-installed.grease` accepts exactly
`phone|c67|tablet` and an absolute, observed installed workspace. Run it with
the delivered Grease command. It executes the runtime and writes a separate
instance-bound receipt; a passing host artifact test cannot substitute for it.


`catfood inspect` records bounded, read-only hardware and storage observations
for the locally observed Android target. Mount visibility, command discovery
and package listings have separate evidence fields. A storage alias or a
visible mount alone cannot establish SD card presence. The inspection records
timestamps and firmware observations and leaves physical runtime acceptance open.
