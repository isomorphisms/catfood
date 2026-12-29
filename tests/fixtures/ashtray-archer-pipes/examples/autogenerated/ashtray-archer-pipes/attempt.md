# Program attempt • Ashtray-Archer with Cat Food and Flexible Pipes

Status • PASS for the local Idriç verifier. Native package qualification remains open.

## Purpose

Test whether an installed command invoked through Flexible Pipes keeps the same job identities, evidence type, proof categories, supporting text and status distinctions as the separately owned ai-ci expectations. Exercise Cat Food registration and command selection in a disposable Debian x86-64 workbench. No private credentials or external service queries.

## Intended behavior

The Idriç program reads one complete captured TSV stream and its independent expected table. It rejects a missing header, absent or extra rows, another provider, live provenance, a substituted category or a changed status. A Grease test driver deals with invocation, file identity and failure paths. The upstream Flexible Pipes runner and jq use the existing JSON protocol.

## Type-system sketch

### Values and domains

Feed has two cases, proof audit and job status. A cell is decoded Text. A valid audit row comes from Indeed synthetic-fixture and has eight fields. A valid status row comes from Jobicy offline-fixture and has eight fields. The required row counts are ten and three respectively.

### Types and signatures

- project : Feed → Text → Maybe Text
- accepts : Feed → Text → Text → Bool
- check : Feed → Text → Text → IO ()

### Actions and effects

Read two files from the supplied absolute paths. Fail on I/O or decoding errors. Pure comparisons never invoke providers. Show one line of output on success and a failing process status on disagreement.

### Laws, invariants and errors

Order, duplicate count and trailing empty clauses matter. Evidence from one provider cannot satisfy the other. Unknown may never turn into closed. No empty success. Externally compare stdout and stderr SHA-256 to the runner's recorded digests and the admitted argv to the independently retained specification.

### Runtime and backend boundary

Use the Idriç compiler with Chez on Debian x86-64, base text and file operations. Use Grease D for process-level tests, the existing FP Python entry point for its own protocol and jq for JSON checks. No network library in the oracle. No RefC.

## Idriç attempt

Source • VerifyJobs.idric

## Result and evidence

The first Idriç invocation under 2bce7677f failed to infer the result type of a traversal in the argument to a case expression. It reported “Can't infer type for case scrutinee” and the unchecked compile continued as far as a Chez error. Explicitly stating Maybe (List Text) fixed it. A separate --check invocation now precedes compilation. The compiler command takes VerifyJobs.idric and the -o verify-jobs option. The actual calls are in prepare.grease.

The executed verifier returned MATCH for each provider. It rejected a different proof category, a changed status, a false live label, a short table, an empty file and a provider swap. Its comparisons apply to the selected columns of the two fixed cases. They do not establish free-text classification accuracy on arbitrary job ads.

## Fallback and language work

No alternative language implementation of the verifier was used. The first language issue was contextual type inference for traverse in a case. A reduced acceptance test would remove the explicit result annotation and check that Maybe is inferred from the constructors, or at minimum require compilation to stop at the type error before the backend runs.

The upstream runner owns command execution. The driver separately checks digests, argv and semantic assertions. The use of a prebuilt native ICU library limits client qualification. The verifier has no ICU dependency.
