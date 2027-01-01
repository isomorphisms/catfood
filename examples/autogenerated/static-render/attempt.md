# Static browser delivery

A route takes an inventory name, a full commit, and a fresh absolute output
directory. Its input is a finite map from regular Git paths to relative
site paths with one index.html. Its output is a directory and a TSV mapping
each public file to the SHA-256 of the exact bytes served. Changing the
workbench or URL prefix must leave those bytes invariant. Ambiguous sources,
absent assets, conflicting destinations and unregistered tools are errors.

This is the same pre-toolchain operation as the existing Cat Food checkout
lookup and source acquisition commands. It runs from a clean checkout on a
static host builder before Grease, Idriç or a browser is installed. The
stage-zero interface reads Git objects and never runs a program supplied by
a render project. A later Idriç implementation would need a bootstrapped
runtime with Git object access, binary file output, digests and atomic
directory rename before workbench provisioning. No compiler result is claimed.
