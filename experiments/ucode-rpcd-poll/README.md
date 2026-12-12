# Direct logd poll contract experiment

This host-side test exercises three seams for the OpenWrt 25.12.5 direct
`log.read` path. It adds no rpcd object, ACL, package dependency or request
handler.

- Authorization queries the existing `fwlive.poll` and `log.read` grants on
  one validated session. A literal false response returns
  `poll_access_denied`. An exception, missing response or nonboolean reply
  returns `poll_auth_unavailable`.
- The limit accepts positive integer or decimal string input from
  `addresses[0]`. It defaults to 50 and caps at 2,000, including overlong
  decimal strings. This typed seam defaults on booleans and objects where
  the shell's jshn variable coercion or object access can differ.
- The typed logd check accepts a real array within the requested line count
  and produces bounded rows for the existing generated AWK classifier.
  A malformed row invalidates the response in this experiment. Row fields
  outside logd's `msg`, `id`, `priority`, `source` and `time` are stripped.
  Only the classifier output would be suitable for caller replies. The
  test confirms that a nested, firewall-shaped field cannot promote an
  unrelated top-level message, checks millisecond time and ID zero, and
  compares classifier output against the mixed and 2,000-row fixtures.

Run with ucode, its fs module, jq and awk:

```sh
experiments/ucode-rpcd-poll/test-contract.sh
```

Use `UCODE_BIN` and `UCODE_MODULE_DIR` if the host interpreter and modules are
outside their default paths. Set `UCODE_BIN` explicitly (even to `ucode` on
PATH) to run both this contract and the reverse DNS suite in the BusyBox
awk lane of `scripts/fwlive-test.sh`. The latter also needs the 25.12 host
jshn installation. For a separate module directory, pass a quoted search
pattern such as `UCODE_MODULE_DIR='/path/to/modules/*.so'` to ucode.

The authorization callback still needs the installed handler and log transport.
The experiment leaves adaptive sampling, timeout supervision and legacy file
and CGI paths for later stages.

## HTTP session binding on the guest

A temporary native method on the 25.12.5 guest declared
`args: { ubus_rpc_session: '' }`. Two independent delegated accounts each
received their own authenticated HTTP envelope session inside the handler.
The probe compared sessions without printing them. Both calls reported
`root/root` in `request.info.acl`. The reader could not invoke a write-only
method, and an anonymous request could not invoke the reader method.

uhttpd rejected `ubus_rpc_session` supplied in the HTTP call body, including
the same session, another live session, an invalid session and null. Direct
root ubus calls reached the handler with null when omitted or the supplied
string when declared. An explicit null failed argument validation.

For the installed poll method, use the session argument from the trusted
uhttpd ingress and recheck both grants against it. The argument alone and the
ubus peer metadata cannot establish that the caller came through uhttpd.
Keep the local ubus access boundary in the installed test.

## Guest evidence

In the isolated x86/64 OpenWrt 25.12.5 guest (r33051-f5dae5ece4), the
ucode 2026.01.16~85922056-r2 interpreter and v0.1.61 package classifier
processed the mixed sample (8 input rows, 5 firewall rows) and the 2,000-row
sample (1,250 firewall rows). A root-only ucode ubus call to stock
`log.read` with `{lines: 50, stream: false}` produced 50 accepted input
rows and zero firewall rows from an idle guest, with no unrelated messages
emitted. This observes the actual decoded stock logd shape. The controlled
fixture supplies the positive firewall classification case.
