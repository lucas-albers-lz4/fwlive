# Firewall Live View Acceptance Criteria

> **Developers** · [Contributing](developer/contributing.md) · [Build & test](developer/build-and-test.md)

## MVP status

The minimum viable product (MVP) and the features planned before the
backport are complete. This work includes the core of stages 1 to 5 and stages
4b, 3.4b and 5.6. Hostnames in [stage 6](#stage-6--inspect--enrichment-done)
and the server-side filter in [stage 7](#stage-7--transport-done) are also
complete. The rule overlay, digest and server-sent events (SSE) remain on
the backlog.

After a change, repeat the checks in [Build and test](developer/build-and-test.md).

---

## Supported versions and targets

`luci-app-fwlive` is architecture-independent. OpenWrt 25.12 ships the optional compiled runtime for `x86_64` and `aarch64_generic`. The browser calls `fwlive.poll`. Before rpcd reads the log, it makes sure that the same session has log access. The lab results describe the listed guest or target.

| OpenWrt | SDK build | Lab target | Release / end-to-end status |
| ------- | --------- | ---------- | -------------------------- |
| **21.02.7** (historical) | ✓ x86-64 (retired) | **x86_64** (KVM, fw3/iptables) | historical `qemu-smoke-fwlive.sh` (2026-06-20) |
| **22.03.7** (historical) | ✓ x86-64 (retired) | **x86_64** (KVM) | historical `qemu-smoke-fwlive.sh` (2026-06-27) |
| **24.10.8** | ✓ armsr-armv8, x86-64 | **armsr/armv8** (production) | ✓ LuCI, ubus, nft log, rules |
| **24.10.8** | ✓ | **x86_64** (fast KVM lab) | ✓ Daily development tests |
| **23.05.5** | ✓ armsr-armv8 | **x86_64** (KVM) | ✓ `qemu-smoke-fwlive.sh` |
| **23.05.5** | ✓ (same `_all` ipk) | armsr/armv8 | The QEMU guest starts slowly under TCG. The lab did not repeat the sign-off for the same package. |
| **25.12.5** | ✓ armsr-armv8, x86-64 | x86 + armsr (QEMU) | The v0.1.63 APKs from the signed feed passed all six RPC checks on both architectures. The live installation of v0.1.64 from the signed feed passed on x86-64. [Installed RPC evidence](evidence/issue-1623-installed-rpc.md) · [Feed smoke](https://github.com/lucas-albers-lz4/fwlive/actions/runs/49635567510/job/152888333441) |
| **snapshot** | ✓ matrix | — | Best effort only. No formal approval. |

The production target is armsr **24.10.8**. The project still supports
[23.05.5](supported-releases.md#2305x) after its end of life.
The [22.03.7](supported-releases.md#2203x-historical) and
[21.02.7](supported-releases.md#2102x-historical) lab notes are historical.

Supported images from 23.05 onward use **firewall4/nft** (issue #7).
The parser still classifies log lines with the `iptables` tag.
OpenWrt 21.02.x used iptables LOG as its primary source. The lab approved
that configuration on [21.02.7 x86](supported-releases.md#2102x-historical).
The project no longer supports it.

For build commands, refer to the [SDK build matrix](sdk-build-matrix.md).

---

## Functional

### Log data and polling

- On the first visit, Live View shows the table without configuration. The router supplies the empty state and **Help** without paths to the build host.
- Live View adjusts the poll interval to 1, 2 or 5 seconds. Refer to the [architecture](developer/architecture.md#design-choices).
- New firewall events appear without a page reload. Only firewall events from `log.read` appear (stage 1).
- The normalized fields include the Unix `timestamp`, the `action` enumeration, `interface_in`, `interface_out`, `flags` and `length` (stage 2).
- **Pause** stops table updates while polling continues. **Resume** updates the table (stage 4b, A2 strip, #77).
- **Limit** sets the maximum number of buffered and visible rows from 25 to 2000. The browser saves this setting. The default is 100 (stage 4b). On a router with limited resources, the display can have a lower limit of 250 rows.
- The flood banner appears only at high event rates. The token bucket counts only new events in each poll.

### Filters and rule labels

- Filters for action, interface, protocol, source, destination and ports apply immediately.
- **Quick search** searches all normalized fields.
- The URL hash keeps the active filters after a page reload.
- The `!` prefix excludes exact or partial matches. The **Action** menu includes **not pass** and **not drop** (stage 5.6).
- Live View uses `ubus fwlive rules` to find UCI and fw4 rule names (stage 3.4b). If no name is available for `fwlive-ping`, the table shows **fwlive ping**.

### Table views

- The default **Simple** view shows Action, compact Time, Interface, Flow, Proto and Rule. These columns fit a typical laptop screen without horizontal scrolling.
- In **Simple** view, a click on a row shows the full netfilter message. A second click hides it. Filter links do not expand or collapse a row.
- **Detail** shows a table with 14 columns, including Message, Flags, Len and Dir.
- The browser saves the selected view in `localStorage`. The URL hash `view=detailed` restores the detailed view.

---

## Performance

- On the development host, the parser target is at least 100,000 rows per second.
- The browser renders approximately 250 new events per second before the flood banner appears. At one packet per second, the banner must stay hidden.
- The history in memory contains a maximum of 2000 rows.
- A typical update finishes within the [active poll interval](developer/architecture.md#design-choices).

---

## Environment

Use the [development environment guide](developer/environment.md) for setup
on **Linux x86_64**. To enable the firewall `log` option, refer to
[firewall logging](fwlive-nft-logging.md).

For the recommended QEMU lab, select the command group for your target.

```sh
# 24.10 fast path (x86 KVM)
RELEASE=24.10.8 ./scripts/download-openwrt-x86-64.sh
sudo OWRT_IMG=lab/images/openwrt-x86-64-24.10.8.img ./scripts/qemu-lab-prepare-image.sh
OWRT_RELEASE=24.10.8 ./scripts/run-openwrt-x86-qemu.sh

# Production-shaped (armsr, TCG — allow slow boot)
RELEASE=24.10.8 ./scripts/download-openwrt-armsr-armv8.sh
sudo OWRT_IMG=lab/images/openwrt-armsr-armv8-24.10.8.img ./scripts/qemu-lab-prepare-image.sh
OWRT_RELEASE=24.10.8 ./scripts/run-openwrt-armsr-armv8-qemu.sh
```

---

## Validation commands (no browser)

```sh
./scripts/fwlive-test.sh
node core/fwlive-log.js stats < tests/fixtures/logread-mixed.json
node core/fwlive-log.js filter < tests/fixtures/logread-mixed.json
./scripts/fwlive-ubus-read.sh --stats    # live guest over SSH
./scripts/fwlive-rules-ubus.sh           # rule hint → label map (stage 3.4b)
./scripts/qemu-smoke-fwlive.sh           # SSH + ubus + LuCI static + optional ping log
```

---

## LuCI smoke (feature completion)

```sh
./scripts/qemu-install-fwlive.sh
./scripts/fwlive-nft-ping-log.sh add --ssh
ssh -p 2222 root@127.0.0.1 'ping 127.0.0.1'   # 1 pkt/s baseline
# http://localhost:8080/cgi-bin/luci/admin/status/fwlive
```

| Check | Pass |
| ----- | ---- |
| The **Rule** column shows the UCI name if available. Otherwise, it shows **fwlive ping**. | ✓ |
| The **not pass** action hides green pass rows. | ✓ |
| The source filter **!127.0.0.1** excludes loopback pings. | ✓ |
| With **Limit** at 250 and one packet per second, the flood banner stays hidden. | ✓ |
| With `ping -A 127.0.0.1`, the flood banner appears and the UI stays responsive. | ✓ |
| After you click **Pause**, the event count increases by approximately one per second at the shortest poll interval. | ✓ |
| The headless test (`qemu-smoke-fwlive.sh`) passes on 23.05.5 x86. | ✓ |
| The browser loads the LuCI page on armsr 24.10.8. | ✓ |

The QEMU tests used **x86_64 24.10** (KVM) and **armsr 24.10.8** (TCG).
The **23.05.5** test used x86 and the same `_all` IPK. The results for
**21.02.7** and **22.03.7** are historical.

### Installed package evidence

The [package report for issue #389](evidence/issue-389-2026-09-20.md)
documents restoration after `opkg remove` or `apk del` in QEMU. It also
documents preservation of the configuration for the same version.
These checks use `opkg install` on an up-to-date package and
`apk add --force-reinstall`. The host tests for issue #405 cover the
actions in the packaged `prerm` script.

The [session report for issue #392](evidence/issue-392-2026-09-20.md)
documents ACL enforcement for authenticated sessions with installed
packages. The host tests compare ACL methods separately. Direct `ubus`
calls as root cannot show that LuCI and uhttpd enforce session permissions.

---

## Stage 6 — Inspect & enrichment (done)

| Item | Status |
|------|--------|
| **Show hostnames** toolbar checkbox (default off) | **done** — `ubus fwlive resolve`, IP in tooltip when resolved |
| Rule overlay | backlog |
| Row detail drawer | backlog |

## Stage 7 — Transport (done)

| Item | Status |
|------|--------|
| **`ubus fwlive poll`** — server-side firewall-only filter | **done** |
| Digest + incremental fetch, SSE | backlog |

---

Refer to the [roadmap](ROADMAP.md) for the stage plan.
