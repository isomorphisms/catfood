# SDF mailbox preflight

In the already-connected SDF shell, run `sh /absolute/path/to/catfood/sdf/preflight.sh mailbox` from a verified Cat Food checkout. An optional second argument selects an absolute spool path. The default is `/var/mail/` followed by the current login name. The preflight records the observed NetBSD host and checks for a working Python 3.9 or newer. It checks whether the spool is a readable regular file without opening it.

The directory rows record the presence of the candidate source root `~/code`, installation root `~/opt`, its bin, package, download and receipt directories, the historical `~/opt/mbox` checkout and the distinct `~/Mail` and `~/mail` paths. Presence alone establishes neither ownership nor installation provenance. The preflight performs no installation or moves.

The existing [checked mailbox probe](../probes/sdf_mailbox.pi) handles inode, permission, free-space and lock-utility observations with an acquired Ithon frontend. A successful preflight establishes interpreter and spool prerequisites. Delivery-lock and recovery qualification remain outstanding for live filing.
