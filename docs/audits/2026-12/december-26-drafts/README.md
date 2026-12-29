# Cat Food draft review, December 26, 2026

Historical observations and recommendations at the linked revisions.

## Two open Cat Food drafts already reached trunk

[isomorphisms/catfood PR #174, “Integrate device profiles, APK evidence and runtime preflights”](https://github.com/isomorphisms/catfood/pull/174) brought both changes into trunk on December 7. I checked ancestry against that merge and [current Cat Food trunk](https://github.com/isomorphisms/catfood/commit/2a5c5c2b81884ba77a3426317092f3ba83febce6). Both draft tips have zero additional commits. I left the records open.

- [isomorphisms/catfood PR #144, “Consume scoped Android profiles before diagnostics (BC-CF01-S01)”](https://github.com/isomorphisms/catfood/pull/144) added the device profile reader. Its original target was an intermediate branch.
- [isomorphisms/catfood PR #157, “FastChat: plan TAB_P10 independently of the phone pair”](https://github.com/isomorphisms/catfood/pull/157) added independent tablet build planning. Physical tablet acceptance was outside that planning change.

## Seven other Cat Food drafts remain

**[isomorphisms/catfood PR #132, “Make Python 2 Grease development and Android csvkit explicit opt-ins”](https://github.com/isomorphisms/catfood/pull/132)**

The [October instruction](https://github.com/isomorphisms/catfood/pull/132#issuecomment-6102589451) requires checking whether the initial shell installation brings C++ onto user systems. The branch also conflicts with current bootstrap work.

**[isomorphisms/catfood PR #133, “Qualify compiled Grease ELF independently of Python 2 development (#132 follow-on)”](https://github.com/isomorphisms/catfood/pull/133)**

This merges cleanly into the Python 2 branch. The [recorded hold](https://github.com/isomorphisms/catfood/pull/133#issuecomment-6102589693) specifically preserves the draft. A test executable and a matching digest do not establish that the actual Grease runtime and bootstrap avoid C++.

**[isomorphisms/catfood PR #134, “Earth 4A: package exact Idriç 94dfd99b and verify fresh-host Intervals”](https://github.com/isomorphisms/catfood/pull/134)**

The [fresh-host run](https://github.com/isomorphisms/catfood/actions/runs/38090627721) covered packaging revision `d35a0b0`. The [current revision lacks matching acceptance records](https://github.com/isomorphisms/catfood/actions/runs/47890168458/job/146877960100). The original compiler archive had a 14-day retention period.

**[isomorphisms/catfood PR #153, “Install native Grease first on SDF; stage NetBSD Idriç workbench”](https://github.com/isomorphisms/catfood/pull/153)**

The [hosted job](https://github.com/isomorphisms/catfood/actions/runs/47888397122/job/146871645387) stopped before testing because Python 3.9 was unavailable on Ubuntu 26.04. The live NetBSD installation remains unverified.

**[isomorphisms/catfood PR #155, “Stage verified AZ Android package pins and detect upstream contract drift (#95)”](https://github.com/isomorphisms/catfood/pull/155)**

All ten PR workflows passed. The description explicitly holds automatic merging of the candidate package pins. It records pending Android installation and execution checks, and the branch now conflicts with trunk.

**[isomorphisms/catfood PR #159, “Begin native macOS ARM64 Cat Food workbench with compiler smoke and M4 Pro profile”](https://github.com/isomorphisms/catfood/pull/159)**

The [hosted ARM64 compiler check](https://github.com/isomorphisms/catfood/actions/runs/42310706646) passed. The author requested design review. [Real project builds and machine checks](https://github.com/isomorphisms/catfood/pull/159#issuecomment-7080153565) remain open.

**[isomorphisms/catfood PR #160, “Deliver checksum-pinned Go SMS book reader binaries to A1 and C67”](https://github.com/isomorphisms/catfood/pull/160)**

The four added lines pin a mock reader. The [handoff artifact expired](https://github.com/isomorphisms/catfood/actions/runs/42662525488/job/129317514628) and the [source check](https://github.com/isomorphisms/catfood/actions/runs/42662525103/job/129317513568) found no matching acceptance records. The package tables have also changed on trunk.
