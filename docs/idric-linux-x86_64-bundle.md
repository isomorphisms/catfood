# Pinned Idriç compiler bundle for Linux x86_64 — Earth 4A

Producer: [`.github/workflows/idric-linux-x86_64-bundle.yml`](../.github/workflows/idric-linux-x86_64-bundle.yml).

- **Compiler**: `isomorphisms/Idric@94dfd99bd3e376507fedc8611053b7173b2519f0`, not stock Idris 2 or a moving branch.
- **Host ABI**: Linux x86_64, produced on Ubuntu 24.04. No ARM, Android or other-host qualification is implied.
- **Compiler runtime**: bundled threaded Chez Scheme 10.4.1, source-owned compiler program, six matching TTC library trees (prelude, base, linear, network, contrib, test) and the corresponding support files/C library.
- **External host requirements**: working standard Linux shared libraries and a C toolchain to compile programs emitted by Idriç. These are not an Idriç bootstrap or a source checkout. Native ELF and `ldd` observations are included in the archive.
- **Consumer pin**: `dilapidated-shed/intervals.idr@5590933a1c6668643e8911dfb1260b0ce8c2ee00`.

The `package` CI job builds from the exact compiler source and uploads `idric-linux-x86_64-94dfd99bd3e376507fedc8611053b7173b2519f0.tar.gz` plus its SHA-256 file as **candidate GitHub Actions artifacts**, retained for 90 days. It does not publish a release, edit Cat Food's published binary manifest or claim physical-device acceptance.

The separate `fresh-host-intervals` job starts on a new Ubuntu 24.04 runner, downloads only that archive, checks its SHA-256 and internal payload checksums, and installs it to a separate path. It does **not** check out Idriç, restore the cached compiler, or run a compiler bootstrap. It checks the bundled compiler and threaded Chez, then builds and executes both Intervals packages:

```text
idric --build intervals-idric-core.ipkg
idric-env ./build/exec/interval-idric-core-tests
idric --build intervals-idric.ipkg
idric-env ./build/exec/interval-idric-tests
```

An extracted bundle exposes `bin/idric`, `bin/idris2`, `bin/idric-env` and `bin/scheme`. The Idriç commands set matching `IDRIS2_PATH`, `IDRIS2_DATA`, `IDRIS2_LIBS`, Chez boot-file location and runtime search paths relative to the installed archive, without relying on a copied source tree or the producer's absolute workspace paths. Use `idric-env PROGRAM [ARGS...]` when executing programs compiled by this bundled compiler.

**Acceptance rule**: only a successful `fresh-host-intervals` CI job (and its exact run and archive identity) demonstrates a fresh-host Intervals consumer. The previous passing Intervals run `38058689603` restored an existing compiler cache; that is a different kind of evidence. An artifact upload alone, shell syntax check, or local test does not establish fresh-host compatibility.

The November 15 IB Linux continuation found that the original 14-day artifact had expired. The renewed workflow retains candidates and fresh-host receipts for 90 days. Each renewed archive has its own run and digest; the older archive digest is historical and must not be reused for rebuilt bytes.

## Non-root workspace consumer

`./catfood workspace-idric doctor ABSOLUTE_WORKSPACE` checks the exact bundle
for this task. `install` in place of `doctor` acquires the pinned candidate
from GitHub Actions using authenticated `gh`. With an additional archive
path, `install` checks the supplied `.tar.gz` without network access. The
workspace directory must already exist. Success prints the absolute compiler
path, exact source, producer run, artifact and archive digest. `bin/idric-env`
next to the compiler supplies the matching Chez and boot libraries.

The declared material in `workspace/idric-linux-x86_64.tsv` is the November
15 renewal. Extraction and semantic checks run in a private directory in the
workspace. An existing same-name package must pass the same checks, including
file digests, entry types, link destinations, permissions, Chez arithmetic and
compiler identity. An unavailable artifact, changed existing package, or failed
probe stops the install. The ordinary Android and Grease paths do not request
this task. An independent verifier and further task profiles are tracked in
[Cat Food issue #151](https://github.com/isomorphisms/catfood/issues/151).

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
