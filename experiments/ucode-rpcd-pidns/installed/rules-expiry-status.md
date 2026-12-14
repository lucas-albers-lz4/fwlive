# Installed Rules expiry status

The optional `--rules-expiry-status` invocation of the installed-methods
fixture returns the native reader's exit status 124 with no output for a
full Rules deadline. Admission failures keep the existing lab typed reply.
Completed results, including the `no_backend` reply with UCI labels and
targets, keep their normal JSON body. PTR retains its typed failure.

In the networkless 128 MiB OpenWrt 25.12.5 Q35 fixture, the actual
installed `/ubus` HTTP body was `{"jsonrpc":"2.0","id":1,"result":[5]}`.
The rules namespace disappeared and its original slot was available at
505 centiseconds. The authorized completed partial reply and same-session
ordinary recovery still worked, and the original companion and ACL were
restored before guest power-down.

The exact stock guest's LuCI `rpc.js` had SHA-256
`97e31859f85c3f4e2ad506b0edd88e0efb4b87109a8830b0892110b9026d4ba7`.
Stock `rpc.declare` resolves this ubus status as numeric `5` with the
current Rules declaration. The view clears the prior snapshot and does
not enter its retry path. This differs from a rejected Rules RPC. Returning
nonzero from the worker alone cannot preserve the shipped view snapshot.

The focused host test uses the exact installed LuCI decoder and the
captured guest HTTP response. It substitutes the response at the HTTP
boundary and exercises the real Rules declaration and shipped view
logic. It does not run a browser:

```sh
node experiments/ucode-rpcd-pidns/installed/test-rpc-status.js \
  /path/to/installed-rpc.js /path/to/guest-serial.log
```

## Rules-only opt-in rejection

The opt-in fixture captures three real installed HTTP replies: ordinary
Rules success, a completed nft failure with nonempty UCI data, and full
Rules expiry returning `[5]`. The host prototype adds `reject: true` only
to its Rules declaration in the exact installed LuCI RPC module. The
shipped declaration and the shipped view are unchanged.

With that option the expiry rejects, the shipped view keeps its labels,
targets, fold markers, truncation flag and backend, and it schedules its
existing retry. The ordinary status-zero response and the completed
status-zero `no_backend` response still apply their respective maps. The
host fixture supplies the exact guest replies at the HTTP boundary. It does
not exercise browser rendering or activate the option in a package.

```sh
node experiments/ucode-rpcd-pidns/installed/test-rules-reject-option.js \
  /path/to/installed-rpc.js /path/to/guest-serial.log
```
