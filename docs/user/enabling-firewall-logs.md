# Enabling firewall logs

Firewall Live View reads firewall messages from the OpenWrt system log (`logd`).
It does not read packets directly from the firewall.
On supported OpenWrt releases from 23.05, firewall4 (fw4) uses nftables.
The app also recognizes log lines with the `iptables` tag.
The project does not support OpenWrt **21.02** or **22.03**.

**The table is usually empty after installation.** The default OpenWrt configuration logs very little traffic.

---

## Quick start after install

Select one of the two methods below.
WAN zone logging shows incoming packets that the firewall drops or rejects.
If you have no incoming traffic, use the optional ping test.

**Rate limits for both methods**

If your version of fw4 supports `log_limit`, it uses the rate limit that you set on the WAN zone.
The version of fw4 in OpenWrt 23.05.5 ignores this option.
On other builds, a value in UCI alone does not show that fw4 applies the limit.
The kernel and `logd` can also limit the total log volume.

### Option A — LuCI button (recommended)

1. Open **Status → Firewall Live View**.
2. If logging is off, read **Before you enable logging**.
3. Click **Enable logging** in the panel or on the watch strip.
4. Wait for the firewall to drop or reject incoming WAN traffic.

The button changes the WAN zone setting in **Network → Firewall**.
It does not add rules to accept or block traffic.
To disable logging, click **WAN logging on** on the watch strip.

For screenshots, see [Using the UI → First visit](using-the-ui.md#first-visit).

### Option B — shell (SSH or System → Terminal)

#### 1. Enable WAN zone logging (rejected / dropped inbound)

These commands use `logging_status` to find the WAN zone.
They set the entire `log` value to `1`. The LuCI button preserves the other bits.
To keep the other bits, use the LuCI button.

Run these commands in the router shell.

```sh
WAN=$(ubus call fwlive logging_status 2>/dev/null \
  | jsonfilter -e '$.wan_zone' 2>/dev/null || true)
if [ -z "$WAN" ]; then
  echo "No supported WAN zone found; inspect /etc/config/firewall" >&2
  exit 1
fi
uci set "firewall.${WAN}.log=1"
uci commit firewall
/etc/init.d/firewall reload
echo "Enabled zone logging on firewall.${WAN}"
```

To delete the `log` option, run these commands in the same shell.
The commands use the `WAN` variable from the previous step.

```sh
uci delete "firewall.${WAN}.log"
uci commit firewall
/etc/init.d/firewall reload
```

#### 2. Optional — confirm the UI with a ping

**Caution** — Remove the temporary rule after the test.
The rule accepts IPv4 ICMP echo requests to the router without an interface restriction.

Run these commands to add the rule and test the log.
The prefix `fwlive-ping` contains no verdict word. Thus, **Action** stays **unknown**.

```sh
nft insert rule inet fw4 input ip protocol icmp icmp type echo-request \
  log prefix "fwlive-ping " accept
ping -c 3 127.0.0.1
logread | grep fwlive-ping
```

1. In the output of the first command below, find the handle of the test rule.
2. In the second command, replace `<handle>` with that number.
3. Run the second command to remove the rule.

```sh
nft -a list chain inet fw4 input | grep fwlive-ping
nft delete rule inet fw4 input handle <handle>
```

Do not use `:` in the `log prefix` value in the shell.
See [Prefix pitfalls](../fwlive-nft-logging.md#quick-test-on-a-running-guest-tcp).

## Verify before blaming the UI

Look for firewall messages in the system log.

```sh
logread | grep -E 'SRC=|DST=|PROTO=' | tail
```

If the command shows no firewall messages, examine the logging configuration on the router first.

If the command shows firewall messages but the table is empty, do these checks.

1. Make sure that the router has the `luci-app-fwlive` package.
2. Make sure that your LuCI session has read access to Firewall Live View.
3. Make sure that the same session has separate permission to read the system log.

---

## Beyond WAN drops

WAN zone logging shows only packets that the firewall drops or rejects in the WAN zone.
To log the traffic in this table, use UCI or temporary nftables rules.

| Traffic | Additional logging |
|---------|--------------------|
| Packets that the firewall accepts from LAN to WAN | Add `log` to the applicable rule or a temporary rule in the `forward` chain. |
| Packets that the firewall rejects on a guest network or VLAN | Set `option log '1'` on that zone. |
| Packets that match a specific rule | Set `option log '1'` on that `@rule`. |

### Guest zone drops

Replace `@zone[N]` with the section for the guest zone.

```sh
# Replace @zone[N] — uci show firewall | grep name=
uci set firewall.@zone[N].log='1'
uci commit firewall
/etc/init.d/firewall reload
```

### Rule-level logging (specific policies)

Replace `@rule[N]` with the section for the applicable rule.

```sh
# Adjust @rule[N] — uci show firewall | grep name=
uci set firewall.@rule[N].log='1'
uci commit firewall
/etc/init.d/firewall reload
```

The example below shows a rule in `/etc/config/firewall` that logs TCP traffic to port 443.

```text
config rule
        option name 'my-forward'
        option src 'lan'
        option dest 'wan'
        option proto 'tcp'
        option dest_port '443'
        option target 'ACCEPT'
        option log '1'
```

If the log prefix has no verdict word (`ACCEPT`, `DROP`, or `REJECT`), **Action** stays **unknown**.
The **Rule** column can show the UCI target after the rule name for information only.
The **Action → drop** filter and **Top drops** exclude rows with **unknown** actions.
Zone logging still identifies drops from prefixes such as `drop wan in:`.

### Temporary — observe forwarded traffic

Run this command to log a sample of forwarded packets.

```sh
nft insert rule inet fw4 forward limit rate 30/minute log prefix "fwlive-fwd "
```

1. In the output of the first command below, find the handle of the temporary rule.
2. In the second command, replace `<handle>` with that number.
3. Run the second command to remove the rule.

```sh
nft -a list chain inet fw4 forward | grep fwlive-fwd
nft delete rule inet fw4 forward handle <handle>
```

For kernel modules, Docker limitations, and custom chains, see [fwlive-nft-logging.md](../fwlive-nft-logging.md).

---

## See also

- **[fwlive-nft-logging.md](../fwlive-nft-logging.md)** — kernel `nf_log` modules, Docker limitations, custom chains, and prefixes
- **[fwlive-iptables-logging.md](../fwlive-iptables-logging.md)** — log lines with the `iptables` tag and information about older fw3 releases
- **[Using the UI](using-the-ui.md)** — the empty table and controls on the watch strip
