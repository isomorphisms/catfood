# Cat Food

Cat Food feeds the maintained tool inventory into development hosts and delivers verified runtime packages to the Android phone and tablet.

It is deliberately small. Cloud and container targets are workbenches: their repositories live under `/opt` or another selected root. MIRO A1, MIRO C67 and TAB_P10: they are runtime targets and do not receive the source fleet, compiler bootstraps, or a local build toolchain.

## Run Cat Food

Start with `./catfood --help` or `./catfood where` to inspect the commands and verified local checkouts. Running with no subcommand provisions the selected target:

```sh
./catfood
```

Maintained Android consumers can classify supplied identity properties with
`./catfood classify-android-target` and obtain a source-bound, operation-scoped
profile with `./catfood android-profile`. See the
[profile contract](android/profiles/README.md). Neither command probes,
provisions, or accepts a physical device.

The entrypoint selects a device profile or workbench role:

- `phone`: observed MIRO A1 phone, ARMv7 Android runtime delivery;
- `c67`: observed MIRO C67 phone, ARM64 Android runtime delivery;
- `tablet`: observed TAB_P10 tablet, ARM64 Android runtime delivery;
- `container`: disposable Debian/Ubuntu workbench, selected explicitly;
- `cloud`: persistent Debian/Ubuntu workbench, including Hetzner.
- `macos-arm64`: native Apple Silicon workbench, bounded SDK/Clang/CoreFoundation smoke (full project builds unqualified).

`termux` is generic/unknown Android identity; provisioning stops until a known profile is established. `hetzner` is an alias for `cloud`. See [TARGETS.md](TARGETS.md).

