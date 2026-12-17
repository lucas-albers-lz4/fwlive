# Validating the native RPC paths

## Shipped routes

For OpenWrt 25.12, `current/prepare.sh` installs `current/fwlive-entry` at
`/usr/libexec/rpcd/fwlive`. It also prepares two companion scripts.

- If the runtime guard is executable and `abi-1` is a regular file, the entry point starts the guard.
  The guard uses the guarded companion. The `abi-1` marker must not be a symbolic link.
- Otherwise, the entry point starts the stock companion.

Both companions use the same rpcd object and the read and write permissions
in the app ACL. For `poll`, rpcd also makes sure that the caller has a
separate System Log grant.

### Worker selection on OpenWrt 25.12

| RPC | Native worker selection | Fallback or refusal |
| --- | --- | --- |
| `poll` | The guarded companion prepares the request window and gets an admission slot. If the two `poll-native-1` files match, it starts `poll-owner.uc`. This worker starts the bounded source and filter stages of the guard. | The stock companion uses the shell poll helper. If the fingerprints do not match, the guarded companion uses the guarded shell helper. Admission control can refuse the call. |
| `rules` | If the guarded companion finds the `peers-1` marker, it selects `reader-rules`. This reader starts `rules.uc`. | Without peer support, the companion uses the shell Rules helper. If the selected reader fails, the caller gets an error. |
| `resolve` | If the guarded companion has peer support and can load the resolver module, it selects `reader-resolve`. This reader starts `resolve-peer` and `resolve-stdin.uc`. | Without peer support or the resolver module, the companion uses the shell PTR helper. Admission control, load shedding or reader failure can cause an unavailable or disabled reply. |
| `logging_status` | Both companions start `fwlive-logging-status-worker.uc`. | The legacy packages use the shell status helper. |
| `enable_wan_logging` | Both companions use `toggle.sh` and `preflight-entry.uc` with the enable action. | The WAN fallback rules below apply. |
| `disable_wan_logging` | Both companions use the same scripts with the disable action. | The same WAN fallback rules apply. |

Both WAN actions use the same native transaction modules. Only an explicit
preflight fallback can start the compatibility capture procedure. This
procedure can try `installed-entry.uc`. If the compatibility check refuses
the operation before a transaction starts, the script can use the shell
writer. If a worker fails after a possible write, the script reports the
failure. It does not repeat the operation.

### Operations to validate

| RPC | Checks |
| --- | --- |
| `poll` | Session access, log source selection, limits on `ubus log read`, process and reply spools, adaptive state |
| `rules` | Read limits for the firewall configuration and the nft ruleset |
| `resolve` | Request decoding, address validation, resolver calls and reply limits |
| `logging_status` | Reads from the UCI configuration and procfs |
| `enable_wan_logging` | WAN identity, pending changes, locked state, saved log mask, UCI commit and firewall reload |
| `disable_wan_logging` | Clearing of the logging bit, retirement of the eligible baseline, UCI commit, firewall reload and rollback |

### OpenWrt 23.05 and 24.10

The IPKs for these releases use the legacy shell entry point for RPCs.
Both packages contain the status ucode sources, but the entry point bypasses
them. Both packages include the legacy ucode helper for `poll`. Only
OpenWrt 24.10 includes the helper for configured log files.

## Package evidence

When the CI path filter selects the SDK matrix, `test-ipk-payload` builds
the four combinations below. The [verifier](../../tests/fwlive-ucode-payload.test.py)
compares all extracted `.uc` paths and file contents with the Git blobs at
`HEAD`. The SDK job sets `FWLIVE_PAYLOAD_RELEASE` for the app. For OpenWrt
25.12, it validates one copy of the noarch app and both runtime APKs.

| SDK target | OpenWrt | App modules | Runtime modules |
| --- | --- | ---: | ---: |
| x86/64 | 23.05.5 | 3 | — |
| x86/64 | 24.10.8 | 4 | — |
| x86/64 | 25.12.5 | 11 | 14 |
| armsr/armv8 | 25.12.5 | Same noarch app as on x86/64 | 14 |

The four combinations contain 27 different source files. The
[host fixture](../../tests/fwlive-ucode-payload-host.test.sh) uses the
committed sources to make all four package layouts without an SDK.
The fixture makes sure that the verifier rejects extra, changed or missing
modules and symbolic links to modules. For an IPK fixture with the source
layout and no release label, the verifier skips the full app inventory comparison.

### Local checks

Use the source checkout that matches the package. For a package from a
signed feed, use the feed procedure to check its integrity before extraction.

To do the host check without an SDK, use this command.

```sh
bash tests/fwlive-ucode-payload-host.test.sh
```

To compare an extracted runtime with the source files, specify the directory
that contains the extracted runtime.

```sh
python3 -B tests/fwlive-ucode-payload.test.py 25.12-runtime /path/to/extracted-runtime
```

The verifier compares only `.uc` files. It excludes the `poll-native-1`
fingerprints, the `abi-1` and `peers-1` markers, executable helpers, and
inline ucode. Use the feed procedure to check package integrity.

1. Use guest tests with installed packages to validate worker selection, authorization and fallback behavior.
2. Record the OpenWrt patch release, source commit, architecture and package hashes with the results.
3. When you add support for an OpenWrt series, qualify the native paths again.
