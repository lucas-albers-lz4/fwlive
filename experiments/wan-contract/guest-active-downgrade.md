# Active WAN downgrade and restoration on Q35

This isolated fixture tests one active downgrade, not active removal or a
service restart. It uses the exact unsigned `0.1.61-r1610` native trial APK
from #1607 and the pinned local stock `0.1.61-r2` APK. It does not modify a
feed or a physical router. The package hashes are respectively
`3fbcd895b37ef462fcf975380f21082b0493687083c09c871299777d55adbfde` and
`9af4b7dca443443cbedb5a571edca46ef58a2a938568f150195428cbef1e39a2`.
The SDK build and ordinary HTTP-role proof are in the installed-dispatch
fixture evidence. The Q35 stock raw image SHA-256 was
`c1b1fd769b8c73562b5a12f14bde1593189035c72ace1a8d949eb155a59c2416`.

The fixture checks the disposable Q35 board, 25.12.5 release, no physical
network device, root, a read-only fixture mount and input checksums before
changing the guest. It installs r2, records the executable, ACL, configs,
world and stateless nft rules, installs r1610 and verifies stock read-only
roles cannot call either WAN method. In the guest only it bind-mounts a
private wrapper over firewall init. The wrapper pauses the authorized Enable
actor at reload, after its native UCI commit. While paused the test pins the
actor PID and start time, checks mask `3`, a baseline marker, and no applied
WAN log rule, then downgrades to r2. The same actor, mask, marker and nft
state must survive the downgrade. The wrapper is released to the original
firewall init and its exit recorded.

The observed original HTTP client returned **transport exit 4**; its response
and the cause of that transport result were not established. The fixture asserts the same rpcd
PID across the downgrade. It verifies the exact ordered gate and successful
reload records and waits for the pinned actor identity to disappear before
clean restoration. The native actor had exited when observed,
the original firewall init reported zero, and nft contained the WAN log rule.
The fixture does not label this a successful RPC reply. It then removed r2,
verified raw mask `002`, absent marker and applied rule, reinstalled r2, and
checked exact original executable, ACL, config, world and nft rules. The
fixture returned zero and the guest powered down. Earlier attempts exposed an
unsupported fractional BusyBox sleep, followed by a diagnostic run recording
the transport result; their logs are retained separately.

Evidence from the final run:

- Guest script SHA-256 `941b90e97dac00670b7f1c196acd2aa387b49a017419ac6e36dc7e27b7fcea81`.
- Read-only fixture disk SHA-256 `c937e7b6d72dca48ccb915ee9817a168d464abcff460e3611d0e94f8d488a9ba`.
- Raw serial SHA-256 `e932c9d88ea060038aa4d50062c2e24c78d3fe272003ff00459bfa7811085eaa`.
- Host runner SHA-256 `c09f8acf807553e070bceede0bb3314af5d4fe7f1a804a6065e167958a982e0e`.

The local raw logs, runner, packages and fixture are retained in
`/home/lalbers/.cache/fwlive-release/wan-active-review-downgrade`. To reproduce,
copy this script into a private stage as `guest-active.sh`, copy both pinned
APKs beside it, write `SHA256SUMS` over those three files, and make an ext4
fixture disk with `mkfs.ext4 -d`. Create a fresh qcow2 overlay backed by the
pinned raw stock image, then run `guest-active-downgrade-run.py` in the
private directory containing `guest.qcow2` and `fixture.ext4`. The runner
uses one vCPU, 128 MiB, `-net none` and a read-only fixture disk. It stops
only the QEMU process it started. The test's committed script is identical
to the measured script; verify all hashes before running.
