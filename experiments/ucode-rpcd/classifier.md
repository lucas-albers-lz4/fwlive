# Typed-message classifier prototype

`classifier.uc` exposes `createClassifier(spec)`. A caller supplies the
trusted configuration once and receives a function from a typed message
to a boolean. The host test serializes the exported `CLASSIFY_SPEC` from
`core/fwlive-log.js` directly into the ucode driver. The worker compiles the
spec's predicates and vocabulary in memory. Its action-prefix lexer follows
the current generated awk behavior, including the rule-hint token shape,
and assumes the C locale used by the production shell classifier.

Run the comparison with Node.js, BusyBox awk and a ucode interpreter with
its `fs` module available.

```sh
node tests/fwlive-ucode-classifier.test.js
node tests/fwlive-ucode-classifier.test.js /path/to/ucode -L '/path/to/modules/*.so'
```

Set `FWLIVE_CLASSIFIER_BUSYBOX` to select another BusyBox executable or
an adapter, such as one that runs BusyBox awk in a guest. The test generates
the legacy awk program in memory, feeds it the same messages as JSON records
with unique test IDs, and compares its selected IDs with the ucode and core
JavaScript decisions.

All 2,034 messages from the five `logread-*.json` fixtures agreed across the
three implementations, both on the host and with BusyBox 1.37.0 and ucode
`2026.01.16~85922056-r2` on OpenWrt 25.12.5 x86/64. The lexical edge cases
also agreed with the generated awk decision. Core JavaScript differed on
two cases where a non-ASCII space preceded a verdict inside an uppercase
KV span. JavaScript ends the span at NBSP and U+2028, leaving the verdict
visible. The C-locale awk span still includes it, and ucode follows awk.

The typed worker rejects embedded NUL before entering the native regex
engine. The generated awk JSON decoder can drop NUL, so this case has a
separate ucode test. The optional second argument to
`createClassifier(spec, observe)` receives the normalized message, first
action in lowercase (or an empty string), and rule label for each positive
decision. The [poll experiment](../ucode-rpcd-poll/README.md) aggregates
these values per sample and tests summary parity separately. The classifier
tests above cover boolean decisions only. The shipped scripts and packages do
not load this module.
