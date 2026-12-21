---- MODULE WanReloadEdits ----
\* Two orphaned reloads and one newer explicit request. Numbers denote
\* ordered configuration revisions, even when two masks happen to match.
EXTENDS Naturals
CONSTANT Cached
VARIABLES queued, holding, snapshot, committed, applied, peak, stale
vars == <<queued, holding, snapshot, committed, applied, peak, stale>>
Init == /\ queued = {1, 2, 3} /\ holding = 0 /\ snapshot = 0
        /\ committed = 3 /\ applied = 0 /\ peak = 0 /\ stale = FALSE
Read(job) ==
    /\ holding = 0 /\ job \in queued
    /\ holding' = job /\ queued' = queued \ {job}
    /\ snapshot' = IF Cached THEN job ELSE committed
    /\ UNCHANGED <<committed, applied, peak, stale>>
End ==
    /\ holding # 0 /\ holding' = 0
    /\ (\/ /\ applied' = applied /\ stale' = FALSE
        \/ /\ applied' = snapshot /\ stale' = (snapshot # committed))
    /\ peak' = IF applied' > peak THEN applied' ELSE peak
    /\ UNCHANGED <<queued, snapshot, committed>>
\* An operator can commit during generation or application. This edit
\* does not itself ask for a reload.
Edit ==
    /\ committed = 3 /\ committed' = 4
    /\ UNCHANGED <<queued, holding, snapshot, applied, peak, stale>>
Next == (\E job \in queued: Read(job)) \/ End \/ Edit
Spec == Init /\ [][Next]_vars
NoRegression == applied = peak
\* Deliberately too strong. Even a successful application of a fresh
\* snapshot can lag a commit made after the read.
AlwaysCurrent == ~stale
====
