# fwlive ucode migration prototype

The first target is the OpenWrt 25.12.5 x86/64 and LuCI combination used for the v0.1.61 upstream snapshot. These experiments are outside the shipped package. Run them on a disposable guest.

## Stages and acceptance checks

| Stage | Scope | Evidence required before a package change |
| --- | --- | --- |
| RPC contract | Capture the shell object signatures, read and write grants, rule labels and targets, and response limits. | Run the same case files against every candidate. Verify registration and session grants through the installed HTTP endpoint. |
| Rules | Build labels, suffix targets and fold evidence in a ucode worker, then call it through a native rpcd object. | Compare structured replies and limits. Under concurrent calls, verify that other rpcd methods respond. Observe timed-out workers, restart cleanup, and default and larger rulesets. |
| Poll and DNS | Port pure input, authorization and reply logic before moving the process and adaptive state plumbing. | Test all four combinations of fwlive and System Log grants with actual sessions. Cover malformed inputs, logd errors, adaptive recovery and bounded lookups. Measure CPU, memory, latency and forwarding impact against v0.1.61. |
| WAN logging | Keep the existing helper as the sole writer while the read paths stabilize. Port the transaction and uninstall behavior together. | Replay initial mask, zone identity, concurrent staging and reload-failure cases with real UCI. Keep the same baseline format across upgrade and rollback. Prove disable, same-version reinstall, version-changing upgrade and removal on APK. |
| Package transition | Move the proven methods to a single owner of the `fwlive` ubus object. | Exercise clean install, upgrade from the exec plugin, downgrade, removal, registration after restart and in-flight request handling. Repeat dependency and compatibility checks for supported feed builds. |

The WAN baseline uses `tests/fwlive-logging.test.sh`, `tests/fwlive-logging-lock.test.sh`,
`scripts/qemu-uci-stage-revert-smoke.sh`, `scripts/qemu-reload-revert-smoke.sh`,
and `scripts/qemu-logging-uninstall-smoke.sh`. When a ucode writer exists,
drive both versions through their public methods and compare the reply,
committed mask, pending delta, and baseline marker after each transition.
Keep the real-UCI and failure injection evidence separate.

## Test the remaining read paths

- [Direct logd poll contract](../ucode-rpcd-poll/README.md) exercises typed
  limits, both grant decisions for the same session, and the generated
  classifier against native logd-shaped rows.
- [Reverse DNS contract](resolve.md) compares reply shape, lookup order, byte
  bounds and admission limits with the shell against shared resolver fixtures.
- [Typed classifier decision](classifier.md) verifies a ucode port of the
  generated awk decision against the shared classifier spec and five corpora.

The installed v0.1.61 APK passed the four-session HTTP ACL smoke, the
same-version APK reinstall check, and the uninstall checks for restoring the
saved mask and preserving a later operator change. That evidence applies to the
shell baseline. The poll and DNS workers are reusable logic with injected
dependencies. DNS also has an optional native PTR lab CLI. Both need rpcd binding, adaptive
handling and package tests before activation.

## First packaged slice

Keep rpcd's existing executable plugin interface for the first package
candidate. An executable ucode entry point can reuse the existing
`fwlive` object and isolate the work from the rpcd event loop. Start with
methods that can use bounded direct APIs or an already supervised helper.
The exec interface alone cannot terminate a subprocess tree. Keep the
native wrapper as a lab candidate until its process supervisor can bound
worker stdout, enforce an absolute deadline, and terminate and reap the
whole worker group after failure or service restart.

