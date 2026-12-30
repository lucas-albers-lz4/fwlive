# Using the UI

Open **Status → Firewall Live View** in LuCI.
For instructions on the router, open **Help** beside the page title.

For live polling, your LuCI session must have read access to Firewall Live View.
The same session must have separate permission to read the system log.
Administrators already have both permissions. For a delegated user, grant each permission separately.
To change WAN logging, you must have write access to Firewall Live View.

## First visit

### 1. WAN logging is set to off

![First visit showing WAN logging off and the consent panel](assets/fwlive-empty-logging-off.png)

The default OpenWrt configuration logs very little traffic.
**WAN logging is set to off** describes the saved WAN zone setting.
If a firewall reload failed or was interrupted, the running firewall may still log packets.
Check the firewall reload result before relying on the saved setting.

To change the setting or leave it as it is, choose one of these options.

- To log packets that the WAN zone drops or rejects, read **Before you enable logging**.
  Then click **Enable logging** in the panel or on the watch strip.
- To keep the current settings, click **Not now**.
- To configure zones manually, open **Network → Firewall**.

The page changes the firewall only when you click **Enable logging**.

### 2. After you enable

![WAN logging on with a green confirmation notice](assets/fwlive-after-enable.png)

A green notice confirms that WAN logging is on.
The watch strip shows **WAN logging on** and the rate limit setting.
To disable logging, click **WAN logging on**.

