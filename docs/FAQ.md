# Frequently Asked Questions

## Installation & Setup

### The table is empty after install — what is wrong?

An empty table is normal if the firewall does not log traffic.
The default OpenWrt configuration logs very little traffic.
See [First visit](user/using-the-ui.md#first-visit) and the [quick start for firewall logging](user/enabling-firewall-logs.md#quick-start-after-install).

### Can I install without the binary feed?

Yes. Download the `.ipk` or `.apk` file for your OpenWrt release from [GitHub Releases](https://github.com/lucas-albers-lz4/fwlive/releases).
Follow the [manual installation instructions](user/installation.md#2-github-release-manual-download).

### Which OpenWrt version should I use?

For a new installation, use OpenWrt **24.10** or later.
The app also works with firewall4 and nftables on **23.05**, but that release has reached its end of life.
The project does not support OpenWrt 21.02 or 22.03. See [Requirements](user/requirements.md).

### Does this work on any router?

The app package works on all router architectures for the [supported OpenWrt releases](supported-releases.md).
The 25.12 feed also supplies optional runtime APKs for `x86_64` and `aarch64_generic`.
With the correct runtime, all six RPC methods use ucode by default.

---

## Usage

### Why do I not see my LAN browsing traffic?

Zone logging shows only packets that the firewall rejects or drops in that zone.
To see traffic that the firewall accepts from LAN to WAN, add `log` to the applicable rules.
See [Beyond WAN drops](user/enabling-firewall-logs.md#beyond-wan-drops).

### How do I see only dropped packets?

Select **drop** in the **Action** filter or click a **drop** cell in the table.

To exclude passes but keep other actions, click a **pass** cell.
Then click **≠** on the filter chip for **pass**.

### How do I share my current view with someone?

Copy the URL from the address bar of the browser.
The URL fragment stores the active filters, row limit, and view.
In **Manual** mode, it also stores `poll=manual` and `maxraw=` for the maximum number of raw log lines.

### Why do some rows have no Rule column data?

The app uses a prefix or tag in the log line to identify the rule.
If `fwlive rules` finds the UCI or fw4 rule name, the column shows that name.
Otherwise, it shows a label from the prefix. A rule without `log prefix` can supply too little information for a label.

### Why can a logged reject or drop rule show Action unknown?

For a named rule, fw4 can put only the rule name in the log prefix.
If a prefix from `option log '1'` or `nft log` has no verdict word, **Action** stays **unknown**.
The **Action** filter and **Top drops** use the log line. They do not count these rows as drops.

If `fwlive rules` finds the UCI `target`, the **Rule** column can show it after the name for information only.
A zone prefix such as `drop wan in:` still gives the action **drop**.

### What does "Enable logging" on the page actually do?

The app uses `ubus` to set bit 0 (the filter-log bit) of the WAN zone `log` option.
It keeps the other bits and reloads the firewall.
The firewall then logs packets that it rejects or drops on the WAN.
The app does not add rules to accept or block traffic. It does not enable logging for normal LAN traffic.

To disable logging, click **WAN logging on** on the watch strip.

---

## Troubleshooting

### Why does the page warn about a legacy iptables table?

The warning means that the live view can be incomplete. You can still use **Enable logging**.
In the `rpcd` network namespace, `/proc/net/ip_tables_names` or `/proc/net/ip6_tables_names` listed a table name.

A `kmod-ipt-*` module can register the name of an empty built-in table.
Even the read-only command `iptables-legacy -L` can register a name.
The name can stay in the file, so the warning can continue after the original condition ends.

The app uses firewall4 and nftables to find rule names. It also works with `iptables-nft`.

### The UI stays empty but I see firewall lines in `logread`

1. Make sure that the router has the `luci-app-fwlive` and `luci-base` packages.
2. Make sure that your LuCI session has read access to Firewall Live View.
3. Make sure that the same session has separate permission to read the system log.
4. Look for **Status → Firewall Live View** in the menu.
5. In an SSH session on the router, look for firewall messages in the log.

```sh
logread | grep -E 'SRC=|DST=|PROTO=' | tail
```

If the output has no firewall messages, correct the firewall logging configuration first.

To test polling from a local copy of the fwlive repository, use the helper below.
It uses a temporary session with the necessary permissions.

1. Replace the example address and SSH port with the values for your router.
2. Run the command from the root of the repository.

```sh
OPENWRT_HOST=192.168.1.1 OPENWRT_SSH_PORT=22 ./scripts/fwlive-ubus-read.sh --lines 20
```

### My `nft log` rule matches (counter increases) but `logread` stays empty

Docker and minimal images often lack kernel logging modules.
Examine the IPv4 logging backend.

```sh
cat /proc/sys/net/netfilter/nf_log/2    # should be nf_log_ipv4, not NONE/none
```

An empty value or `NONE` in any letter case means that IPv4 has no kernel logging backend.
Install the modules with the package manager for your OpenWrt release.

**OpenWrt 23.05 and 24.10 (`opkg`)**

```sh
opkg update && opkg install kmod-nf-log kmod-nf-log6
```

**OpenWrt 25.12 (`apk`)**

```sh
apk update && apk add kmod-nf-log kmod-nf-log6
```

fwlive checks IPv6 separately in `/proc/net/if_inet6`.

- If the file is missing or empty, the IPv6 stack is absent. The kernel can omit IPv6 or use `ipv6.disable=1`.
  This condition does not prevent WAN logging.
- If the file contains any data, even the loopback address `::1`, install `kmod-nf-log6`.
  With `CONFIG_IPV6` on, a standard OpenWrt router usually has `lo ::1` even if the WAN uses only IPv4.

See [Rule matches but `logread` stays empty](fwlive-nft-logging.md#rule-matches-but-logread-stays-empty).

### Docker rootfs experiment: `nft log` does not work

Docker containers use the **host kernel**.
Counters and rules that accept or drop packets can work even if the kernel modules do not match.
In that case, `logread` often receives no messages from `nft log`.

To test the display, write a test message to the log.

```sh
logger -t kernel -p kern.info "fwlive-test IN=br-lan SRC=172.17.0.1 DST=172.17.0.2 PROTO=ICMP ACCEPT"
```

To test `nft log` itself, use QEMU with the armsr target or a router.

### "Premature end of file" when adding the opkg feed key

The GitHub secret `OPKG_FEED_SECRET_KEY` must contain the full usign secret key, including the line break.
If the comment and key are on one line, usign fails.

To keep the line break, store the output of `base64 -w0 opkg-secret.key` in the secret.
CI decodes the value automatically. See [Common mistakes](binary-feed.md#common-mistakes).

### The flood banner appears but traffic is quiet

The browser counts new events in each poll against a display limit.
After a short increase in traffic, for example a port scan, you can see the banner briefly.

1. If the banner stays on the page, find the firewall rule that generates the messages.
2. Set a rate limit with `log_limit` on supported zones or `limit rate` on nftables rules.

---

## Building & Contributing

### Can I build this on macOS or Windows?

**No.** The OpenWrt SDKs run only on `Linux-x86_64`.
Use **Linux x86_64** with GNU utilities and Bash 4 or later for `./scripts/fwlive-test.sh`, SDK builds, and QEMU labs.

You can edit JavaScript and documentation on macOS or Windows.
Run the host tests on Linux in a virtual machine, in CI, or on a remote host.
See [Environment](developer/environment.md).

### Do I need a full OpenWrt buildroot?

No. You can build the package with the [Docker SDK](developer/build-and-test.md#sdk-builds) or a [minimal SDK archive](minimal-build-sdk.md).
A full buildroot is necessary only for custom firmware images.

### I changed the parser — why is LuCI not showing my changes?

Package builds use the generated files in the repository. They do not run Node.js.
The generator checks the LuCI copy of the classifier specification. It does not update that copy.

1. Edit `CLASSIFY_SPEC` in `core/fwlive-log.js`.
2. Make the same changes in `openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/log.js`.
3. Run `./scripts/gen-all.sh` to regenerate the shell classifier and validate the LuCI copy.
4. Run `./scripts/fwlive-test.sh`.
5. Run `./scripts/qemu-install-fwlive.sh` to copy the files to the active QEMU guest.

### How do I run tests without a router or QEMU?

Run these commands on the Linux host.

```sh
./scripts/fwlive-test.sh
./scripts/validate-baseline.sh
```

The parser, schema, and filter tests use test data from the repository.
