# Documentation

Select the guide for your task.

## [User guide](user/README.md)

Use this guide for installation and operation of **Firewall Live View** on an OpenWrt router.

- [What it does](user/overview.md)
- [Install](user/installation.md)
- [Using the UI](user/using-the-ui.md) — includes screenshots
- [Enable firewall logs](user/enabling-firewall-logs.md)

## [Developer guide](developer/README.md)

Use this guide for package builds, tests and changes to the source code.

- [Environment](developer/environment.md)
- [Architecture](developer/architecture.md)
- [Build & test](developer/build-and-test.md)
- [QEMU lab](developer/qemu-lab.md)
- [Contributing](developer/contributing.md)
- [Security model](developer/security-model.md)

---

## Reference (deep dives)

### User

| Document | Topic |
|----------|-------|
| [binary-feed.md](binary-feed.md) | Installation from a signed opkg or apk feed |
| [supported-releases.md](supported-releases.md) | Supported releases and lab notes for each release |
| [FAQ.md](FAQ.md) | Common questions |

### Build & validate

| Document | Topic |
|----------|-------|
| [fwlive-acceptance.md](fwlive-acceptance.md) | Sign-off criteria |
| [fwlive-ui-design-target.md](fwlive-ui-design-target.md) | UI module map |
| [ROADMAP.md](ROADMAP.md) | Milestones and remaining work |
| [openwrt-fwlive-schema.md](openwrt-fwlive-schema.md) | Normalized log schema |
| [fwlive-nft-logging.md](fwlive-nft-logging.md) | nft/fw4 logging reference |
| [sdk-build-matrix.md](sdk-build-matrix.md) | SDK versions and targets |
| [validation-matrix.md](validation-matrix.md) | QEMU validation scripts |
| [opnsense-liveview-parity.md](opnsense-liveview-parity.md) | Parity matrix |

### Security & release

| Document | Topic |
|----------|-------|
| [developer/security-model.md](developer/security-model.md) | Trust boundaries, security invariants, audit procedure |
| [github-publish-checklist.md](github-publish-checklist.md) | Pre-publish checks |
| [CHANGELOG.md](../CHANGELOG.md) | Release history |

The [development environment guide](developer/environment.md) replaces `docs/dev-environment.md`.
