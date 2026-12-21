---- MODULE WanReloadLifecycle ----
\* #1726. One admitted action, one possible duplicate and an opposing
\* action. Stop at admission. An admitted retry need not launch fw4.
CONSTANT Policy
VARIABLES owner, phase, late, seen, retry, opposing
vars == <<owner, phase, late, seen, retry, opposing>>
Init ==
    /\ owner = TRUE /\ phase = "before" /\ late = FALSE
    /\ seen = FALSE /\ retry = FALSE /\ opposing = FALSE

\* Once spawned, a reload can progress independently or wait forever.
Live == phase \in {"waiting", "applying"}
Start == /\ owner /\ phase = "before" /\ phase' = "waiting"
         /\ UNCHANGED <<owner, late, seen, retry, opposing>>
Apply == /\ phase = "waiting" /\ phase' = "applying"
         /\ UNCHANGED <<owner, late, seen, retry, opposing>>
Finish == /\ phase = "applying" /\ phase' = "done"
          /\ UNCHANGED <<owner, late, seen, retry, opposing>>
Exit == /\ owner /\ owner' = FALSE
        /\ UNCHANGED <<phase, late, seen, retry, opposing>>
Timeout == /\ ~late /\ late' = TRUE
           /\ UNCHANGED <<owner, phase, seen, retry, opposing>>

\* Abstract evidence that this invocation can no longer apply rules.
\* A worker-only witness can disappear before it reports completion.
Quiet == phase = "done" \/ (~owner /\ phase = "before")
Observe == /\ ~seen /\ Quiet /\ (Policy # "worker" \/ owner)
           /\ seen' = TRUE
           /\ UNCHANGED <<owner, phase, late, retry, opposing>>
Gate == CASE Policy = "expire" -> late \/ ~owner
          [] Policy = "slot" -> ~owner
          [] Policy = "refuse" -> FALSE
          [] Policy \in {"worker", "witness"} -> ~owner /\ seen
          [] Policy = "global" -> ~owner /\ seen
Request == /\ ~retry /\ Gate /\ retry' = TRUE
           /\ UNCHANGED <<owner, phase, late, seen, opposing>>
Oppose == /\ ~opposing /\ (Policy # "global" \/ Gate)
          /\ opposing' = TRUE
          /\ UNCHANGED <<owner, phase, late, seen, retry>>
Next == Start \/ Apply \/ Finish \/ Exit \/ Timeout \/ Observe \/ Request \/ Oppose
Spec == Init /\ [][Next]_vars /\ WF_vars(Observe)

SingleOwner == ~(owner /\ retry)
NoLateApply == ~(Live /\ retry)
Independent == ~opposing => ENABLED Oppose
\* Check eligibility, never force a user request or eventual reload.
CanRetry == (~owner /\ Quiet /\ ~retry) ~> (retry \/ ENABLED Request)
AfterFinish == (~owner /\ phase = "done" /\ ~retry) ~> (retry \/ ENABLED Request)
====
