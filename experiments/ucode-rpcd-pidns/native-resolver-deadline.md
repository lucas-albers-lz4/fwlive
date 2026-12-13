# Native PTR reader deadline on OpenWrt

On 2026-12-13, two runs on one disposable OpenWrt 25.12.5 x86/64 Q35
guest exercised the `fw1504.resolve` callback pinned to the tree at
`291339b590b6633bd7222f6ab5fa734cc6846d81`. The reader deadline was
3 seconds and the worker's native DNS lookup budget was 5 seconds.
The only build change was the reader deadline. The native
`ucode-mod-resolv` module queries DNS without spawning a resolver child.
The temporary rpcd object used two file locks for admission and had no
HTTP ACL. [Native resolver fixture](../ucode-rpcd/guest-resolve/README.md)

## Guest observations

Both runs produced the same samples from guest uptime at 10 ms resolution.
The disappearance and recovery times are upper bounds. In both cases the
silent receiver saw its first DNS query by 0.03 s, and procfs identified
the ucode worker as PID 1 in a separate PID namespace.

| Client budget | Client result | Live worker and admission | Reader and worker gone and slot free by | Known PTR recovery by |
| --- | --- | --- | ---: | ---: |
| 6 s | `No response` at 3.00 s, empty stdout | Reader, worker and lock observed at 0.03 s | 3.00 s | 3.01 s |
| 1 s | `Request timed out` at 1.00 s, empty stdout | Reader, worker and lock still present at 1.01 s | 3.01 s | 3.02 s |

The receiver counted three queries in each case. A subsequent procfs scan
found no process in the recorded namespace. The rpcd PID stayed the
same through each case and recovery. After removing the silent
marker, the full reply matched the baseline bytes. The duplicate IPv4
address appeared once, and both `127.0.0.1` and `::1` resolved to
`localhost.lan`. These runs used the stock image with the optional resolver
module and a dedicated deadline harness. After removing the temporary object
and restarting rpcd, that harness verified the stock `system` and `session`
objects. The earlier linked fixture used a guest with the fwlive package
installed and checked `session` and `fwlive` during cleanup. The stock guest
was powered down after the repeat.

