# View behavior after a full worker expiry

Run the focused test against the shipped view source:

```sh
node --test experiments/ucode-rpcd-pidns/installed/test-view-expiry.js
```

A fulfilled `rules_unavailable` reply with the experiment's empty maps
replaces the prior rules, targets, fold markers, truncation flag and known
backend. It also schedules the existing rules retry. A rejected rules RPC
schedules the same retry and preserves the prior snapshot. These are
separate behaviors of the shipped `loadRulesMap` view method.

The fulfilled `resolve_unavailable` reply preserves the existing PTR
cache, records no per-address failures and uses the resolver-wide retry
backoff. A second request during that backoff skips the RPC.

A future full rules expiry can use the existing rejected RPC behavior to
preserve the snapshot without a view change. A typed route needs an explicit
view decision that distinguishes an unavailable snapshot from a completed
empty map. Completed partial rules replies still supply UCI labels and
targets and must remain usable. These host tests exercise the actual view
logic with mocked RPC outcomes. They do not exercise browser rendering or
establish how a new backend API serializes a failure.
