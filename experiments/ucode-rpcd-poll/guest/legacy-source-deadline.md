# Installed legacy poll source deadline

Use a disposable networkless x86/64 Q35 guest on OpenWrt 23.05.5 or
24.10.8. Install the prior tested fwlive 0.1.61 IPK for the release.
The harness verifies the exact installed owner, legacy reader and
fwlive ACL against their digests. It uses the normal stock System Log
role and does not change either ACL. A 384 MiB guest was used to boot
the legacy EFI image and run the fixture.

From the repository root, create a guest archive with the fixed legacy
overlay and the current serialized capture module.

```sh
sh experiments/ucode-rpcd-poll/guest/legacy-source-bundle.sh > legacy-source.tar
```

Stage the archive on read-only fixture media and extract as root in
`/tmp/fw1502` inside the guest. Run from that directory.

```sh
sh legacy-source-deadline.sh --disposable-qemu
```

The fixture logs a known firewall event, compares the installed baseline and
the legacy capture overlay, and pauses only the pinned local logd process.
On 24.10 the fixture points System Log at a private missing path to verify
live fallback. The authorized HTTP call must return the existing
`log_read_failed` shape while logd remains paused. The stock combined role
can use app polling and is denied raw `log.read`. Resuming logd must let
the same session read a new event under the same service identities. A
bounded resume watchdog covers interrupted runs.

Adaptive state is disabled in this fixture so the result isolates the
source. Owner-loss cancellation, file-source lifetime and adaptive feedback
under legacy timeout require separate evidence. The previous legacy
file-cap and stock CGI comparisons remain recorded on #1502. The harness
unmounts its own overlay and verifies original installed source, configs,
ACL and signatures before guest shutdown.

Both releases returned the typed source failure in 5.02 seconds, recovered
with the original HTTP session, restored the stock source and powered
down with exit zero. The fixture archive SHA-256 was
`b1f4f4b0e261a4fa7ec291505f11bbe27a1f0ec44b10a45cd01d08f7bccf1fd6`.
