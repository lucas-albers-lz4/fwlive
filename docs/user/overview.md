# What is Firewall Live View?

**Firewall Live View** is a LuCI page for OpenWrt.
It shows firewall log events in a table with the newest event first.
You can filter the table while it receives events.
OPNsense Live View was the design reference.

The app uses firewall4 (fw4) and nftables on supported OpenWrt releases from 23.05.
It also recognizes log lines with the `iptables` tag.
The project does not support OpenWrt **21.02** or **22.03**.

## The problem it solves

The OpenWrt system log contains messages from the firewall, the kernel, `dnsmasq`, and `procd`.
In an SSH session, you can use `logread | grep …` to find packets that the firewall dropped.
Older messages can scroll out of view. After each change to the filter, you must repeat the search.

Firewall Live View keeps firewall messages in one table.

- The page polls at [intervals of 1, 2, or 5 seconds](../developer/architecture.md#design-choices).
- Colors identify **pass**, **drop**, and other actions.
- You can search all fields, set individual filters, or click a value to filter by it.
- The **Rule** column shows rule names when fw4 or nftables supplies sufficient information.
- The URL fragment stores the filters so that you can bookmark or share a view.

## What it is not

The table shows only events in the log.
For full packet data, use `tcpdump`. For the active firewall rules, use `nft list ruleset`.

The LuCI app package (`_all`) works on all router architectures for each supported OpenWrt series.

## How data flows

```mermaid
flowchart LR
  A[nftables / fw4 rule with log] --> B[kernel log]
  B --> C[logd]
  C --> D["ubus fwlive poll"]
  D --> E[LuCI Firewall Live View]
  E --> F[Parse, filter, render table]
```

The `fwlive poll` method filters the results of `log.read`.
It sends only messages that match firewall log patterns to the browser.

The default OpenWrt configuration logs very little traffic.
To see packets that the WAN zone drops or rejects, click **Enable logging**.
This changes the same setting as **Network → Firewall**.
See [Enabling firewall logs](enabling-firewall-logs.md) and [First visit](using-the-ui.md#first-visit).

## When to use it

| Task | Procedure |
|------|-----------|
| Test a new port forward or WAN rule | Look for **pass** or **drop** in the **Action** column. |
| Test guest or Wi-Fi isolation | Filter by interface and source. |
| Investigate intermittent drops | Click **Pause**. Adjust the filters. Click **Resume**. |
| Keep logs for long-term storage or compliance | Use remote syslog or a dedicated logging system. |

## Next steps

1. Read the [requirements](requirements.md).
2. [Install the package](installation.md).
3. Open **Status → Firewall Live View**.
4. [Enable logging](enabling-firewall-logs.md#option-a--luci-button-recommended) in LuCI or use the shell procedure.
5. Read [Using the UI](using-the-ui.md).
