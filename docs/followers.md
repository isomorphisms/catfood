# Cat Food follower architecture

Cat Food lets phone, C67, or tablet work lead, but every affected maintained target must either produce independent acceptance evidence or remain durable unfinished work.

The target meanings remain defined in [`TARGETS.md`](../TARGETS.md). Physical phone, physical tablet, disposable/container Linux, GitHub-hosted Linux, and persistent Hetzner/cloud acceptance are not interchangeable.

## Source state and bookkeeping

Follower jobs bind to an exact source commit. Later commits that add jobs, receipts, or policy do not change the source state being followed. Version 1 therefore uses `follow_policy=exact`: moving a follower to a descendant requires an explicit new job or recorded supersession.

Git integration can create a different commit identity for source state that already has exact follower jobs. An ordinary merge has a new parent structure; a squash merge has a new commit entirely. `followers/manage.sh resolve <commit>` handles that integration boundary without weakening the evidence rule. If the requested commit already has jobs, it remains the trigger. Otherwise Cat Food may resolve it to one existing exact job trigger only when the two commits have identical non-control source state. `followers/`, this document, `AGENTS.md`, `tests/followers.sh`, and the follower workflow are excluded from that source-state comparison because they are follower control state.

Resolution is deliberately fail-closed. No matching exact trigger stays red. More than one matching trigger stays red. A merge or later commit that changes any non-control source file stays red. The resolver therefore does not manufacture a receipt or claim that the integration commit itself ran on a follower; it identifies the exact source commit whose already-declared follower work describes the same product state.

Android's README, device notes, `android/device-instance-and-artifact-location.md`
and `docs/observations/` record documentation or device observations rather than
delivered source. Both source-state comparison and target-impact classification
exclude those exact observation surfaces. Android install code, package metadata
and payloads still create the artifact/device obligations declared below.

`followers/targets.tsv` is the concrete maintained target registry. Its first
seven columns preserve the original target contract. The host-scope columns add
the exact OS, release, ABI, libc, runtime, CPU, maintenance status, and required
host-cell identifiers. `observed-at-run` means that a live receipt must supply a
nonempty value; `unknown-current` stays unresolved and can never support an
accepted cell. `termux-generic` remains a compatibility selector rather than a
concrete independently accepted machine. If it becomes a maintained concrete
environment, give it a real acceptance action and promote it in the registry
rather than treating generic Termux selection as proof.

`followers/impact-rules.tsv` maps changed paths to affected targets. Rules are first-match and conservative:

- follower-control and policy files do not create product follower debt;
- `android/` changes affect the physical phone, physical C67, physical tablet, and GitHub artifact-contract follower;
- Android contract tests affect the GitHub artifact-contract follower;
- ordinary GitHub workflow changes affect GitHub-hosted x86-64;
- everything else defaults to the concrete phone, tablet, GitHub x86-64, independent container/local x86-64, and Hetzner x86-64 targets.

That default is intentional for shared source, command-line tools, parsers, host build/install code, native boundaries, packaging, tests, and other portable mechanics. Add a narrower rule only when the design really is platform-specific.

## Jobs and receipts

Jobs live under `followers/jobs/`; receipts live under `followers/receipts/`. Their schemas and exact acceptance invariants are owned by AICI's `aici-followers` verifier rather than duplicated here.

A job carries the exact trigger commit, leader, follower, architecture, required action, acceptance kind, artifact identity/hash where applicable, state, blocker, evidence, dependencies, and supersession. A passing receipt must match the exact source/follower/acceptance/artifact identity before a job can become `accepted`.

For non-Android targets, `record` and `reconcile` also invoke the host-cell
reader. A canonical AICI v1 receipt remains unchanged; a separate
`catfood-host-receipt-v1` sidecar under `followers/host-receipts/` carries the
additional scope. The sidecar must name its target; observed OS, release, architecture,
ABI, libc, runtime, and CPU; account, hostname, and storage identity; exact
source revision; evidence and observation kinds; qualification state; artifact
identity and digest; and artifact availability. A GitHub runner receipt therefore
cannot satisfy Hetzner, a NetBSD 11 run cannot satisfy the SDF NetBSD 9.3 cell,
and a different runtime or CPU identity cannot be silently reused. Evidence for
an artifact-free job records `not-applicable`; artifact evidence records either
`permanent` or a normalized future UTC expiry. Expiry is an acquisition
prerequisite at reconciliation time, not a permanent publication claim.
Normalized availability timestamps use four-digit Gregorian years, real
calendar dates, UTC Z, and seconds 00 through 59. The metadata reader validates
the calendar and the comparison clock before ordering timestamps; a future-
looking malformed string cannot establish acquisition availability.

`followers/host-cells.tsv` is the durable cross-project denominator. Its columns
are `cell_id`, `target`, `required`, `component`, `implementation`, `host_os`,
`host_release`, `architecture`, `abi`, `libc`, `runtime`, `cpu`,
`source_repository`, `source_revision`, `artifact`, `artifact_sha256`,
`availability`, `evidence_kind`, `eligibility`, `disposition`, and
`evidence_ref`. Required cell IDs are also named by the target registry, so
deleting a maintained cell fails reconciliation rather than shrinking the
matrix. `host-matrix [TRIGGER]` renders these retained records plus exact
follower jobs for the trigger in this same stable 21-column form.

