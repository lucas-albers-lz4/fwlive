---- MODULE WanLogRollbackZoneIdentity ----

EXTENDS Naturals

CONSTANT RequireIdentity
ASSUME RequireIdentity \in BOOLEAN

Zones == {"wan", "other"}
Masks == 0..1

VARIABLES previous, masks, selector, identityVerified, outcome
vars == <<previous, masks, selector, identityVerified, outcome>>

Committed == 1 - previous

(* Both zones have the same mask after the forward commit. The two initial
   choices of previous represent Enable and Disable. *)
Init ==
  /\ previous \in Masks
  /\ masks = [zone \in Zones |-> Committed]
  /\ selector = "wan"
  /\ identityVerified = TRUE
  /\ outcome = "waiting"

(* A committed reorder leaves the fwlive generation and both masks intact. *)
Reorder ==
  /\ outcome = "waiting"
  /\ selector' = IF selector = "wan" THEN "other" ELSE "wan"
  /\ UNCHANGED <<previous, masks, identityVerified, outcome>>

LoseIdentity ==
  /\ outcome = "waiting"
  /\ identityVerified
  /\ identityVerified' = FALSE
  /\ UNCHANGED <<previous, masks, selector, outcome>>

VerifiedTarget == identityVerified /\ selector = "wan"
Eligible == masks[selector] = Committed /\ (~RequireIdentity \/ VerifiedTarget)

Compensate ==
  /\ outcome = "waiting"
  /\ UNCHANGED <<previous, selector, identityVerified>>
  /\ IF Eligible
     THEN /\ masks' = [masks EXCEPT ![selector] = previous]
          /\ outcome' = "restored"
     ELSE /\ UNCHANGED masks
          /\ outcome' = "skipped"

Done == /\ outcome # "waiting" /\ UNCHANGED vars
Spec == Init /\ [][Reorder \/ LoseIdentity \/ Compensate \/ Done]_vars

TypeOK ==
  /\ previous \in Masks
  /\ masks \in [Zones -> Masks]
  /\ selector \in Zones
  /\ identityVerified \in BOOLEAN
  /\ outcome \in {"waiting", "restored", "skipped"}

OtherZoneUnchanged == masks["other"] = Committed
RestoreRequiresIdentity == outcome = "restored" => VerifiedTarget /\ masks["wan"] = previous
VerifiedCaseRestores == outcome # "waiting" /\ VerifiedTarget => outcome = "restored"
SkippedCasePreservesMasks == outcome = "skipped" => masks = [zone \in Zones |-> Committed]

====
