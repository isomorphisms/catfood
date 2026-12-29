# Why Cat Food still tried Python 2

[isomorphisms/catfood PR #132, “Make Python 2 Grease development and Android csvkit explicit opt-ins”](https://github.com/isomorphisms/catfood/pull/132)  
Oldest open draft · Opened October 10, 2026 · Reviewed December 28, 2026

**Keep this draft open.** The model found a real unwanted build step and made a useful change. It chose too narrow a test of success. A host could skip building Python 2, still try to launch it, and finish without a usable Grease command.

## Required behavior

The host must have a working Grease command under the agreed implementation constraints. [The October 10 handoff](https://github.com/isomorphisms/catfood/issues/131#issuecomment-6101650807) left native delivery and device evidence unresolved. The [C++ hold](https://github.com/isomorphisms/catfood/pull/132#issuecomment-6102589451) followed the last commit. A compiled binary running without Python 2 cannot by itself establish compliance with both requirements.

## What the original tests could detect

I ran the [original dependency suite](https://github.com/isomorphisms/catfood/blob/371f9b77e2822806f1dc4b53a57418ce23029105/tests/python-dependencies.sh) under Debian’s `sh` in isolated copies. Each row changes one thing relative to the [draft head](https://github.com/isomorphisms/catfood/commit/371f9b77e2822806f1dc4b53a57418ce23029105). The old files came from [the original base](https://github.com/isomorphisms/catfood/commit/395cdb37a542e653b77d606879bcb78362f2485e). All five runs used the same test file.

| Input | Exit | Meaning |
|---|---:|---|
| Draft unchanged | 0 | Baseline passed. |
| Restore the original build-tools.sh | 61 | The fixture caught the attempt to configure Python 2. |
| Restore the original bootstrap.sh | 1 | The fixture caught the loss of the bootstrap guard. |
| Restore the original refresh.sh | 0 | **Missed.** The old launcher ran, failed, and the fallback shell succeeded. |
| Force csvkit installation on the default Android path | 0 | **Missed.** The unwanted installer ran. |

The [old refresh logic](https://github.com/isomorphisms/catfood/blob/395cdb37a542e653b77d606879bcb78362f2485e/refresh.sh#L35-L48) first tried the stale Grease command. The fixture logged its invocation and returned 87. The next command worked. [Line 175](https://github.com/isomorphisms/catfood/blob/371f9b77e2822806f1dc4b53a57418ce23029105/tests/python-dependencies.sh#L169-L175) used a standalone `! grep`. In this shell, `set -e` does not stop on that negated command. Replacing just that assertion with an explicit failure on a match rejected the old file with exit 86 and passed the draft. The same problem affects the [csvkit assertion](https://github.com/isomorphisms/catfood/blob/371f9b77e2822806f1dc4b53a57418ce23029105/tests/python-dependencies.sh#L195-L206). An explicit failure rejected that regression too.

## What the model missed in the product

**The first invocation comes earlier.** On a Linux host the [entry point](https://github.com/isomorphisms/catfood/blob/371f9b77e2822806f1dc4b53a57418ce23029105/catfood#L485-L510) enables shell installation by default. [Provisioning](https://github.com/isomorphisms/catfood/blob/371f9b77e2822806f1dc4b53a57418ce23029105/provision.sh#L131-L134) runs the first `ysh` on the search path to see whether it works. Only later does [bootstrap](https://github.com/isomorphisms/catfood/blob/371f9b77e2822806f1dc4b53a57418ce23029105/bootstrap.sh#L53-L68) reject known development paths.

I put the [original development launcher](https://github.com/dilapidated-shed/oils/blob/5651cf97a1b5042f24f14112a7ade9a1518eb0bc/bin/ysh#L1-L3) and its [Python 2 entry point](https://github.com/dilapidated-shed/oils/blob/5651cf97a1b5042f24f14112a7ade9a1518eb0bc/bin/oils_for_unix.py#L1-L5) from the October workflow on the search path. I used an inert marker in place of Python 2 and isolated downloads, package installation and refresh. The unmodified Cat Food entry point and provisioning script called the marker with the legacy option both unset and explicitly zero. Disabling the initial YSH probe as a control reached refresh without calling the marker. This establishes an attempted invocation. No Python 2 interpreter was installed or run.

**A filename could stand in for Grease.** The [linker](https://github.com/isomorphisms/catfood/blob/371f9b77e2822806f1dc4b53a57418ce23029105/update-tools.ysh#L336-L340) accepted an executable in a conventional directory. Its [positive fixture](https://github.com/isomorphisms/catfood/blob/371f9b77e2822806f1dc4b53a57418ce23029105/tests/python-dependencies.sh#L138-L147) was a shell script that immediately exited zero. In a separate simulation with unrelated commands stubbed, a script that printed `grease=42` and exited 87 passed the [old doctor](https://github.com/isomorphisms/catfood/blob/371f9b77e2822806f1dc4b53a57418ce23029105/doctor.sh#L78-L84). That inherited defect has since been [corrected](https://github.com/isomorphisms/catfood/blob/16c480e80035e24b52c518d0123f9092e0c3c0e3/doctor.sh#L84-L86).

## What the green checks meant

Six of seven PR workflows succeeded. The [dependency workflow](https://github.com/isomorphisms/catfood/actions/runs/38082259029/job/114301420299) checked out a synthetic merge with the same file tree as the draft. The [Grease workflow](https://github.com/isomorphisms/catfood/actions/runs/38082258983/job/114301433053) explicitly enabled the Python 2 development build. The [follower workflow](https://github.com/isomorphisms/catfood/actions/runs/38082259113/job/114301420680) could not find matching source records and stopped before a complete workbench run. None demonstrated usable compiled Grease on a clean default installation.

[isomorphisms/catfood PR #133, “Qualify compiled Grease ELF independently of Python 2 development (#132 follow-on)”](https://github.com/isomorphisms/catfood/pull/133) added checks for binary identity, architecture, digest and alias behavior. Its compiled test double did not supply an eligible production runtime. The existing Android recipes for [ARMv7](https://github.com/dilapidated-shed/grease/blob/5ff32e2208440ccfe02ee38c17e6626719bcaf87/phone/build-armv7-runtime.sh#L96-L127) and [ARM64](https://github.com/dilapidated-shed/grease/blob/9b3dc89048911bd0e23ee992fe00dcb3cd427f63/tablet/build-aarch64-runtime.sh#L95-L126) invoke C++ compilers and request static linking. Those recipes predate the draft. This is producer-source evidence only.

## What to keep

[Current Cat Food](https://github.com/isomorphisms/catfood/commit/16c480e80035e24b52c518d0123f9092e0c3c0e3) already has the [optional csvkit path](https://github.com/isomorphisms/catfood/blob/16c480e80035e24b52c518d0123f9092e0c3c0e3/provision.sh#L58-L81) and a [stronger three-profile regression](https://github.com/isomorphisms/catfood/blob/16c480e80035e24b52c518d0123f9092e0c3c0e3/tests/optional-csvkit.sh#L24-L40). The [host still defaults to Python 2](https://github.com/isomorphisms/catfood/blob/16c480e80035e24b52c518d0123f9092e0c3c0e3/build-tools.sh#L153-L163). The draft is 214 commits behind and conflicts with the current branch.

Rework the host selection against current Cat Food. Test both a clean installation and an upgrade with an old launcher first on the search path. Start at the public entry point. Record every interpreter attempted, the identity of the chosen executable, its exit status and the alias/unalias result. Require a clear stop when an eligible implementation is missing. Keep developer and historical suite results separate from runtime acceptance.

No GitHub changes, deployments or device tests were made during this review.
