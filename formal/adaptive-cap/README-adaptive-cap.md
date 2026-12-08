# Adaptive poll line cap — TLA+ fidelity map

Models for `fwlive_adaptive_compute_limit` in
`openwrt-feed/luci-app-fwlive/root/usr/libexec/fwlive-adaptive-cap.sh`.

The clock-free model captures the #1241 cadence behavior for a fixed
request size and ordered sample history. The modeled limit sequence depends
on those samples. The model has no poll spacing input.
`AdaptiveCapClocked.tla` is the counterfactual that still measures the
cool-band probe window against `_elapsed`.

## Production behavior

After #1443, `fwlive_adaptive_plan` clamps a retained cap to the request.
A successful `fwlive_adaptive_record` stores the next cap and writes
`completed_cs=1`. Recovery from a hot or warm state requires a healthy
sample at the retained cap. Growth is bounded by one doubling and the
estimated work that fits the recovery time budget for both the current and
previous representative sample. A healthy completion at a different effective
limit leaves the current estimate and cap in place. Requests and completions
can arrive at different effective limits while sharing the same state.

For the fixed workload below, `completed_cs > 0` is the prior-decision
marker (`prior` in the model). With a fresh state, the modeled cool sample
takes the 250-line cap. Cold samples served at the retained cap recover. A
cool sample retains the raised cap once a prior decision exists.

## `AdaptiveCap.tla`

The module has no time variable. Cadence independence is structural.

| TLA+ action / symbol | Shell behavior abstracted |
|---|---|
| `Init` | Fresh state: default limit `POLL_LINES_MAX` (2000), `completed_cs = 0`. |
| `prior` | `completed_cs > 0` after the first successful `fwlive_adaptive_record`. |
| `Bucket = "cool"` | The model treats a `Max`-line sample as cool. At a smaller cap it observes a cold sample served at that cap. |
| `NextLimit` cool retain | With the fixed `Max` request, the cool sample uses the retained cap. Once a decision exists, the model retains `Max`. |
| `NextLimit` cool cap | Fresh cool (`_prev_c = 0`) applies `FWLIVE_ADAPTIVE_COOL_CAP` (250). |
| `NextLimit` `Double` | A cold record at the retained cap grows it through `fwlive_adaptive_double`. |
| `Next` | One record-mode `fwlive_adaptive_compute_limit` step, then `completed_cs` becomes non-zero. |
| `stableFor` | Consecutive polls at the same limit; `Converges` is `<>[] (stableFor = 3)`. |

`AdaptiveCap.cfg` checks `TypeOK`, `Bounds`, and `Converges` under
`WF_vars(Next)`. `AdaptiveCapUnfair.cfg` uses `SpecNoFairness` and must
violate `Converges`: without that fairness conjunct the spec may stutter
forever at `Init`.

## `AdaptiveCapClocked.tla`

Same workload and state, but the cool retain also requires
`Cadence < 300` (`FWLIVE_ADAPTIVE_COOLDOWN_PROBE_CS` in the pre-#1241
helper). At a fixed cadence, `_elapsed` is the cadence.

- `AdaptiveCapClockedShort.cfg` (`Cadence = 100`) must pass `Converges`.
- `AdaptiveCapClockedLong.cfg` (`Cadence = 500`) must violate `Converges`
  with the cycle `2000 → 250 → 500 → 1000 → 2000 → 250 …` — the 5 s row
  of #1241.

## Known divergences

1. **Plan/record collapsed.** One `Next` is record-mode
   `fwlive_adaptive_compute_limit`. The fixed workload abstracts away
   separate plans and the completion order of overlapping requests.
2. **Fixed request and matching effective limit.** Each caller request is
   `Max`, and each sample is served at the current retained cap. Production
   also clamps to smaller requests through `fwlive_adaptive_clamp`.
3. **`POLL_LINES_MAX` overrides not modelled.** `Max` is the default 2000.
4. **Flock not modelled.** `fwlive_adaptive_with_lock`, fail-open/fail-closed
   lock paths, and the state-file write are out of scope.
5. **Recovery cost history not modelled.** The fixed workload fits the time
   budget at every modeled limit. Earlier-sample evidence can constrain growth
   in the shell when representative samples have different costs.

## Environment assumption

`WF_vars(Next)` — "polls keep arriving". It is weak fairness of the whole
`Next` action, not per-bucket fairness. It does not prove a wall-clock bound
or that rpcd is scheduled. `AdaptiveCapUnfair.cfg` removes the conjunct so
the assumption is load-bearing.

The modelled workload class is the #1241 75 µs/line cool-at-max case.
Hot and warm recovery, `warm_halved`, and client request sizes other than
`Max` are outside this state space; `tests/fwlive-adaptive-cap.test.sh` and
`tests/fwlive-adaptive-trajectory.test.sh` cover those at the helper.
The #1443 tests explicitly exercise a short completion followed by a late
completion at the old larger cap, then a recovery at the retained cap. The
trajectory suite also checks alternating large and small requests, overlapping
healthy completions, and alternating costs followed by recovery. These shell
assertions carry the evidence for the mixed-request behavior.

TLC 1.7.4: the fair clock-free arm has 8 distinct states, a complete graph,
depth 8. The trajectory test supplies separate shell evidence: T1 checks that
the tested scenarios produce equal limit sequences at 100 cs and 500 cs, and
T2 checks that each steady scenario has reached its final tested plateau by the
specified poll. Neither assertion compares a shell trace with a TLA+ trace or
requires a particular plateau value.

Refs #1241, #1443, #1460 and #1461.
