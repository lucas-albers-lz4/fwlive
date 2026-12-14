# Bound the stock log reply before JSON formatting

This disposable-guest candidate calls only the default ubus socket's
`log.read` with a decimal line count from 1 through 2,000 and
`stream: false`. It takes no source path or caller data. The app owner
would still authorize the stock session before invoking it. This experiment
does not change the legacy CGI or configured-file paths.

`read-log 50` accepts one data reply followed by a successful ubus status.
An empty `log` array or a short retained window is valid. Missing or
repeated data frames, invalid schema and size failures exit with
`UBUS_STATUS_NO_DATA` and empty stdout. Invoke failures keep their ubus
status. A successful reply matches the stock CLI's pretty JSON and final
newline. The source call has a five-second libubus wait. A six-second
process alarm also covers local connect, lookup, formatting and publication.
Output write failures exit nonzero. A caller that captures stdout must
discard any partial output on nonzero exit. The local budget does not
establish cancellation of work already dispatched to logd.

The callback checks the padded native size before formatting. Pinned
25.12.5 libubus has already received and allocated the outer message by
this point, and it applies its own 1 MiB outer blob limit. The lab's native
4 MiB check therefore adds no lower cutoff to stock 25.12.5. The separate
4 MiB output cap includes the final newline. The candidate validates the
single `log` array, the requested row limit and each row's five stock
fields. It computes the exact size of the pinned pretty output including
escaping and whitespace, then verifies the formatted size. Unknown or
duplicate fields, malformed attributes and out-of-budget JSON are rejected.
A future logd schema or formatter change needs a parity check. The stock
formatter uses a growing heap buffer, so the output cap is not a total
memory cap. This approach avoids an oversized JSON formatting allocation
after receipt. It does not bound logd's construction, ubusd's forwarding
or libubus's initial receive allocation.

[OpenWrt 25.12.5 target](https://downloads.openwrt.org/releases/25.12.5/targets/x86/64/) ·
[Stock logd fields](https://github.com/openwrt/ubox/blob/6f78fa496bf36c55864a41e353df7d13f04b1077/log/logd.c#L85-L162) ·
[Pinned libubus receive path](https://github.com/openwrt/ubus/blob/24864e7840b3a02a9ef76284a373f6b2f00b8a9b/libubus-io.c#L224-L307) ·
[Stock CLI formatter call](https://github.com/openwrt/ubus/blob/24864e7840b3a02a9ef76284a373f6b2f00b8a9b/cli.c#L86-L96) ·
[Stock JSON escaping](https://github.com/openwrt/libubox/blob/7dd127841e82eb1cfb61185da37dde7b9bd9ba6d/blobmsg_json.c#L160-L228)

## Build the lab executables

Download the two official source archives and verify their SHA-256 against
the tagged package Makefiles before extracting them. Extract both with
`--strip-components=1`. Use an empty dependency directory whose
`include/libubox` contains the libubox source and headers and whose
`ubus` contains the ubus source and headers.

| Source archive | SHA-256 |
| --- | --- |
| [libubox-2026.06.19~7dd12784.tar.zst](https://sources.openwrt.org/libubox-2026.06.19~7dd12784.tar.zst) | `82f1a83069c0636722fc1c57d567a21f8b14d14904c8bf10059d2a467edd2a10` |
| [ubus-2026.06.28~24864e78.tar.zst](https://sources.openwrt.org/ubus-2026.06.28~24864e78.tar.zst) | `33072c12e6d9a1fd59e3774f029575df61393b5a465486726609ff59314b8a84` |

The SDK command builds linkable dependencies in a temporary directory with
the stock SONAMEs. Copy only `read-log` and `test-reply` to a disposable
25.12.5 x86/64 guest. The guest uses its installed libraries. Both commands
use the same formatter, and `test-reply` requires no ubus socket.

```sh
docker run --rm --network=none --entrypoint /bin/sh \
  -v "$PWD/experiments/ucode-rpcd-poll/native-reply:/src:ro" \
  -v "$deps:/deps:ro" -v "$out:/out" \
  ghcr.io/openwrt/sdk@sha256:e916b7cc555890bdc4725c926e139b888294f0c8f56561b88d8da3a6348616a2 \
  /src/build.sh
```

Run `./test-reply` for byte equality with the stock formatter, exact cap
boundaries, missing or duplicate fields, and ordinary 50-, 500- and
2,000-row batches. To compare installed routes, stage the existing
[owner and memory fixture](../README.md#measure-memory-during-installed-poll-replies-1502)
then copy the SDK-built `read-log` to the fixed path the guard executes.
Stage as root in the real `/tmp/fw1502` directory. The overlay verifies
the directory and executable ownership and modes before mounting. The owner
SDK build emits `guard-native` alongside the existing builds.

```sh
cd /tmp/fw1502
cp /path/to/SDK/read-log /tmp/fw1502/read-log
chmod 700 /tmp/fw1502/read-log
sh owner-overlay.sh --disposable-qemu /path/to/guard --measure-reply-memory /path/to/reply-memory-sampler
sh owner-overlay.sh --disposable-qemu /path/to/guard-native --measure-native-reply /path/to/reply-memory-sampler
sh owner-overlay.sh --disposable-qemu /path/to/guard-native --native-reply
```

In these modes the native reader is a direct child of the installed poll
owner. The owner runs the existing same-session checks first and captures
only a successful bounded reply. The memory fixture compares the native
and CLI bytes on the stable windows before and after each measured phase.
The lifecycle fixture checks the real parent links, stock role behavior,
source failure, the source deadline while logd is paused, rpcd stop and
subsequent fresh-session recovery. It restores
the original package interface, config and adaptive state. Repeat both
measurement orders when comparing resource cost. The native reader depends
on the target libubus and libubox ABI and pinned logd reply shape.