Recheck the actual nft and DNS processes under timeout and restart in a
disposable guest. Capture both the returned RPC outcome and proof that all
tracked workers and descendants exited. If a separate worker service is
needed, test its local ubus ACL and shutdown path before exposing an
installed method. See the [25.12.5 rpcd package pin](https://github.com/openwrt/openwrt/blob/v25.12.5/package/system/rpcd/Makefile).

## Run the rules contract on a host

Run the shell contract and the worker against the same UCI and nft fixtures.
The worker invocation skips the object signature test because registration
is exercised separately below. The host needs a ucode interpreter with the
`fs` module.

```sh
npm run test:rpc-contract
npm run test:rpc-contract -- --rules-worker ucode experiments/ucode-rpcd/rules.uc
```

The worker keeps text-mode `nft list ruleset` and the stock UCI CLI as its
inputs. It uses two fixed command strings, reads in chunks, and caps each dump
at 4 MiB and 128 KiB per line. An oversized nft input returns
`ruleset_too_large` with only UCI data. An oversized UCI input discards partial
UCI records and reports truncation. Both failed commands discard partial
records. The shell can retain records from a failed UCI command, so this is an
intentional prototype difference. Total JSON output is capped at 64 KiB independently of the number
of rule labels.

## Register on a disposable guest

The native script registers `fwlive_ucode_prototype.rules` alongside the
shipped `fwlive` object. It defers via a separate rpcd exec object so a slow
nft subprocess does not occupy the rpcd event loop. It allows two calls in
flight through the native object. A direct privileged call to the separate
exec object bypasses that guard. Both prototype objects lack web ACL grants,
and the fixed worker
receives no arguments, input, or session credentials. Keep this experiment
confined to a disposable guest.

Install `rpcd-mod-ucode`, `ucode-mod-ubus` and `ucode-mod-fs` on the guest.
Copy the three experiment files to the guest and check that the destination
paths are absent. Run as root from the directory containing the files.

```sh
(
	set -eu
	for path in /usr/share/rpcd/ucode/fwlive-prototype.uc \
		/usr/libexec/rpcd/fwlive_ucode_prototype_worker \
		/usr/libexec/fwlive-ucode-prototype-rules; do
		test ! -e "$path" && test ! -L "$path" || exit 1
	done
	cp fwlive-prototype.uc /usr/share/rpcd/ucode/fwlive-prototype.uc
	chmod 0644 /usr/share/rpcd/ucode/fwlive-prototype.uc
	cp fwlive_ucode_prototype_worker /usr/libexec/rpcd/fwlive_ucode_prototype_worker
	chmod 0755 /usr/libexec/rpcd/fwlive_ucode_prototype_worker
	cp rules.uc /usr/libexec/fwlive-ucode-prototype-rules
	chmod 0755 /usr/libexec/fwlive-ucode-prototype-rules
	/etc/init.d/rpcd restart
)
```

Wait for rpcd to register both objects. Compare parsed JSON from
`ubus call fwlive rules '{}'` and
`ubus call fwlive_ucode_prototype rules '{}'`. With a deliberately slow test
worker and both slots in use, confirm a third prototype call returns busy
and that an unrelated rpcd call still responds. A timeout result only proves
the caller got an error. Check the worker, its descendants, and whether a
later call can get a slot. Repeat the cleanup check after an rpcd restart with
an active request.

Remove the three installed files, then restart rpcd. Verify both prototype
objects are absent and the shipped six methods are still registered.

```sh
rm /usr/share/rpcd/ucode/fwlive-prototype.uc
rm /usr/libexec/rpcd/fwlive_ucode_prototype_worker
rm /usr/libexec/fwlive-ucode-prototype-rules
/etc/init.d/rpcd restart
ubus -v list fwlive
```

## Results on OpenWrt 25.12.5

- The installed shell and native prototype returned equal structured replies
  on the guest's default firewall and after adding an unhooked nft chain with
  a labeled prefix, cosmetic prefix and comment-only label. The host contract
  covered varied UCI and
  nft rules, malformed and partial output, and reply limits.
- On this idle x86/64 guest, the median of three batches of ten serial rules
  calls was 31 ms per call for shell and 15 ms for the prototype. The batch
  timing includes the ubus client and covers only this ruleset and guest.
- The guest's `nftables-json` returned structured output for the test table,
  and the ucode UCI cursor imported successfully. Check their availability on
  target images before replacing the legacy text readers.
- Two workers delayed for three seconds completed. The third call returned busy
  and the existing fwlive logging status method stayed responsive.
- Worker exit failure and invalid JSON returned `prototype_worker_failed`.
  At the configured 30-second rpcd timeout a request returned that error and
  a new call succeeded, but the test worker's sleep child survived. Restarting
  rpcd while the worker was active left both the worker and its child alive
  two seconds later. The test used a deliberate sleep child in place of nft.
  The fixture and its processes were removed and the shipped object verified
  after restart.
- A separate native probe reported the same root peer metadata for a direct
  ubus call and for a non-root HTTP session. Before connecting poll, verify the
  authenticated HTTP session value explicitly and require both access checks
  for that same session. Peer metadata cannot establish the browser's grants.

Before packaging, supervise the worker and its children, bound their lifetime
after timeout or restart, and retest the actual nft and resolver processes.
This scoped result does not prove loaded-router performance or feed upgrades.

The installed target uses rpcd and rpcd-mod-ucode `2026.10.04~d99f703e-r1`
and ucode `2026.01.16~85922056-r2`. The older feed releases need separate
dependency and API checks.

References: [rpcd ucode example](https://github.com/openwrt/rpcd/blob/master/examples/ucode/example-plugin.uc)
and [rpcd exec supervisor](https://github.com/openwrt/rpcd/blob/master/plugin.c).
