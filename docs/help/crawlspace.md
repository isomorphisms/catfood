# Crawl Space

Repository: https://github.com/isomorphisms/crawlspace.git
Cat Food role: Android runtime bridge from ordinary Termux to the Android shell identity.

## Device delivery

Phone and tablet consume published binaries. Neither device compiles Crawl Space or installs a compiler for it.

The ARMv7 phone receives:

- `~/opt/bin/crawlspace`, pinned to an exact Crawl Space source commit and SHA-256;
- `~/opt/bin/crawlspace-bootstrap`, the Cat Food-owned post-reboot bootstrap helper;
- Termux `android-tools` only as the runtime facility that provides `adb` for the current one-time shell-daemon start.

The C67 and TAB_P10 receive the AArch64 client. Cat Food leaves ADB bootstrap deferred on both.

## Phone use

Check the client and daemon on the A1.

```sh
crawlspace --build-id
crawlspace discover
crawlspace identify
```

The client and daemon must both report build `5746ff366b38cc0d76b36ead4ab366a3f6f973fc`. A stale client stops bootstrap before any ADB call. Update the [runtime package](../../android/README.md#upgrading-an-installed-package) first.

The same daemon must advertise `crawlspace.run-bounded.v1` and identify as `daemon_uid=2000`, `daemon_authority=shell`, and `daemon_role=native-command-bridge`. A ready daemon handles repeated commands directly.

```sh
crawlspace run /system/bin/id
crawlspace run /system/bin/logcat -d
```

After a reboot, if discovery reports the daemon absent:

```sh
crawlspace-bootstrap
```

The helper uses an already-connected Wireless debugging session to start the daemon, verifies `uid=2000(shell)`, and exits. It does not build source on the phone.

Normal `./catfood` phone provisioning runs the helper in `--if-connected` mode. An unavailable ADB connection leaves the post-reboot start explicitly pending instead of compiling a fallback or failing unrelated runtime package delivery.
