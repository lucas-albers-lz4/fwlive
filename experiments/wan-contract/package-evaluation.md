# Private WAN dispatcher package evaluation (#1708)

## Scope and controls

Compare three private C1 builds of luci-app-fwlive 0.1.69-r1 with
luci-lib-fwlive 1-r9. The release control is the local native export of
v0.1.69 (595e72e). The simplified control uses 4d10c09 with the #1709
helper. The experiment adds the c690461 candidate to the simplified
control. These APKs deliberately share a version. Use separate private
indexes on throwaway guests only. Do not publish the lab feed.

To reconstruct the experimental source in an **unpacked copy** of the
simplified C1 pair, run the following from the repository root with APP
pointing to the copied applications/luci-app-fwlive directory. The fixture
assembler replaces and removes files. Never point it at an installed tree.

```sh
d=$PWD/experiments/wan-contract/dispatcher
test -n "$APP" && test -f "$APP/root/usr/libexec/fwlive-poll/wan.sh" || exit 1
PYTHONPATH="$d" python3 -B -c 'from candidate import install_candidate
from pathlib import Path
import sys
install_candidate(Path(sys.argv[1]) / "root")' "$APP"
sed -i 's@fwlive-poll/wan.sh@fwlive-poll/wan-compat.sh@' "$APP/Makefile"
patch --batch --fuzz=0 -d "$APP/htdocs/luci-static/resources/fwlive" \
	-p1 -i "$d/logging-notice.patch"
```

Use the 25.12.5 x86-64 and armsr-armv8 SDKs offline with the same feed
caches and SOURCE_DATE_EPOCH=1797724885. The app APK matched byte for byte
across both SDKs. Its SHA-256 was
`0c962f6ba9c1c437b0acdc4ed6cc1bdc4a725e55eaf83304befdb58453458554`.
The per-target library APKs matched the simplified control. Only the app
changed. The private index used a temporary signing key. Guests required
stock rejection and successful verification with the appropriate lab key.
No production signing key or new upstream cut was used.

## Footprint and process cost

| App measurement | Release control | Simplified | Experiment |
| --- | ---: | ---: | ---: |
| APK bytes | 89,347 | 87,422 | 89,715 |
| Extracted regular file bytes | 335,330 | 326,853 | 333,897 |
| Regular files | 39 | 39 | 43 |
| Logging helper lines | 2,620 | 2,308 | 2,308 |
| WAN shell lines including both adapters | 2,685 | 2,373 | 2,389 |
| Ordinary change, successful execs | 5 | 5 | 3 |
| Already set or staged refusal | 3 | 3 | 1 |
| Unrelated quoted zone, Enable / Disable | 34 / 31 | 34 / 31 | 34 / 31 |
| Quoted WAN list, Enable / Disable | 232 / 161 | 232 / 161 | 231 / 160 |

The process rows use extracted APK files with fwlive.uc named entry.uc
for the [host harness](dispatcher/test-dispatch.py). Count successful
execve calls from ucode entry through the stub reload. These are neither
guest process counts nor fork counts. The compatibility validator offsets
the saved preflight launch on the unrelated quoted zone.

## Guest timing

Use fresh 25.12.5 QEMU guests with one CPU each, x86-64 KVM with 128 MiB
and ARM64 TCG with 512 MiB. Install each build in table order, verify
staged refusal, then run three cycles of Enable, repeated Enable, Disable
and repeated Disable through local ubus. Check the mask, live nftables
rule, v2 baseline and restoration after each pair. Enable once more and
remove with logging active. Verify removal restores mask 2 and removes
the live rule and marker. Both guests completed all three builds.

| Median elapsed ms | Release control | Simplified | Experiment |
| --- | ---: | ---: | ---: |
| x86-64 change | 80 | 80 | 80 |
| x86-64 already set | 10 | 10 | below 10 ms resolution |
| ARM64 change | 1,685 | 1,675 | 1,605 |
| ARM64 already set | 450 | 425 | 315 |

Each median pools three calls per action. Guest uptime samples bracket
the CLI call, including real fw4 reloads for changes. The clock ticks
every 10 ms. A zero-tick sample does not mean instantaneous completion.
Guests shared a host with other lab runs. Fixed order, small samples and
emulation limit the comparison to a smoke check.

## Failure and recovery checks

The installed packages ran on separate networkless QEMU guests for each
scenario below. Preserve the original v2 writer and six-method RPC guard.

1. Install 0.1.67-r1 with runtime 1-r6. Enable from mask 2. Upgrade to the
   experiment, reinstall, then reboot the same disk. Check a new kernel boot
   ID, the unchanged marker, config, package world, status and active rule
   without volatile generation or intent. Move fwlive-wan-native aside and
   uninstall. Both targets restored mask 2, removed the rule and marker and
   deregistered the app.
2. In a separate guest, bind a failing reload stub that stages an operator
   change before returning failure. Exercise both actions on the ordinary
   zone and with an unrelated quoted zone forcing native compatibility.
   Both targets returned firewall_reload_failed with a present null change.
   The committed target differed from the live rule. An explicit retry while
   staged preserved config, generation, marker, delta and intent. Withdraw
   the edit, then explicitly retry with real fw4. The live rule matched the
   target and the intent was retired.
3. For removal without the worker, test a legacy marker alongside v2, legacy
   alone, pending staging and a persistent edit from mask 3 to 7. Require a
   logged refusal, completed package removal and unchanged marker and config
   bytes. Verify the staged edit where applicable. Repair the fixture
   explicitly, reinstall and remove again without the worker. The legacy-only
   test puts back its known fixture record. Never synthesize a historical
   binding from current configuration on a router.

On a separate x86-64 guest, use the packaged UI with restricted QEMU
networking and loopback forwarding. Repeat the
[HTTP and browser loss checks](owner-routing.md#lost-reply-guest-and-browser-checks)
with the direct exception and truncated compatibility fault in the backend.
Both actions passed over HTTP. Chromium verified one write, one refresh,
the warning and the changed controls at both widths for truncated replies.
Missing-module and failed-refresh **browser** tests remain overlay evidence
from the earlier run. The new APK was tested in English only.

Two initial harness runs had incorrect expectations. The reboot runner
had retained temporary feed keys before testing stock rejection. The
refusal runner expected no legacy file during a deliberate conflict. Fresh
runs reset the temporary key set and compare the retained legacy bytes.
No guard, ACL or package hook was relaxed.
Both targets passed all four removal refusals and their explicit repair
cycles. Downgrade support is outside this decision.

## Shipping decision

**Do not promote the experimental dispatcher as a shell reduction.** Keep
the #1709 simplification, v2 writes and independent shell recovery. The
direct path saves two executable launches, but ordinary changes still
pay for fw4. The adapter and validator add 16 shell lines overall against
the simplified control, with four more files and 7,044 more installed
bytes. The quoted binding path still depends on the original writer. The
historical v2 record cannot distinguish every scalar from a list with
the same text. These tradeoffs do not justify a second production path.

Keep the prototype for comparison. The strongest separate production
candidate is truthful reporting of lost results and unconfirmed rollback,
including both native and shell paths. Preserve the existing authorization
boundary, no automatic retry and a single status refresh. Review that
change independently with its UI strings, translations and browser checks.
The stale control after a failed refresh remains deferred. This decision
does not authorize a merge, release or upstream update.