The `github-netbsd-dmd-objects` row records a GitHub Ubuntu build targeting
NetBSD amd64. The digest belongs to the downloadable qualification evidence
ZIP. Its `results.tsv` records passing BetterC and normal-D objects, the patched
druntime body and ELF64 x86-64 inspection of every archive member. The
outer-archive `readelf` probe failed. The retained per-member format listing
provides the object evidence. The producer records
complete druntime, Phobos linkage, native ABI and native execution as
`NOT_RUN`. The SDF GDC compiler and complete Grease rows have separate
prerequisites. [Producer qualification](https://github.com/isomorphisms/ick/actions/runs/37214402944)

The retained cell records describe source and evidence obligations; their
implementation names, source pins, archive hashes and availability fields do
not independently approve a managed runtime. No applicable independently
qualified host-runtime object is currently released. The reader therefore
refuses static `eligible`, `accepted` or `permanent` material claims, including
each claim on its own and after an implementation, source or artifact is
renamed. Valid calendar and target
metadata cannot supply the missing approval. Existing pending, partial,
ineligible, historical and conditional cells retain their recorded scope.

A dynamically rendered follower row keeps its canonical follower disposition,
including `accepted` when that exact role has matching evidence. Its material
eligibility remains `unknown`: a follower result is not independent approval
of a complete Grease implementation or permission to install its runtime.
The Android producer release interface does not supply a host-runtime role;
it cannot authorize a NetBSD/SDF archive by relabeling it.

Reopening these promotions requires an independently issued owner qualification
binding the exact source and artifact to its build tools, static, dynamic and
transitive runtime closure, behavioral controls and applicable host scope. The
existing [Android stage-role interface at `33e8f4ac`](https://github.com/isomorphisms/ai-ci/blob/33e8f4ac6cc0bab79ad13455e7ce419aef675218/android-producer/stage-role-v1.md)
consumes a qualified runtime disposition for Android APK roles; it does not
derive a no-C++ qualification or define a qualified Linux/SDF host-runtime
object. Source-only D receipts and a candidate-selected verifier cannot fill
that missing owner interface. The reader retains the unresolved obligation
until such an applicable interface and genuine qualification exist.

Each requested host-sidecar key must occur once, with exactly two tab-separated
columns. A duplicate, malformed or failed record read
emits no usable value, so an equality comparison cannot admit the first value
after the reader has already failed. Receipt admission and reconciliation use
the real current UTC clock for acquisition deadlines. Caller-supplied
`CATFOOD_HOST_CELL_NOW` is ignored; it cannot revive an expired artifact or turn
a historical replay into current acceptance. These checks still establish only
the canonical follower's own evidence role, not managed-runtime eligibility.

The retained SDF records deliberately separate four claims:

- ICKY/GDC compiler-runtime qualification is blocked at exact source
  `22b41425cb478754346637db87ebd42e43b42863`;
- the YSH D work at `c5c71c4c8f89e37b22b1d4b19271e75eb913a129`
  is only a partial translation;
- usable complete Grease remains missing at
  `a4afd4eb2bd5f872ca050d62d433d1056e73946e`;
- the preserved `greasecpp` NetBSD artifact is historical and ineligible under
  the current no-C++ correction, even though its archive and SHA-256 remain
  inspectable.

The Void cell is conditional and unresolved. Its retired branch record points
to the successor issue but does not invent current OS, ABI, libc, runtime, CPU,
or artifact requirements. Neither historical SDF observations nor incomplete
hosted probes authorize install, activation, Android acceptance, or a current
usable Grease claim.

Build, runtime, artifact, physical-device, and publication acceptance are separate evidence kinds. `unsupported`, `blocked`, and `not run` are not green. Conditional `n/a` requires an explicit reason.

For architecture-specific Cat Food artifacts, record the artifact name and SHA-256 in the follower job. A receipt for a different artifact cannot satisfy it. All physical Android targets are runtime-only consumers in the normal Cat Food path: missing ARMv7 or AArch64 output stays explicit rather than turning either device into a source build farm. Android delivery gaps do not authorize unrelated experimental compiler/backend gates, and Android capacity does not substitute for x86, Hetzner, or GitHub acceptance.

## Operations

With `AICI_FOLLOWERS` pointing to the compiled AICI verifier:

```sh
sh followers/manage.sh affected <source-commit>
sh followers/manage.sh resolve <integrated-or-exact-source-commit>
AICI_FOLLOWERS=/path/to/aici-followers sh followers/manage.sh \
  prepare <source-commit> phone armv7 <leader-receipt-or-> <branch> <pr>
AICI_FOLLOWERS=/path/to/aici-followers sh followers/manage.sh reconcile <source-commit>
AICI_FOLLOWERS=/path/to/aici-followers sh followers/manage.sh pending <source-commit>
AICI_FOLLOWERS=/path/to/aici-followers sh followers/manage.sh matrix <source-commit>
sh followers/manage.sh host-matrix [source-commit]
AICI_FOLLOWERS=/path/to/aici-followers sh followers/manage.sh host-reconcile <source-commit>
AICI_FOLLOWERS=/path/to/aici-followers sh followers/manage.sh \
  record <job-id> <receipt-file> [host-receipt-file]
sh followers/manage.sh block <job-id> '<reason>' [last-attempt-commit]
sh followers/stale.sh
```

`pending` is the direct answer to “what is still behind this phone/tablet work?” It is also available without the verifier as a read-only fallback; mutation and reconciliation require the verifier.

`blockers` renders the follower portion of ai-ci's merge-state observation. Cat
Food's current exact follower jobs are durable post-merge debt and therefore
carry `blocking=no`; they do not prove acceptance, but they also do not force a
source PR to wait unless that PR declares the same evidence as an explicit
promotion condition. An unresolved ancestor obligation is stale only when its
target is affected by later work; that produces `FOLLOWER_STALE` until reconciled.

`supersede-ancestors CURRENT_TRIGGER` handles the common one-for-one case
mechanically. It preflights every affected unresolved ancestor job, requires a current
job for the same concrete target and the same acceptance kind, and then records
the exact successor. It refuses changed acceptance kinds or missing successors
instead of guessing. This retires obsolete bookkeeping without inventing a
receipt or changing the current job's pending/blocked/accepted state.

An ancestor job stays at its original exact trigger when the intervening source
diff does not affect its target under the unchanged impact and target policy.
For example, repairing a GitHub-only workflow does not renew phone, tablet or
Hetzner jobs. Missing history or unmatched paths fail closed; changed policy
requires renewed obligations. No old receipt becomes acceptance of a newer head.
Use `pending` without a trigger to see all retained debt. In `blockers`,
`current_trigger` is the exact obligation still current for that row's target;
it can remain older than the latest repository source commit.

`reconcile` resolves integration commits and checks inferred jobs, targets, the
static host denominator, and accepted host receipts through the same real
consumer path. `host-reconcile` exposes that host-specific check directly.
`stale.sh` fails when affected ancestor work lacks explicit supersession.
Unchanged-target debt remains pending; neither a branch move nor a CI pass
erases it.

## GitHub x86-64

The follower workflow resolves the current integrated source state to the exact follower trigger, checks out that trigger into a detached worktree, provisions its complete workbench, and runs `followers/accept-x86.sh` against that tree. The acceptance command requires explicit `CATFOOD_ROOT` and `CATFOOD_PREFIX` paths and executes the installed doctor, including its delivered-program smoke checks. Contract fixtures or target detection alone cannot produce a runtime receipt. Its receipt is published as a workflow artifact and records the exact trigger, runner runtime, command, and evidence URL.

One provisioned workbench also runs the current PR head's host assertions. Before
reuse, the workflow requires that head to resolve to the identical non-control
source state. Validation workflows can reuse a successful job from the same branch after a ledger update.
The SDF host matrix requires a successful result for each cell. Bundle checks
also require the original build's unexpired artifact. Manual dispatch and the
bundle release branch still execute the work requested for their exact head. The workflow checks the
validation source, which includes workflows, test code, and follower policy.
Only the jobs, receipts, host receipts, evidence and reconciliation records
under `followers/` are excluded. Each run's summary links the original job's
run. Missing evidence or a missing artifact for a pending GitHub runtime job
schedules fresh validation. The current ledger verifier runs on every update.
Receipt creation remains conditional. The installed Grease probe and its build
stamp must match the resolved source. Existing build stamps and resolved checkout
and submodule revisions are uploaded as `workbench-provenance`, together with
the separate source trigger and test head. Dependency revisions are observed at
provisioning time, so a Cat Food source hash alone does not pin the whole fleet.

A workflow artifact is evidence available for recording; it does not mutate the repository ledger by itself. The checked-in job becomes accepted only after a matching receipt is recorded. Thus GitHub cannot silently promote itself merely because some unrelated check is green.

The x86 path is also an independent portability check. Shared code should expose accidental ARM width/alignment assumptions, Android/Bionic-only filesystem or libc assumptions, shell/tool assumptions, JNI/DEX leakage into portable layers, backend coupling, and unsupported assembly rather than concealing them. Platform-specific implementation remains platform-specific when the rules say so.

## Hetzner

Hetzner is the persistent `cloud` acceptance environment, not an alias for a GitHub runner or disposable container receipt. A Hetzner job contains enough source and command information for an agent on that host to execute it cold. If the host or credentials are unavailable, the job stays blocked; no surrogate receipt is manufactured.

## Current bootstrap

The initial ledger concentrates on current `main` rather than manufacturing historical chores. Existing exact GitHub-hosted evidence can be recorded independently; physical phone/tablet, independent container/local x86-64, and Hetzner remain pending or blocked until actually exercised.