The table shows incoming WAN packets that the firewall drops or rejects.
This setting does not log normal traffic from the LAN to the internet.
If the WAN has no such events, the table can stay empty.
To generate a test event, use the [ping test](enabling-firewall-logs.md#2-optional--confirm-the-ui-with-a-ping).

## Simple view (default)

![Desktop Simple view with the title, Help button, controls, and lab events](assets/fwlive-simple-view.png)

| Area | Contents |
|------|----------|
| Title row | **Firewall Live View**, the version, **Help**, and the **Watching** status with event counts |
| Watch strip | **Pause** or **Resume**, **Clear**, the WAN logging control, and **Simple** or **Detail** |
| Display options | **Limit**, **Row tint**, **Palette**, and **Show hostnames** |
| Filter row | **Quick search**, **Action**, **Protocol**, and **More filters** |

| Column | Meaning |
|--------|---------|
| **Action** | The color identifies the action, for example **pass**, **drop**, or **reject**. If the log line has no verdict word, the action is **unknown**. |
| **Time** | Time in `HH:MM:SS` format for events today |
| **Interface** | The **IN** interface if available. Otherwise, the **OUT** interface. |
| **Flow** | `source:port → destination:port`. Click an address or a port to filter the table. |
| **Proto** | Protocol, for example TCP, UDP, or ICMP |
| **Rule** | The fw4 or UCI rule name, if available. The column can also show the UCI target for information only. |

![Simple view showing a raw log message beneath its event row](assets/fwlive-expanded-message.png)

1. To see the full log line, click **Show full message** (▸) in the **Action** cell.
   You can also click a part of the row without a filter link, such as **Time**.
   The page shows the message below the row.
2. To close the message, click **Hide full message** or the same part of the row again.

### Simple filters

The filter row always shows **Quick search**, **Action**, and **Protocol**.
Select a protocol from the menu. For other protocols, type the value in the adjacent field.
To exclude a value, put `!` before it.
For interfaces, addresses, and ports, open **More filters**.

![More filters open with the active ICMP filter chip](assets/fwlive-filters.png)

Each active filter has a label (a filter chip) below the search bar.

- To change between inclusion and exclusion, click **≠** on the chip.
- To remove one filter, click **×** on its chip.
- To remove all filters, click **Clear all**.

### On a phone

The controls wrap onto more lines on narrow screens. **Help** stays in the
title area. In **Simple** view, use **More filters** to open the extra fields.
If the summary is visible, click **Show rows** to display the events.

See the [phone screenshot](README.md#phone-layout).

## Detailed view

Click **Detail** on the watch strip.
The page highlights the active view. To select the default view, click **Simple**.

![Desktop Detail view showing packet fields and raw messages](assets/fwlive-main-view.png)

**Detail** uses the full browser width. **Simple** uses the usual LuCI column width.
To see more data in each row, increase the window width.

The **Detail** view shows all 14 fields in each row.

- **Time**, **Action**, **Rule**
- **IN**, **OUT**, **Dir**, **Proto**
- **Source**, **SPort**, **Destination**, **DPort**
- **Flags**, **Len**, **Message**

Use **Detail** to examine packet flags, length, and direction.
The **Message** column shows the raw `KEY=value` data without a separate button.
Click **Wrap** or **One line** next to the view controls to change the message layout.

## Shared controls

| Control | Effect |
|---------|--------|
| **Pause** and **Resume** | **Pause** holds the current rows on the screen. Polling continues while the page is visible. **Resume** shows live updates again. |
| **Clear** | The app hides the current events for this session. The table still shows new events. The tab stays in row mode until you reload it. |
| **Enable logging** | This button enables WAN zone logging in **Network → Firewall**. It does not add rules to accept or block traffic. |
| **WAN logging on** | This control shows the WAN zone `log_limit` value or **no WAN rate limit configured**. Click the control to disable logging. |
| **Simple** and **Detail** | The browser saves the selected view in `localStorage`. |
| **Wrap** and **One line** | These controls change the message layout in **Detail** only. |
| **Limit** | The browser saves the maximum number of rows to keep (25 to 2000, default 100). Some routers limit the display to 250 rows. |
| **Row tint** and **Palette** | Use the checkbox to enable row colors. Select a palette for the colors. |
| **Fetch budget** | In **Detail**, **Auto** requests extra log lines to fill the table. **Manual** lets you set the maximum. Both modes keep the server limits and adaptive polling. |
| **Maximum raw lines** | In **Detail**, select **Manual** to set the maximum number of log lines per request. The options are 25, 50, 100, 250, 500, 1000, and 2000. The number of firewall rows can be smaller. |
| **Show hostnames** | This option is off by default. When active, it replaces IP addresses with available hostnames in **Flow** and the address columns. Move the pointer over a name to see the IP address. Click the name to filter by IP address. |
| **Quick search** | The search includes all normalized fields, the displayed rule name, and the UCI target. |

While the table is paused, **Manual** uses the selected maximum. **Auto** requests 2000 raw log lines.

**WAN logging limits**

Only versions of fw4 that support `log_limit` can apply the WAN zone limit.
The version in OpenWrt 23.05.5 ignores this setting.
On other builds, the displayed value alone does not show that fw4 applies the limit.
The kernel and `logd` can also limit the total log volume.

**Simultaneous changes to WAN logging**

If several administrators change logging, fwlive uses an exclusive file lock (`flock`) for one change at a time.
Under the lock, fwlive reads the WAN state again before it commits each change.
It releases the lock before the firewall reload.

If the lock is busy, fwlive tries again once per second for five seconds.
System scheduling can add a delay. If the lock stays busy, fwlive reports a lock error.

## Performance on small devices

On a router with limited resources or an older client, set **Limit** to 250 rows or less.
If the router reports limited resources, the browser shows a maximum of 250 rows.
A higher **Limit** can still keep more rows in memory for filters.
Other devices can display more rows.

When you open another browser tab, polling stops.
When you select the Firewall Live View tab again, the page polls once immediately.
Then it continues at the usual interval.
If the router or browser is busy, keep **Show hostnames** off to prevent extra reverse DNS requests.

**Summary mode**

With adaptive polling, a live poll that takes more than 1.5 seconds can cause the page to enter **Summary mode**.
The summary replaces the table to decrease the work for the browser.
It shows counts for the current sample before table filters and display limits.
Polling continues. Your filters still apply to the rows.

After three consecutive polls of less than 300 ms each, the table returns automatically.
To see the table sooner, click **Show rows**.
To see only the summary again, click **Hide rows**.

**Status messages**

The **Watching** status line shows conditions that affect the display.
For additional diagnostic messages and counts, add `#diag=1` to the page URL.
This setting applies only to the URL fragment. The browser does not save it as a preference.

| Status line | Meaning |
|---|---|
| **table refresh throttled** | The browser updates the table less frequently because events arrive too quickly. The buffer still receives events. |
| **display limited to 250 rows** | The device limits the display to 250 rows. A larger **Limit** still lets the buffer keep more rows. |
| **scroll frozen — scroll to top to follow live** | The table no longer follows new rows. Scroll to the top to follow them again. |
| **buffer filling**, **buffer full**, or **loading buffer** | The table shows a fixed set of rows during a pause. The buffer receives events or has reached its limit. |
| **Connection lost — retrying…** | The router did not reply. |
| **The router could not read the firewall log — retrying…** | The router returned an error. |
| **Installation is incomplete. Reinstall luci-app-fwlive.** | A necessary package file is missing. Another poll cannot correct this error. |

If a successful poll returns no firewall entries, the browser can still show rows from the buffer.
After at least 15 seconds without a new batch of entries, the status line can show this message.

> Firewall log has no current entries; showing rows last received %s ago.

The page replaces `%s` with the elapsed time in whole seconds, minutes, hours, or days.
It uses the largest applicable unit and discards fractions.
New rows reset the time. A poll error takes priority over this message.

The router has limited space in its log buffer.
It can discard older events before fwlive reads them.
fwlive cannot recover these events. It does not change packet forwarding.

If you see the high traffic rate banner, decrease **Limit**.
Keep **Show hostnames** off to reduce the number of requests.

## Filtering

Click a link in a row to filter by action, IP address, protocol, interface, or flow endpoint.
In **Simple**, a click on **Time** opens the message.
In **Detail**, the message is already in the row and a click on **Time** does not expand it.

Use the [filter chips](#simple-filters) to change or remove active filters.
For a text filter, `!` before the value has the same effect as **≠** on a chip.

The source and destination IP filters match any part of an address.
They ignore letter case. Thus, uppercase IPv6 digits also match lowercase digits in the log.
To exclude addresses that contain a string, put `!` before that string.

The URL fragment (the part after `#`) stores the filters, row limit, and view (`view=detailed` for **Detail**).
In **Manual** mode, it also stores `poll=manual` and `maxraw=` for the maximum number of raw lines.
To share these settings, copy the URL from the browser.
The `diag=1` flag controls diagnostics only.

### Filter tips

| Goal | Procedure |
|------|-----------|
| Show only drops | Select **drop** in **Action**. |
| Hide passes | Click **pass** in the table. Then click **≠** on the chip for **pass**. |
| Find a client | Click the source in **Flow** or enter the address in **More filters → Source IP**. The value `10.0.0.1` also matches `10.0.0.10`. |
| Find ICMP traffic | After you [enable ping logging](enabling-firewall-logs.md), select **ICMP** in **Protocol**. |

## Rule column

When fw4 logs a prefix, the **Rule** column shows a label.
For example, the prefix can be `fwlive-ping` followed by a space.

- To filter by the rule, click the rule name.
- To open the firewall configuration, press Ctrl while you click the name (Cmd on macOS).

If a prefix from `option log '1'` or `nft log` has no verdict word, **Action** stays **unknown**.
The column can show the UCI target after the rule name for information only.
You cannot click this suffix to filter by action.
It does not change **Action**, the **Action** filter, or **Top drops**.

If you see **Some rule names may be missing** near the title, open **Details**.
The panel shows the cause and diagnostic code.
Some rows can use names from log prefixes. A search for the configured rule name can miss these rows.

The lookup does not change firewall rules. The live counter and pause status stay available.
If a refresh fails, the page keeps the previous names when available.

## Empty table

After installation, an empty table is normal if logging is off. See [First visit](#first-visit).
**Enable logging** sets bit 0 (the filter-log bit) of the WAN zone `log` option.
It keeps the other bits, as in **Network → Firewall**.

If logging is on but the table is empty, wait for incoming WAN traffic.
To test the display, use the [optional ping test](enabling-firewall-logs.md#2-optional--confirm-the-ui-with-a-ping).
For other traffic, see [Enabling firewall logs](enabling-firewall-logs.md).

## High traffic rate

At rates above approximately 250 new events per second, the browser can show a banner and skip some display updates.
The browser updates the table periodically, even if one batch exceeds the limit for a full second.

With `#diag=1` in the URL, a gray banner can show three counts.

- The maximum number of raw log lines that the browser requested
- The limit that the server applied to a successful request
- The number of firewall messages that the server returned

By default, both views hide this banner.
A small result alone does not show that the server reduced the limit.
Filters, few log entries, duplicate removal, and limited log storage can also decrease the count.

During a pause in **Manual** mode, the status line can show **buffer filling**.
The page shows this message when successive full or larger samples still add rows.
The message clears after a short read, an unchanged sample, an error, or a click on **Resume**.

## Related reading

- [Overview](overview.md)
- [Enabling firewall logs](enabling-firewall-logs.md)
