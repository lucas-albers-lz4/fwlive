# Logging status input and resource checks

The host fixtures use real libuci for both the shell helper and the ucode
worker. They exercise a large valid configuration, a preferred UCI override,
and a staged logging delta. They also pin the shell's framing fallback. A
valid multiline UCI value causes the shell to switch to per-option reads,
which select WAN with up to eight zones. At nine zones the shell returns no
WAN. The packaged native status module preserves that cutoff so it agrees
with the unchanged writer. The fixture also distinguishes whitespace in the
selected zone's displayed network list from unrelated whitespace in the
inventory.

```sh
FWLIVE_NATIVE_UCI=/path/to/uci node tests/fwlive-ucode-logging-status.test.js \
  /path/to/ucode -L '/path/to/modules/*.so'
```

The candidate input check loads `firewallInputSnapshot()` from the actual package
source. Test it against the candidate checkout using the default path or by
setting `FWLIVE_STATUS_PACKAGE_MODULE` to its module. The fixtures check the
inclusive 256 KiB cap across effective base and saved delta, override
precedence, missing and nonregular inputs, and same-size replacement.

```sh
FWLIVE_STATUS_PACKAGE_MODULE=/path/to/fwlive-logging-status.uc \
  node tests/fwlive-logging-status-package-input.test.js \
  /path/to/ucode -L '/path/to/fs-module/*.so'
```

The native UCI loader chooses the secondary config if present, then applies
the saved delta. The package worker's metadata check brackets that load.
Metadata comparisons provide evidence for replacement or modification during
the read, with filesystem timestamp resolution and path races as limits.
They do not enforce a hard allocation bound. Native UCI can also wait for its
shared file lock. The cap fixtures cover the guard function and should be
complemented by oversized and default calls through the installed RPC.

## Measure executables on Linux

Build the standalone sampler on the host. An x86/64 static build can also
run on the disposable x86/64 guest without adding a package there.

```sh
cc -std=c11 -O2 -Wall -Wextra -Werror -static \
  experiments/ucode-rpcd/measure-status-exec.c -o /tmp/measure-status-exec
/tmp/measure-status-exec /usr/libexec/rpcd/fwlive call logging_status
/tmp/measure-status-exec ubus call fwlive logging_status '{}'
```

The sampler passes command stdout through, writes elapsed milliseconds, Linux
`wait4` maximum RSS in KiB, and exit code to stderr, and returns the command's
exit code. The direct executable measurement covers the worker path. The
ubus client separately measures round-trip latency, while its RSS represents
the client and excludes service processes. Maximum RSS is not a sum across
a process tree. Record sample count, median and range, configuration and
delta byte counts, guest package version, and whether calls were serial.

A host comparison of five serial samples per case used the v0.1.61 shell
helper and the early ucode prototype with real UCI. It measured no ubus
transport and did not apply the later candidate guard.

| Effective config + delta | Shell median ms / max RSS KiB | Prototype median ms / max RSS KiB |
| --- | ---: | ---: |
| 2,560 + 64 bytes | 38.7 / 4,028 | 3.9 / 2,776 |
| 253,952 + 8,192 bytes | 205.2 / 7,976 | 16.9 / 4,056 |
| 524,288 + 32,768 bytes | 732.1 / 12,612 | 53.5 / 5,336 |

RSS values are medians of the five per-run maxima. The last case exceeds the
candidate cap and characterizes the unguarded baseline only.

The candidate executable at `862d34d81c` was then run in a private Linux mount
namespace with real libuci and isolated stock paths. The cap case preserved
the staged logging bit. One byte over the cap produced the ten-field reply
with no selected WAN and readiness false. Seven direct calls per workload
included the candidate's 32 MiB virtual memory limit.

| Effective config + delta | Median ms (range) | Median max RSS KiB |
| --- | ---: | ---: |
| 2,560 + 64 bytes | 5.4 (4.7–8.5) | 2,796 |
| 253,952 + 8,192 bytes | 74.1 (71.7–77.5) | 3,928 |
| 253,953 + 8,192 bytes | 4.7 (3.8–6.5) | 2,788 |

A separate call with 21,845 anonymous zones at the exact input cap produced a
338,627-byte direct JSON reply before the reply guard. At `9e26a5e9ac` the
same input returned the 218-byte, ten-field fallback with no WAN and
readiness false. That guarded direct call took 591 ms with 7,508 KiB max RSS.
The fixture repeats the 12-byte line `config zone\n` 21,845 times and appends
four newline bytes to reach 262,144 bytes. To reproduce in a private mount
namespace, use it as `/etc/config/firewall` with no override or saved delta
and invoke the package executable's `call logging_status` entry point.
