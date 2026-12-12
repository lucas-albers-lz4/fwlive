# Comparing nft worker lifetimes

Both prototypes are fixed-operation readers outside the package. Both compare
the real nft output against the stock command on the disposable OpenWrt
25.12.5 x86/64 guest. They use the same default cap of 4 MiB of stdout and
the same five-second time limit, measured with a monotonic clock through
capture and publication. A future caller must reject incomplete output on
nonzero exit and enforce an admission limit across all requests.

| Case | Process-group guardian | PID namespace reader |
| --- | --- | --- |
| Healthy nft dump on the guest | Matches stock | Matches stock |
| A stalled output reader | Host test reaches deadline | Host test reaches deadline |
| Slow substitute worker | Host timeout and owner-death tests pass. Earlier guest prototype cleaned its group in the tested timeout and rpcd restart. | Host tests verify the whole namespace exits, including a descendant that changes session. Guest direct rpcd restart removes the test namespace. |
| Intermediate ucode process remains alive | The direct-owner proof cannot establish cancellation through the intermediary. | Guest restart leaves the namespace alive at one second. The reader removes it by its own deadline. |
| Hard kill of supervisor | Killing the request owner notifies the guardian. Killing the guardian itself can leave descendants alive, and a process can leave the group. A setsid fixture did survive the group timeout. | Host test kills the supervisor. The namespace init dies and the test observes no remaining namespace members. |
| Cost and dependencies | Native binary and an extra guardian process. stderr is outside the stdout cap. | Native binary and the kernel's PID namespace feature. Suppresses command stderr. No extra userspace namespace utility on the tested guest. |

The guest lifecycle faults used controlled substitute processes, not a
stall inside nft. Host owner-death checks use fixture deadlines longer than
the cancellation observation window. The current process-group publication and backpressure
checks are host evidence. The kernel may still delay exit or reaping for a
task blocked in uninterruptible I/O.

For the first packaged method, prioritize the subprocess-free logging status
candidate with the existing rpcd executable object. For nft and DNS, retain
the comparison until there is evidence for installed lifecycle and access
checks. A production design must pass a cancellation signal across the
actual rpcd-to-ucode interface, prove the real commands' timeout and restart
behavior, and measure image size and latency before adding native code.

- [Process-group code and test](../ucode-rpcd-supervisor/README.md)
- [PID namespace code and test](../ucode-rpcd-pidns/README.md)
