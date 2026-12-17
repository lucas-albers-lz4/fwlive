# User guide — Firewall Live View

Use this guide to install and use `luci-app-fwlive` on an OpenWrt router.

| Guide | Topics |
|-------|--------|
| [Overview](overview.md) | What the app does and when to use it |
| [Requirements](requirements.md) | Supported OpenWrt releases and dependencies |
| [Installation](installation.md) | The recommended binary feed and other installation methods |
| [Using the UI](using-the-ui.md) | First visit, **Simple** and **Detail** views, and **Help** |
| [Enabling firewall logs](enabling-firewall-logs.md) | First steps, zone logging, and rules to log other traffic |

After installation, open **Status → Firewall Live View** in LuCI.
The page address is `http://<router>/cgi-bin/luci/admin/status/fwlive`.

Firewall Live View shows firewall events from the system log.
The default OpenWrt configuration logs very little traffic.
To see packets that the WAN zone drops or rejects, click **Enable logging**.

---

## Screenshots (from QEMU lab)

| First visit with logging off | After you click **Enable logging** |
|------------------------------|------------------------------------|
| ![Empty table with logging off](assets/fwlive-empty-logging-off.png) | ![WAN logging on](assets/fwlive-after-enable.png) |

| Simple (default) | Detail |
|------------------|--------|
| ![Simple view](assets/fwlive-simple-view.png) | ![Detail view](assets/fwlive-main-view.png) |

| Filters | Expanded message in Simple view |
|---------|---------------------------------|
| ![Filters](assets/fwlive-filters.png) | ![Expanded row](assets/fwlive-expanded-message.png) |

For instructions, see [First visit](using-the-ui.md#first-visit).
To update the screenshots, see [Capture screenshots](assets/capture-screenshots.md).

---

## Developer?

For builds, tests, and contributions, see the [developer documentation](../developer/README.md).
