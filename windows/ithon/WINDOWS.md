# Ithon for Windows

This folder contains the Ithon front end, type checker and module runner.
It needs an existing Python 3 installation. The standard library is enough.
The host runtime is external. No compiler or package installation is performed.

## Run a program

Open the extracted `ithon` folder in File Explorer. Type `powershell` in its
address bar and press Enter. Run the included arithmetic example.

```powershell
.\ithon.cmd .\examples\optiplex.pi
```

Expected output is `24`. The example uses the i7-13700 core counts as
constants. It does not inspect your PC.

For a negative test, run `.\ithon.cmd .\examples\type-error.pi`.
Expect `expected int, got str` and exit code 1. The line above the error
must produce no output because Ithon checks the entire file before execution.

Use the full path to `ithon.cmd` when calling it from another directory.
It resolves the Ithon files relative to the launcher and leaves your
working directory intact. It tries `py.exe -3` followed by `python.exe`
if `py.exe` cannot be found. To select a specific interpreter, set
`ITHON_PYTHON` to the full path of that interpreter's executable.

## Source and verification

The six files in [sources.tsv](sources.tsv) come unchanged from
[dilapidated-shed/ithon at 74ab6d6044b0](https://github.com/dilapidated-shed/ithon/tree/74ab6d6044b07b76a910978437a34a6b5ac6acda).
They include the [license](LICENSE). The Windows command wrapper and examples
are specific to this bundle. The compiler source tree and Python runtime
are excluded.

The hosted Ithon entry point passed file, command-line, syntax, static-type
and file-extension checks on Linux x86-64 with Python 3.12.16 and 3.13.5.
See `build.json` in the Windows artifact for the results of the CMD tests.
