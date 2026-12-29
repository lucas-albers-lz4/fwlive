# Maintaining Firewall Live View

Start with the deployment you need to change. The repository supports different package layouts.

| Deployment | Where to start |
| --- | --- |
| Public feed | [Feed RPC paths](docs/developer/ucode-rpc-validation.md#shipped-routes). OpenWrt 25.12 can use the optional runtime. Earlier supported releases use shell. |
| Submitted LuCI app and required library | [Request path](docs/developer/architecture.md#submitted-luci-pair) and [package preparation](docs/developer/upstream-openwrt.md#prep-in-this-repo) |
| Earlier app-only export and shell control | [Comparison builds](docs/developer/upstream-openwrt.md#private-native-package-experiment). Use these for historical comparisons. |

## Run a local check

Use [frontend setup](docs/developer/build-and-test.md#frontend-setup) for a first browser change.
Use the [command table](docs/developer/build-and-test.md#select-a-check) for other changes.

## Find the source

Follow the links to the source directories. Similar filenames occur in several layouts.

| Change | Source | First check |
| --- | --- | --- |
| Browser startup, filters and RPC results | [View](openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/view/status/fwlive.js) | `npm run test:view` |
| Rows, links and controls | [Browser modules](openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/) · `table.js`, `links.js`, `chips.js`, `logging.js` | `npm run test:frontend` · [Browser test limits](docs/developer/build-and-test.md#renderer-tests-do-not-render) |
| Cadence, buffering and rendering | Same directory · `poll-coordinator.js`, `buffer.js`, `render-policy.js`, `render-scheduler.js` | `npm run test:ui-unit` · [Test approach](docs/developer/test-approach.md) |
| Styles | [fwlive.css](openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/fwlive.css) | [CSS generation](docs/developer/build-and-test.md#live-view-css-fwlivecss--cssjs) |
| Event classification | [Core parser](core/fwlive-log.js) and [LuCI mirror](openwrt-feed/luci-app-fwlive/htdocs/luci-static/resources/fwlive/log.js) | [Parser synchronization](docs/developer/contributing.md#parser-sync--codegen) |
| Submitted RPC launcher, discovery, admission and poll access | [C1 inputs](experiments/ucode-rpcd/c1/) · `fwlive`, `entry.uc`, `admission.uc`, `policy.uc` | [Native contracts](docs/developer/build-and-test.md#required-native-host-contracts) |
| Submitted method dispatch and removal fallback | [Native app](native/luci-app-fwlive/root/usr/libexec/) · `fwlive-poll/dispatcher.uc`, `fwlive-logging.sh` | Native contracts |
| Shared WAN transaction and state | [Shared modules](openwrt-feed/luci-app-fwlive/current/wan/) · `direct.uc`, `lifecycle.uc`, `state.uc` | Native contracts |
| Submitted WAN policy and worker replies | [Native WAN modules](native/luci-app-fwlive/root/usr/libexec/fwlive-wan-native/) · `wan-policy.uc`, `owner-pipe.uc` | Native contracts |
| Guard, bounded readers and poll worker | [Runtime](openwrt-feed/fwlive-poll-runtime/) · `src/` and `files/` | Native contracts |
| Permissions | [ACL](openwrt-feed/luci-app-fwlive/root/usr/share/rpcd/acl.d/luci-app-fwlive.json) | [Limited accounts](docs/developer/build-and-test.md#limited-account-browser-checks) |

## Before changing a component

- Check the [security invariants](docs/developer/security-model.md#invariants) for untrusted text and authorization.
- For WAN changes, trace [backup and recovery behavior](docs/developer/architecture.md#wan-logging-and-baseline-lifecycle) and [native ownership](native/README.md).
- Before a LuCI update, [check for independent edits](docs/developer/upstream-openwrt.md#check-for-independent-luci-edits).
- Find [build and test commands](docs/developer/build-and-test.md), [contribution procedures](docs/developer/contributing.md) and [review requirements](docs/developer/pr-cycle.md).

The [maintenance plan](docs/developer/maintainability.md) tracks handoff work.
The [developer index](docs/developer/README.md) links to detailed design and validation records.
