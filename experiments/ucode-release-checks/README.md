# ucode release checks

Run the following from the fwlive root as part of release sign-off.
Use a host ucode with its matching `fs` and `math` modules on its module
search path. The classifier check also needs Node.js and BusyBox.

Check out [utest](https://github.com/ucode-lang/utest) at
`75d2724e902bbec815d19a12bce79ec90f7dd8cf` and point `UTEST_SOURCE` at
the checkout's `src` directory. Put the target interpreter on `PATH`.

```sh
UTEST_SOURCE=/absolute/path/to/utest/src ./scripts/validate-ucode-release.sh
```

The runner adapts the pinned utest launcher in a temporary directory for
the file-mode argument layout used by OpenWrt 24.10. Run it again with
the new interpreter when refreshing a supported OpenWrt runtime.

- The runtime probe checks JSON round-tripping, UTF-8 byte counts, embedded
  NUL detection and the resolver's anchored IPv4 pattern.
- The classifier suite checks the existing log corpora and lexical edge
  cases against JavaScript and generated BusyBox awk.
- The resolver property checks 200 generated inputs near the reply limit.
  It checks serialized size, retention in request order, intact names
  and the truncation flag for the experimental ucode resolver.

Record the interpreter revision, seed and result in release sign-off.
The default seed is `4182`. Set `FWLIVE_UTEST_SEED` to run a different seed
or replay a prior run. Save the reported shrunk input when turning a
failure into a fixed regression.
