---- MODULE WanReloadOrder ----
\* Admitted work only. The first owner vanished after launching a reload.
\* A second explicit request changes the desired rules from 1 to 2.
EXTENDS Naturals
CONSTANT Mode
VARIABLES old, new, snapshot, live
vars == <<old, new, snapshot, live>>
Init == /\ old = "queued" /\ new = "absent" /\ snapshot = 0 /\ live = 0
Desired == IF new = "absent" THEN 1 ELSE 2
Admit == /\ new = "absent" /\ new' = "queued"
         /\ UNCHANGED <<old, snapshot, live>>
OldRead == /\ old = "queued" /\ (Mode = "parallel" \/ new # "holding")
           /\ old' = "holding"
           /\ snapshot' = IF Mode = "cached" THEN 1 ELSE Desired
           /\ UNCHANGED <<new, live>>
NewRead == /\ new = "queued" /\ (Mode = "parallel" \/ old # "holding")
           /\ new' = "holding" /\ UNCHANGED <<old, snapshot, live>>
OldEnd == /\ old = "holding" /\ old' = "done"
          /\ live' \in {live, snapshot}
          /\ UNCHANGED <<new, snapshot>>
NewSuccess == /\ new = "holding" /\ new' = "done" /\ live' = 2
              /\ UNCHANGED <<old, snapshot>>
Next == Admit \/ OldRead \/ NewRead \/ OldEnd \/ NewSuccess
Spec == Init /\ [][Next]_vars
Latest == new = "done" => live = 2
====