[Kitchen](https://github.com/isomorphisms/kitchen) prepares and tests commands for these targets. Cat Food owns device identity, observed storage paths, and delivery records. Kitchen uses those records when checking a command for a particular device. See [Cat Food's device and storage observations](AGENTS.md#device-identity-and-storage-paths) and [Kitchen's provenance rules](https://github.com/isomorphisms/kitchen/blob/kitchen/sources/catfood.md).

## Android delivery

A1, C67 and TAB_P10 use the same repository-side delivery architecture under [`android/`](android/README.md).

`tools.tsv` is the declared Cat Food inventory. `android/delivery.tsv` must account for every row plus the separately bootstrapped Grease entry. Each item is explicitly classified as a runtime product, host tool, reference source, or unresolved classification. Every intended Android runtime is either linked to a real package or left as an explicit gap; adding an inventory row without an Android disposition fails the structural check.

`android/packages.tsv` contains only published packages. Rows carry exact source and packaging commits, target ABI, URL, SHA-256, command entrypoints, and dependency declarations. A missing deliverable is not represented by a fake or `PENDING` package row; it remains a gap in `android/delivery.tsv`.

Release packages must contain stripped native runtime payloads. Strip releasable ELF executables and shared objects of debug and non-runtime symbol data before APK/archive assembly; keep unstripped binaries or symbol files only as separate debugging artifacts when needed. Release evidence should record the native payload size before and after stripping and the final package size so an accidentally unstripped artifact cannot silently become the shipped package.

The device path is download → verify → install. It does not clone project repositories, install a compiler toolchain, bootstrap a compiler, or fall back to a local source build when a package is absent. The tablet's additional storage does not change this boundary.

For programs delivered through ART, the generic `dex-jni` package mode installs direct DEX plus the declared JNI/NDK library and invokes `/system/bin/app_process`. The immutable embedded receipt must match its historical wire lane, ABI, source commit, and packaging commit; it does not identify the consuming device. That mode describes packaging and runtime representation, not a separate build-toolchain exemption.

Producer compile/link stages follow AICI's ICK-or-NDK contract. Use ICK when the exact target and required surface are qualified. Use Android NDK only for a stage whose exact ICK revision has a recorded capability gap and evidence. If ICK compiles an object and NDK performs the final Android platform link, record those as separate build stages. Existing reviewed DEX payloads or a common trampoline may still be delivered, but new application code must not be generated through Java, Kotlin, Gradle, d8, RefC, generated-C lowering, or another undeclared compiler path. An unfinished ICK capability becomes an explicit gap, not a reason to pretend a different build path is ICK.

Current gaps are inspectable without pretending the distribution is complete:

```sh
sh android/check.sh check
sh android/check.sh gaps phone
sh android/check.sh gaps tablet
sh android/check.sh ready phone   # fails while intended phone runtime gaps remain
sh android/check.sh ready tablet  # likewise for tablet
```

Build, package, publication, installation, launch, runtime behavior, emulator execution, and physical-device execution remain separate. The version 2 receipt binds the device profile and instance separately from the ABI/package lane and names every stage explicitly; the installer records only the package, publication, and installation results it actually observed and leaves the others `NOT_VERIFIED`.

### Android bootstrap

The Cat Food checkout itself is the small control plane. On Termux, install only what is needed to fetch that checkout, then let Android delivery install a declared runtime dependency only when its command is actually missing:

```sh
pkg install -y git ca-certificates
mkdir -p "$HOME/.cache"
git clone --depth 1 https://github.com/isomorphisms/catfood.git "$HOME/.cache/catfood"
cd "$HOME/.cache/catfood"
./catfood
```

Package verification uses an existing `sha256sum` when present and otherwise Android's `/system/bin/toybox sha256sum`; GNU coreutils is not a bootstrap requirement. Likewise, an existing Android/Termux `tar`, `grep`, `sed`, `awk`, `iconv`, or other declared command is reused instead of installing a duplicate Termux package.

Runtime state stays directly under `~/opt` by default: stable commands in `~/opt/bin`, installed packages in `~/opt/packages`, receipts in `~/opt/receipts`, and downloads in `~/opt/downloads`.

Crawl Space is delivered as a pinned Android runtime. The current package is exact source/build `94f475dcad4f1661c5a638e9d24fe8fb22b3a279`; the phone bootstrap accepts a live daemon only when `crawlspace identify` reports shell authority, the native-command-bridge role, and that exact build ID. A correct live daemon needs no ADB call. After reboot or when a stale build is detected, the phone may use an already-connected Wireless debugging session once to replace/start the daemon. The device never compiles Crawl Space.

Cat Food declares support commands in [`runtime-binaries.tsv`](runtime-binaries.tsv). Linux uses SHA-256-pinned jq 1.8.2 and Miller 6.21.0 (`mlr`) release assets. Each asset must pass its version probe. The RISC-V row records binary availability. On the identified Android devices, Cat Food selects the declared Termux packages before acquisition, checks package ownership and the installed ELF, and runs a semantic probe before exposing the commands.

Lua is a Cat Food support runtime rather than an Android product row. Known Android runtime targets acquire the packaged `lua55` runtime and expose stable `lua` and `luac` commands under the Cat Food bin directory; they do not compile Lua on the device. Debian/Ubuntu workbenches acquire `lua5.4` plus `liblua5.4-dev` from the host package manager, then expose the same stable command names. `install-lua.sh` runs an interpreter smoke, a `luac` parse smoke, and writes `receipts/lua.tsv`.

## Native Apple Silicon host lane (initial stage)

The [M4 Pro MacBook Pro profile](hosts/macbook-pro-mac16-8.md) and its
[dated observation ledger](docs/observations/macbook-pro-mac16-8-2026-10-19.tsv)
are retained alongside a bounded `macos-arm64` workbench path.

On native Darwin/ARM64, `./catfood --target` reports `macos-arm64`.
Running `./catfood` verifies the selected macOS SDK and builds/executes
a source-pinned ARM64 Mach-O program linked to CoreFoundation. See
[macOS details](macos/README.md). This is a native compiler/runtime smoke,
not acceptance of the whole Cat Food toolchain. The optional
`CATFOOD_MACOS_FEED=1 ./catfood` feeds sources, without core builds,
Linux runtime packages or Homebrew installation. Linux `cloud` and
`container` selectors remain invalid on Darwin.

## Fresh Hetzner / Ubuntu workbench

```sh
apt-get update
apt-get install -y git ca-certificates
mkdir -p /opt
git clone https://github.com/isomorphisms/catfood.git /opt/catfood
cd /opt/catfood
./catfood
```

The cloud path installs its declared console/build dependencies, installs released YSH when needed, feeds the repository inventory, builds the current core toolchain, exposes stable commands, and runs `catfood-doctor` before returning success.

Packaged support runtimes are established before the core source builds. Lua is deliberately acquired from the target package manager rather than becoming another Cat Food-maintained compiler stage.

The core host build currently exercises the repositories that need a real build before they are useful:

- Grease builds its vendored Python 2 bootstrap outside the checkout and exposes the generated interpreter; released native YSH is the stage-one shell.
- Idriç runs its checked-in `./edric all` bootstrap and focused handoff tests.
- Idric-Net builds and installs its `idric_net` package into the current Idriç prefix before dependent host clients such as ICU are built.
- Fieldmouse builds with Idriç, runs an interpreter smoke test, and rebuilds when Fieldmouse or Idriç changes.
- ICU builds with Idriç and OpenSSL into its checked-in command path.
- IB initializes its PDF-harvester submodule and compiles its deterministic smoke program.
- Ithon builds out of tree and runs its syntax test.
- IR builds out of tree, installs under the workbench root, and smoke-tests its language syntax.

Those host builds are not prerequisites for unrelated Android packages. Android package production names only the host tools it actually needs.

Build stamps are keyed to repository commits. `catfood-update` fetches repositories, rebuilds only core host tools whose source changed or output is missing, refreshes aliases, and reruns the doctor.

## Repository inventory

`tools.tsv` is both the authoritative current-workbench feed and the inventory from which Android coverage is checked. It contains the language/toolchain line, browser/publication tools, applications, and mathematical experiments. Grease is fed separately by `bootstrap.sh` because it supplies stage one, but it is still explicitly represented in Android delivery coverage.

The submodule policy has three states. Use `none` for a repository without submodules, `recursive` to initialize them at their recorded commits, and `skip` to leave declared references unpopulated. The workbench uses `skip` for ICK’s GCC sources and ai-ci’s model implementation sources. New clones use 12 commits of history by default. Set `CATFOOD_DEPTH` to change that. Existing checkouts are fetched without rewriting their history.

For operation-bound acquisition, `catfood acquire TOOL COMMIT ABSOLUTE_DESTINATION workbench|producer` requires an explicit host workbench target and a full immutable commit. `workbench` consumes the inventory policy; `producer` turns a declared `skip` into exact recursive acquisition. It emits a canonical TSV material record and SHA-256, with no destination, timestamp or attempt fields. It never runs a compiler or producer. See [source acquisition](docs/source-closure.md) for the contract and evidence boundaries.

`./check-manifest.sh --remote` validates the workbench manifest and checks each named remote branch. For AZ it also compares the live production head with `ci/az-consumers.tsv`. The [AZ checks](tests/az-dependency-contract.sh) run the pinned command from both Android package paths on a Linux host. They check search results, empty pages, challenges and transport errors. The workbench also exercises the installed launcher and a simulated price lookup. A changed head fails the check and identifies the launchers, fixtures and downstream package pins to review. `sh android/check.sh check` independently validates Android inventory coverage and package metadata.

Local checkout presence is a separate fact from inventory membership. `./catfood where [TOOL]` emits verified tab-separated `TOOL<TAB>ROLE<TAB>PATH` rows. It considers the running Cat Food control checkout, verified checkouts under the selected Cat Food workbench root, and additional machine-local paths explicitly recorded with `./catfood register TOOL ROLE PATH`. Registration and lookup both verify Git `origin` against Cat Food's repository inventory; stale paths or paths whose origin changes are not reported. Multiple locations for one repository are valid, with roles `workbench`, `acceptance`, `test`, `cache`, `control`, or `other`. The machine-local registry defaults to `${XDG_STATE_HOME:-$HOME/.local/state}/catfood/checkouts.tsv` and may be overridden with `CATFOOD_CHECKOUTS`. Cat Food does not scan arbitrary storage or infer repositories from directory names. On phone and tablet, source repositories are normally absent by design; registration and lookup never clone them or change the runtime-consumer boundary.

### Repository transfers

For GitHub maintenance on a named Termux device, `./catfood github-maintenance install` acquires the declared support packages (including `gh`) and three checksum-pinned Kitchen files in `$CATFOOD_ROOT/packages/kitchen-github-transfer` (the default root is `~/opt`). It uses the existing Grease runtime to render and parse both supported transfer forms without executing either program. With `./catfood github-maintenance install /absolute/kitchen-checkout`, it reads the same reviewed bytes from that revision offline. An intact install can be reused offline.

Run `./catfood doctor github` to check CLI availability, authentication and the installed recipe. It suppresses account output and prints the verified generator path. To print the direct command for a human, use `./catfood github-maintenance command SOURCE_OWNER REPOSITORY DESTINATION_OWNER`. Kitchen owns the [transfer procedure](https://github.com/isomorphisms/kitchen/blob/kitchen/tasks/github-repository-transfer/HOW-TO-MOVE-A-GITHUB-REPOSITORY-TO-ANOTHER-ORGANIZATION.md). AICI tracks the [direct-command regression](https://github.com/isomorphisms/ai-ci/issues/191).

New clones use the current repository addresses in `tools.tsv`. The finite,
reviewed [repository alias list](repository-aliases.tsv) records former addresses,
current addresses, and GitHub repository IDs observed during the transfer check.
Lookup, registration, bootstrap, and updates share this identity check. Existing
origins and local history are preserved; an unrelated owner with the same
repository name is refused. This is a checked-in transfer record, not a live
GitHub ownership lookup. The offline [regression test](tests/repository-identities.sh)
exercises real Git fetches through both old and current addresses.

## Private provider config

Amazon and AbeBooks credentials stay outside Git. A private config directory can be handed to the provisioner with `CATFOOD_CONFIG_DIR=/private/catfood-config ./provision.sh`; the importer copies only the recognized files to the user configuration directory with restrictive permissions.

## Stable commands

### Grease on Linux workbenches

The host reference build uses Grease's vendored Python 2 by default. On a
glibc Linux x86-64 workbench, `CATFOOD_GREASE_ENGINE=d ./catfood` builds
the D implementation from the Grease checkout's exact Oils gitlink and
compiler pins. This requires a Grease revision providing `host/linux-d.mk`.
APT provisioning adds `ldc` for the Icky DMD bootstrap and `gawk`. A missing
tool, mismatched pin, package verification error or failed smoke stops the
build. Pass the same environment setting on subsequent `catfood-update`
runs. Select `CATFOOD_GREASE_ENGINE=python2` to switch back.

Both engines expose `$CATFOOD_ROOT/bin/grease`. Under the default
`$CATFOOD_ROOT/.build`, `grease-d/<Grease commit>/receipts/build.tsv`
identifies the native build. The separate `stamps/grease-d-<Grease commit>`
records the two source revisions and executable SHA-256. A cache hit checks
the package, that stamp and the runtime before selecting the executable.
This selects the workbench Grease command only. The independent Oils
`osh` and `ysh` installation is controlled by `CATFOOD_INSTALL_YSH`.
Older D packages remain available by revision. A damaged cache is left in
place for inspection. Move both its package directory and its matching stamp
aside before rebuilding.

To exercise selection, switchback and cache corruption controls, run
`"$CATFOOD_ROOT/bin/grease" tests/grease-linux-d.grease` from this checkout
after a reference build with `CATFOOD_ROOT` exported. The test builds D in
a temporary workspace. These checks cover the Linux source build. Managed
runtime approval, follower results and device qualification remain separate.

### Workbench tools

The `idric-cli` checkout also supplies `amazon-jobs` when its Idriç host executable has been compiled and passed `--self-test`. Cat Food links that executable to `$CATFOOD_ROOT/bin/amazon-jobs` without installing Python or inventing an Android package. `catfood-doctor` reports `NOT_BUILT` rather than pretending the command exists. Set `CATFOOD_BUILD_AMAZON_JOBS=1` to opt in to compilation against the checked-out Idriç/contrib toolchain; compilation or its self-test then fails closed. Set `CATFOOD_REQUIRE_AMAZON_JOBS=1` to make a missing host command a hard doctor failure. Live Amazon.jobs access and exact-head Flexible Pipes/ai-ci acceptance remain separate from registration.


Workbenches keep stable command names under `$CATFOOD_ROOT/bin`. Current host names include `lua`, `luac`, `R`, `Rscript`, `grease`, `edric`, `idris2`, `fieldmouse`, `icu`, `ib-smoke`, `ithon`, `osh`, `ysh`, `az`, `abe`, `gopeed`, `gdl`, `go_down_load`, `fdroid-deploy`, `fdroid-check-deployed`, `jq`, and `mlr` when their targets are present. `aa` is installed when the fed `az` checkout contains `bin/aa`. Management commands are `catfood-update`, `catfood-doctor`, and `catfood-import-config`.

`gdl` and `go_down_load` are aliases of the `gopeed` REST client. It accepts a direct URL or one URL on standard input, so `aa resolve MD5 | gdl` hands a resolved Anna's Archive member URL to Gopeed without making Gopeed part of AA's HTTP transport.

The `nhtsa-vin` command is registered from the existing `idric-cli`
repository and linked to `$CATFOOD_ROOT/bin/nhtsa-vin` **only when the Idriç
executable has actually been built**. It decodes NHTSA vPIC responses through
ICU's typed response API. The command's build and fixtures live in
[`idric-cli/checkpoints/nhtsa`](https://github.com/dilapidated-shed/idric-cli/tree/cli/checkpoints/nhtsa).
Cat Food doctor reports `NOT_BUILT` when no host executable exists; this
status does not mean a successful install or live provider check. The existing
`idric-cli` Android delivery row remains `gap:android-package-missing`
for both A1 ARM32 and C67 ARM64.

Android product commands come only from successfully installed runtime packages. After the delivered Grease package makes YSH available, the Cat Food control plane itself also installs its small `gopeed` REST client and the `gdl` / `go_down_load` aliases from the checked-out Cat Food version. For the optional Python 3 CSV commands, use `CATFOOD_INSTALL_CSVKIT=1 ./catfood` during full device provisioning. This installs csvkit 2.2.0 from binary wheels and exposes its commands under the selected installation root’s `bin` directory. See [csvkit](docs/help/csvkit.md). These helpers are convenience software, not Android product-delivery evidence. `android/delivery.tsv` therefore continues to describe only the maintained product inventory and its explicit gaps.

### F-Droid submission

`fdroid-deploy METADATA.yml --preview` prints the exact paths, proposed tree and upstream commit. Preview makes anonymous GitLab API requests and fills the local Git cache without pushing or opening a merge request. Deployment requires Git, jq, curl and Ithon with PyYAML. The Debian and Ubuntu workbench provisioner includes `python3-yaml`. Only submission requires a GitLab token, read from `GITLAB_TOKEN` or the configured token file. A private or unrelated fork stops the command. It never changes visibility.

Pass a reviewed app recipe with its source-library definitions in a sibling `srclibs/` directory. In the fdroiddata layout, `metadata/` and `srclibs/` share a parent. Use `--srclibs DIR` for another layout. The [reader](fdroid-source-libraries.pi) accepts lists of `NAME@revision` or `number:NAME@revision` entries under each build, including inline lists. Only referenced definitions missing upstream are added. A local copy that disagrees with upstream stops submission. For Wegert, expect the app metadata, `srclibs/ICK.yml` and `srclibs/AICI.yml` when all three are absent upstream.

The command without `--preview` can push and open an upstream merge request. Use `--branch NAME` to select a specific submission branch. Existing branches are reused only for an identical Git change, with no rewrite. A changed submission needs a fresh branch or separate reconciliation. Submission confers no release or publication approval. Track the resulting upstream number with `fdroid-check-deployed APP_ID --mr IID --version VERSION`. Without an IID the lookup searches pages for the newest matching request.

## Non-root Idriç workspace

On a Linux x86-64 build host, `./catfood workspace-idric doctor ABSOLUTE_WORKSPACE`
checks the pinned Idriç compiler and bundled Chez. Replace `doctor` with
`install` to acquire the exact [compiler bundle](https://github.com/isomorphisms/catfood/actions/runs/43745214326/artifacts/14173913711)
using authenticated `gh`. An optional `.tar.gz` path uses already-downloaded
bytes. Select an existing writable directory owned by the workspace user.

Success prints the absolute compiler path and artifact identity. `bin/idric-env`
beside the compiler supplies its matching Chez environment. Each install and
reuse checks the [pinned material](workspace/idric-linux-x86_64.tsv), including
entry types, file modes, symlinks, payload hashes, Chez arithmetic and compiler
identity. An unavailable candidate or altered installation stops acquisition.

Build your program with the compiler path in the receipt. To run its default
Chez executable, use `./catfood workspace-idric run ABSOLUTE_WORKSPACE
build/exec/PROGRAM [ARG ...]`. This invokes the bundled Chez directly, including
when the workspace path contains spaces or you move the workspace and build
directory after compiling. The generated launcher's shebang contains the
original absolute interpreter path.

GitHub retains this candidate until **2027-02-13 18:10 UTC**. A verified local
archive continues to work after that date. Ordinary pull requests run the
offline workspace regression tests. The manually dispatched **Workspace Idriç
acquisition** workflow additionally exercises the live retained artifact.

To renew the material, rebuild the same Idriç source with the
[pinned bundle producer](https://github.com/isomorphisms/catfood/blob/0c48193d6293a254c65fba163ec271e898521c18/.github/workflows/idric-linux-x86_64-bundle.yml)
and require its separate fresh-host Intervals job to pass. Verify the new ZIP
against the artifact record and the archive against that job's independent
receipt. Recompute the payload manifest and installed layout digests on the
fresh extraction using the same checks as `workspace/idric.sh`. Update the
material row and retention date together, then run `tests/workspace-idric.sh`
with the new archive before adopting the renewal.

## Stage zero

For a Linux workspace task that needs only a JSON processor, use
`./catfood workspace-jq install ABSOLUTE_WORKSPACE`. This selects one jq row
from [the runtime inventory](runtime-binaries.tsv) and prints the absolute
executable path. Supply the pinned release executable as a final argument
for offline acquisition. `workspace-jq doctor ABSOLUTE_WORKSPACE` checks
the receipt and file digest and runs a query that selects active artifact IDs.
Both commands work without an existing jq, Miller, Chez, or GitHub login.

For a repository-fed workbench that only needs source acquisition without the core builds:

```sh
./bootstrap.sh
```

The phone and tablet do not use `bootstrap.sh` during normal delivery.

`catfood`, `provision.sh`, `bootstrap.sh`, `android/check.sh`, and `android/install.sh` stay POSIX `sh` because they run before Grease can be assumed. The machine-readable shell boundary remains in `ci/shell-boundary.tsv`; ai-ci checks `.ysh` entrypoints and their interpreter boundary separately.
