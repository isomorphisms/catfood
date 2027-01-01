# RHS evaluation host profile

## Dependency preflight

Select the runtime explicitly. Both full profiles first verify the host
and the ICK and Ithon checkout revisions. They acquire and smoke-test
their selected Grease runtime before updating packages, installing the
model environment or compiling ICK. The checked bytes stay in the profile.

| Command | Grease input | Additional work |
| --- | --- | --- |
| `grease-source WORK` | Same-job fixture build and receipts | None |
| `source-profile WORK` | Same-job fixture build and receipts | Full ICK, QEMU and model setup |
| `grease WORK` | Historical artifact 12192502970 | None |
| `WORK` or `from-workspace-file FILE` | Historical artifact 12192502970 | Full setup only after successful acquisition |
| `model-runtime WORK` | None | Model setup only |

The [two missing-archive failures](https://github.com/isomorphisms/ai-ci/issues/542)
remain evidence for the historical route. A successful source build cannot
restore an expired archive. The source record admits only the pinned
builder's scope, five source revisions and four digests.

## Source-built Grease for RHS fixtures

The October binary artifacts expired. The explicit `grease-source WORK`
and `source-profile WORK` routes consume the executable and receipt
directory from [the pinned host build](https://github.com/isomorphisms/ai-ci/blob/76983db8e89eba874189baccad90c4aaca5cf6fd/grease-fixtures/action.yml)
in the current Ubuntu job. The workflow supplies its outputs through
`RHS_GREASE_EXECUTABLE` and `RHS_GREASE_RECEIPT`. The latter command also
provisions the existing ICK, QEMU and model environment.

Both routes check the five source revisions against the build record and
on-disk checkouts, check the executable digest before and after copying,
and run the version and output checks. The build is the partial native D
translation scoped to host fixtures. Its suitability for a particular task
depends on running that task. The record under `provision/grease-build`
comes from the trusted build step in this job. A matching digest alone
cannot establish who built an arbitrary binary.

## Original artifact route

The original commands reject expired metadata before requesting the owner
run or the ZIP. They qualify the specific second attempt, require one
matching source gitlink in a complete tree and check both the downloaded
archive and its executable. Neither route retries through the other.

This bounded profile positively checks GitHub Actions, Ubuntu and x86_64 before provisioning. The workflow pins ICK e3c2a40b4edafc4d9caca55d1f7c094e6aab9589 and Ithon owner PR #14 at d6e83969f82512e920fb17b44326cb54f31d015c. The Ithon checkout's maintained frontend checks every new .pi command before execution; its inherited foreign Python substrate is not consumer source.

ICK is bootstrapped on the build host using the owner's materializer and C-only AArch64 configure route. Bootstrap tool packages and foreign CRT/libgcc support are recorded separately. Every maintained RHS compile and link invokes the pinned, hashed ICK driver and cc1. There is no stock consumer fallback. Runtime acceptance uses QEMU AArch64 on Linux, not Android or physical-device evidence. The actual corpus supplies current bounded qualification for this C/libc surface at O0/O2.

The owner reran https://github.com/dilapidated-shed/grease/actions/runs/38206821183 at the same source 8bad10b21e0fe7fc93e851d705dc9b63dbf9d8fd and inherited source 5651cf97a1b5042f24f14112a7ade9a1518eb0bc. Attempt 2 supplied artifact 12192502970, archive SHA-256 295329ec3bb419d90364fcb5937eafe4306b03f68b7aaa63089dadde8082ffb5, which expired 2026-10-26T14:08:05Z. The extracted executable was byte-identical at SHA-256 7e31cd05b7a9d8fb2a4a9e003a7f3fcb0159138506d17f0fb28da8cbe22aa85c. The preceding artifact 11727693085 expired on October 19 and caused a preserved Flower regression acquisition failure before any Flower tests ran.

Run [test-owner.pi](test-owner.pi) through the pinned Ithon checkout for
offline controls. These use a synthetic ZIP and source payload, simulate
process results and stop at the first attempted package update. They
exercise the profile's acquisition and verification logic without a live
download, Grease execution or ICK build.

The foreign model runtime uses binary torch 2.5.1+cpu and transformers 4.46.3 in an isolated venv. Full installed dependencies, apt packages, host facts, commands, stdout/stderr and exit statuses are retained. Flexible Pipes owns the model invocation command; RHS owns semantic claims and grading.
