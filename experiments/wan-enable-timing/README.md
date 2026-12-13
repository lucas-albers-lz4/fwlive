# WAN Enable timing experiment

Run from a checkout containing the three historical revisions and a native
libuci CLI. The test uses temporary config, override, delta and marker paths;
it refuses calls when the ambient `/tmp/.uci/firewall` exists. It performs no
firewall reload and makes no intentional host configuration changes.

```sh
FWLIVE_TEST_UCI_NATIVE=/absolute/path/to/uci python3 experiments/wan-enable-timing/run.py --samples 10
```

The script extracts the shell helper from 12053d7ee2 (before #1480),
fa93f4e352 (after #1480), and de35a1ccc4 (current baseline). It rotates case
order across samples. Each fresh fixture enables logging from absent `log`.
The quoted fixture has 32 LAN zones and quoted rule/zone descriptions, matching
the native budget fixture. The command checks successful changed replies and
counts native UCI invocations under the lock.

## Host observation, 2026-12-12

Linux 7.0.0-44-generic x86-64, AMD Ryzen 7 5800X, native UCI at
`/tmp/fwlive-1452-build/uci`, 10 serial samples per case. Times in ms;
maxima are sample maxima, not statistically reliable tail percentiles.

| Revision | Fixture | Lock median / max | Enable median / max | Locked UCI calls |
| --- | --- | ---: | ---: | ---: |
| before | small | 106.9 / 144.7 | 134.7 / 168.0 | 53 |
| before | quoted | 122.2 / 163.4 | 241.0 / 311.7 | 53 |
| after | small | 157.3 / 175.2 | 182.2 / 199.8 | 73 |
| after | quoted | 172.5 / 185.2 | 293.8 / 305.4 | 73 |
| current | small | 156.3 / 169.3 | 183.5 / 195.4 | 73 |
| current | quoted | 174.4 / 224.4 | 295.4 / 341.6 | 73 |

Lock timing begins immediately after successful flock and ends just before
unlock. Enable timing encloses the shell function, including selection and a
stubbed reload. The date calls, instrumentation, subshells and host scheduler
add overhead; the wall-clock `date` timestamps can be affected by clock
adjustments. The test does not include RPC, real firewall reload, lock
contention or router hardware. It provides comparative host evidence, not
router latency or a packaging decision. Repeat on a disposable guest and
representative low-power hardware with real reload separated before deciding
whether optimization is needed; preserve race and marker checks.

## Disposable guest real-reload observation

On the authorized OpenWrt 25.12.5 x86/64 QEMU guest, revision
`r33051-f5dae5ece4`, ten serial samples per revision and fixture used native
`/sbin/uci`. Each Enable used isolated fixture and delta directories. The
reload callback invoked the real `/etc/init.d/firewall reload` against the
unchanged guest firewall, not the isolated fixture; it therefore measures
stock firewall reload separately, not reload cost for 32 zones. The management
LAN remained intact. Two initial smoke samples per case preceded these results.

| Revision | Fixture | Lock median / max ms | Enable median / max ms | Real reload median / max ms | Locked UCI calls |
| --- | --- | ---: | ---: | ---: | ---: |
| before | small | 50 / 60 | 120 / 160 | 70 / 100 | 53 |
| before | quoted | 90 / 100 | 210 / 240 | 70 / 100 | 53 |
| after | small | 60 / 70 | 160 / 170 | 85 / 100 | 73 |
| after | quoted | 130 / 140 | 260 / 280 | 85 / 100 | 73 |
| current | small | 65 / 80 | 160 / 180 | 85 / 100 | 73 |
| current | quoted | 120 / 140 | 245 / 260 | 80 / 80 | 73 |

The [raw observations](guest-results-2026-12-12.txt) are centiseconds from
`/proc/uptime`, so precision is only 10 ms. Maxima are observed sample maxima,
not a reliable percentile. Enable includes real reload; lock and reload timing
are measured separately and instrumentation adds overhead. Cases ran in fixed
order; cache and system load may affect comparisons. This x86 guest is not
representative low-power hardware. Firewall and network config hashes matched
before and after, no nonempty default firewall delta remained, and `system` and
`session` ubus objects were present. The test files were removed. An initial
smoke aborted before a mutation because an empty default delta appeared after
preflight; the guard now accepts an empty regular file but refuses a nonempty
one or symlink. No file was removed as part of that adjustment.

## Exact-master disposable guest repeat, 2026-12-13

The repeat used a fresh OpenWrt 25.12.5 x86/64 Q35 guest at
`r33051-f5dae5ece4`, with one KVM vCPU and 512 MiB RAM on an AMD Ryzen 7 5800X
host. The guest booted from a private overlay on the official ext4 image after
verification of the release manifest signature and image SHA-256.

The existing guest harness and both control helpers were unchanged. The
`before` lane used `12053d7ee2`, the `after` lane used `fa93f4e352`, and the
`current` lane used only the helper from master
`291339b590b6633bd7222f6ab5fa734cc6846d81`, including the #1527 and #1532
selection guards. Each sample used native `/sbin/uci` and fresh private UCI
config, override, delta and marker paths. Both fixtures started with the WAN
zone's `log` option absent. The small fixture contained one WAN zone. The
quoted fixture added 32 LAN zones and quoted rule and zone text. Two smoke
rounds preceded ten serial measurements per case in the existing fixed order.

| Revision | Fixture | Lock median / max ms | Enable median / max ms | Stock reload median / max ms | Locked UCI calls |
| --- | --- | ---: | ---: | ---: | ---: |
| before | small | 40 / 40 | 80 / 90 | 50 / 50 | 53 |
| before | quoted | 60 / 60 | 145 / 150 | 55 / 60 | 53 |
| after | small | 50 / 50 | 100 / 110 | 50 / 60 | 73 |
| after | quoted | 80 / 90 | 170 / 180 | 50 / 60 | 73 |
| current | small | 40 / 50 | 110 / 110 | 60 / 60 | 72 |
| current | quoted | 80 / 90 | 170 / 180 | 50 / 60 | 72 |

The [60 measured samples](guest-results-2026-12-13.txt) use `/proc/uptime`
centiseconds with 10 ms precision. The maxima are sample maxima. Both current
fixtures used one fewer locked UCI call than the same-run `after` controls.
The quoted fixture had the same lock, Enable and reload timing summaries as
that control. Enable includes the real `/etc/init.d/firewall reload`, measured
separately against the unchanged stock guest firewall. The fixture configs
stayed isolated from that reload. Both historical control lanes ran faster in
this guest than in the previous guest, so wall-time comparisons use same-run
controls.

The guard passed for the stock configs and default UCI delta. The final
SHA-256 values matched setup for both `/etc/config/firewall`
(`7ec1d9cd5cf448cf26e1360b9fb23f59f60c40cd40a65da6a7d8a162b61af2c5`)
and `/etc/config/network`
(`89e79432ae89ea6a6b5ce23396a4ca71b51cfb3cb532939fb1ac48aff19a64f9`).
The `system` and `session` ubus objects were present at both checks. The
temporary harness files were removed before clean shutdown, and the private
overlay was discarded. Representative low-power hardware, lock contention,
concurrent writer timing and reload cost for the quoted fixture remain
unmeasured.

To repeat only on an explicitly authorized disposable matching guest, copy
`guest-run.sh`, `guest-sample.sh`, `guest-guard.sh` and the three extracted helper revisions
as `before.sh`, `after.sh` and `current.sh` into a new private `/tmp/fw1507`.
Run `cd /tmp/fw1507 && ./guest-run.sh --disposable-qemu` as root. It requires
OpenWrt 25.12.5 QEMU, refuses a nonempty ambient firewall delta or a runtime
firewall override, runs ten samples by default and checks firewall/network
config hashes at exit. A direct `guest-sample.sh` invocation also requires
`--disposable-qemu` as its first argument and runs the same guard and state
verification. `sh tests/wan-enable-guest-guard.test.sh` checks host-side
refusal without starting a guest. A real firewall reload can interrupt connectivity; use a
console and do not run on a production router. This is not proof of nft
runtime state equality or of restoration after forced termination.