The separate [rules worker test](ucode-lifetime.md#installed-rules-worker-under-uci-lock-contention)
observed reader deadline and restart cleanup while the actual worker was
blocked in UCI. The [native PTR fixture](../ucode-rpcd/guest-resolve/README.md#observations-and-limits)
already exercised restart while DNS was silent. The stock 30-second
rpcd timeout was tested with the [dedicated nft probe](ucode-lifetime.md#results-on-2026-12-12).

## Reproduce in a disposable guest

1. Start the [stock 25.12.5 x86/64 ext4 EFI image](https://downloads.openwrt.org/releases/25.12.5/targets/x86/64/)
   on a private Q35 guest with no external network path. The test image was
   revision `r33051-f5dae5ece4`, with archive SHA-256
   `c8ee59ce7b0f635a6b50c1b7307b07ee7785214a6faf2af42280dd4ef4310290`.
   Keep the guest idle because registering and removing the probe restarts rpcd.
2. Copy the official base feed's `packages.adb` and the versioned resolver
   APK into one directory on the guest. Verify the index with the stock
   key and install by package name from that local repository. The module
   APK is distributed through the signed index. The observed APK SHA-256 was
   `7f701dd61fccf6afbec831b93a851d766303c73964cc85f85cb10256c557876b`.
   The inspected index had SHA-256
   `828bd46ef68eefb6c2946706cf365bbfeda9e146785cc68bdc499e64b6c57e44`
   and `apk verify packages.adb` returned `OK`. The offline install left
   the stock interpreter and `fs` module at
   `2026.01.16~85922056-r1`.
   [Official index](https://downloads.openwrt.org/releases/25.12.5/packages/x86_64/base/packages.adb) ·
   [Versioned APK](https://downloads.openwrt.org/releases/25.12.5/packages/x86_64/base/ucode-mod-resolv-2026.07.09~b885dd0f-r5.apk)

   ```sh
   apk verify packages.adb
   apk --no-network --repositories-file /dev/null -X "$PWD/packages.adb" \
     add 'ucode-mod-resolv=2026.07.09~b885dd0f-r5'
   ```

3. Follow the [existing SDK build and staging steps](../ucode-rpcd/guest-resolve/README.md#reproduce)
   with a temporary copy of `build.sh` that changes `DEADLINE_MS=7000`
   to `DEADLINE_MS=3000`. Preserve the 16 KiB reader output cap and
   stage the original worker and fixture files in `/tmp/fw1504`.
   The SDK image used was
   `ghcr.io/openwrt/sdk@sha256:e916b7cc555890bdc4725c926e139b888294f0c8f56561b88d8da3a6348616a2`.
   The resulting reader was 14,512 bytes and its SHA-256 was
   `8dbd4017b4faa87f8c4af167b1a3eb8db666a5470c298a7e1188ab3f89a2b21b`.
4. Create `/usr/libexec/rpcd` on the disposable guest if the stock image
   lacks it. Register the same temporary `fw1504` object and take the known
   PTR baseline with stock dnsmasq. Use the original `fixture sink` and
   `silent` marker to direct queries only to the guest's `127.0.0.2:53`
   listener. Run the original six-address test request from
   [`run.sh`](../ucode-rpcd/guest-resolve/run.sh) with local `ubus` client
   deadlines of 6 seconds and then 1 second. Use the request body from that
   harness and the checks below for this stock-image run. For each case, record the reader
   and worker PIDs and worker namespace once the listener sees a query.
   Check the first slot using a nonblocking lock attempt from another
   process. In the 1-second case check that the same processes, namespace
   and occupied slot remain immediately after client expiry. Then check
   that both PIDs are gone, no `/proc/<pid>/ns/pid` link reports the
   recorded namespace, the lock can be reacquired, and rpcd's PID has
   stayed the same.
   Remove the silent marker and compare the next known PTR reply to the
   baseline. Remove the probe link, stop the receiver, restart rpcd and
   verify the `system` and `session` objects are present before powering
   down the guest.

## x86/64 release inventory

The stock manifests include `ucode-mod-fs` at the interpreter's version
and omit `ucode-mod-resolv`. The base feeds carry the optional resolver
packages below. Each declares dependencies on `libc` and `ucode` and
contains a 20,482-byte `/usr/lib/ucode/resolv.so`. Package feeds are
shared within each release line and can differ from the point-release
image versions.

| OpenWrt x86/64 | Image revision and kernel | Stock ucode and fs | Optional resolver in official base feed | Evidence |
| --- | --- | --- | --- | --- |
| 25.12.5 | `r33051-f5dae5ece4`, 6.12.94 | `2026.01.16~85922056-r1` | `2026.07.09~b885dd0f-r5` APK, 8,360 bytes | Installed and exercised on Q35. [Image and SDK](https://downloads.openwrt.org/releases/25.12.5/targets/x86/64/) · [Manifest](https://downloads.openwrt.org/releases/25.12.5/targets/x86/64/openwrt-25.12.5-x86-64.manifest) · [Base feed](https://downloads.openwrt.org/releases/25.12.5/packages/x86_64/base/) |
| 24.10.8 | `r29233-443ec4032a`, 6.6.144 | `2025.07.18~3f64c808-r1` | `2025.07.18~3f64c808-r2` IPK, 8,500 bytes | Static package, source and kernel inspection. [Image and SDK](https://downloads.openwrt.org/releases/24.10.8/targets/x86/64/) · [Manifest](https://downloads.openwrt.org/releases/24.10.8/targets/x86/64/openwrt-24.10.8-x86-64.manifest) · [Base feed](https://downloads.openwrt.org/releases/24.10.8/packages/x86_64/base/) |
| 23.05.5 | `r24106-10cc5fcd00`, 5.15.167 | `2024-07-11-1a8a0bcf-3` | `2024-07-11-1a8a0bcf-3` IPK, 8,402 bytes | Static package, source and kernel inspection. [Image and SDK](https://downloads.openwrt.org/releases/23.05.5/targets/x86/64/) · [Manifest](https://downloads.openwrt.org/releases/23.05.5/targets/x86/64/openwrt-23.05.5-x86-64.manifest) · [Base feed](https://downloads.openwrt.org/releases/23.05.5/packages/x86_64/base/) |

The SHA-256-checked release kernels contained the compiled
`pid_for_children` procfs entry, which is selected by `CONFIG_PID_NS`.
Each inspected rootfs archive had `fs.so` and the BusyBox `flock` link.
The [reader](read-nft.c) calls `unshare(CLONE_NEWPID)` directly before
forking ucode. At runtime it needs PID namespace support and
`CAP_SYS_ADMIN` in the applicable user namespace. [Kernel procfs source](https://github.com/torvalds/linux/blob/v6.12/fs/proc/namespaces.c) ·
[Linux `unshare(2)`](https://man7.org/linux/man-pages/man2/unshare.2.html)

All three image-pinned ucode sources implement PTR queries, with options
for retries, timeout and nameserver. The older release results establish
module availability and kernel build support. Their guest module loading,
rpcd integration and runtime timing remain untested.
[25.12.5 ucode](https://github.com/jow-/ucode/blob/85922056ef7abeace3cca3ab28bc1ac2d88e31b1/lib/resolv.c) ·
[24.10.8 ucode](https://github.com/jow-/ucode/blob/3f64c8089bf3ea4847c96b91df09fbfcaec19e1d/lib/resolv.c) ·
[23.05.5 ucode](https://github.com/jow-/ucode/blob/1a8a0bcf725520820802ad433db22d8f64fbed6c/lib/resolv.c)

## Remaining packaging checks

Shared admission across production methods, real adaptive state, public
failure replies, supported target runtime checks and resource measurements
on low-memory devices remain open. The actual resolve worker retained its
admission slot after early client timeout and released it at the independent
reader deadline. The three-second setting was used to observe that behavior
in the lab.
