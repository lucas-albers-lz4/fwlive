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

## Screenshots

Captured in LuCI on an OpenWrt 24.10.8 lab guest with Firewall Live View v0.1.75.

| First visit with logging off | After you click **Enable logging** |
|------------------------------|------------------------------------|
| ![First visit showing WAN logging off and the consent panel](assets/fwlive-empty-logging-off.png) | ![WAN logging on with a green confirmation notice](assets/fwlive-after-enable.png) |

| Simple (default) | Detail |
|------------------|--------|
| ![Desktop Simple view with the title, Help button, controls, and lab events](assets/fwlive-simple-view.png) | ![Desktop Detail view showing packet fields and raw messages](assets/fwlive-main-view.png) |

| Filters | Expanded message in Simple view |
|---------|---------------------------------|
| ![More filters open with the active ICMP filter chip](assets/fwlive-filters.png) | ![Simple view showing a raw log message beneath its event row](assets/fwlive-expanded-message.png) |

### Phone layout

![Phone view showing Help beside the title, the summary, filters and compact ICMP event rows](assets/fwlive-phone.png)

For instructions, see [First visit](using-the-ui.md#first-visit).
To update the screenshots, see [Capture screenshots](assets/capture-screenshots.md).

---

## Developer?

For builds, tests, and contributions, see the [developer documentation](../developer/README.md).
