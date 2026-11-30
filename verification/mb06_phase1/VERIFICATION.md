# MB06 Phase 1 transfer model

Run Godot 4.7.2 from the project root with these arguments:

```text
--headless --log-file .cache/mb06_phase1.log --path . --script res://verification/mb06_phase1/model_probe.gd
```

The probe exits nonzero if any check fails. It uses the production catalog only for a read-only lock check. It requires no scene, player save, network connection, or transport session. The full 192-row truth table is exported to `.cache/mb06_phase1_truth_table.json`.

## Transfer model

The fictional model has seven stages from Primary service through Auxiliary preparation, pilot trial, guarded handoff, Auxiliary critical service, Primary isolation, and fresh full-service confirmation. A guarded handoff can leave the loads split across sources. Station circulation and diagnostic control each expose source, supply, continuity-path use, and operational state. Primary's availability as the guarded backup is distinct from its reference under demand. Auxiliary exposes startup, compatibility, pilot acceptance, full demand, support and protection. Support can be running while its setting provides insufficient return under full demand.

The live mode uses the Primary reference under demand and the ordinary continuity path. The isolated mode uses an independent reference and a separately rated continuity path. The path must cover both critical loads before the first critical contact moves, including when an individual load is selected. Loss at full demand can affect a load accepted on an earlier trial. Each real transfer or rollback records the guarded source transitions per load. A full-demand loss latches protection and returns both loads to Primary. A successful split transfer can be reversed while Primary is available and the guard remains enabled. Primary isolation requires both loads to be on qualified Auxiliary service in the selected mode, ready support and clear protection. Once isolated, attempts to remove active support or disable the guard are refused.

A pilot proves limited acceptance while both critical loads retain their current owners. Completion requires a fresh full-service receipt at the current revision, both critical loads on Auxiliary with witnessed continuity in the selected mode, full-demand support, clear protection, and Primary isolated. The model emits completion once. The latest receipt of each test kind is retained and the event history contains earlier results. The most recent attempt must be a successful full-service test to make the live state eligible. Control edits advance the revision and make older receipts previous. The in-flight snapshot freezes controls, selected loads, and both sources' launch state. Its result cannot certify a newer revision.

## Truth table

The generated table is the cross product of three families, two modes, two demands, and four Boolean axes (support, compatibility, selected reference, and guard switch). Every row starts with Auxiliary running, protection clear, and both critical loads on Primary. Rows vary selected-reference validity explicitly to check refusals and successful inputs independently of the three authored starts. The live C reference is always lost under demand during a normal run. Isolated capacity in A and B remains physically insufficient even with the guard switch enabled.

| Family | Actual live reference under demand | Isolated reference | Ordinary guard capacity | Isolated guard capacity |
|---|---|---|---|---|
| A | Valid | Present | Both loads | Circulation only |
| B | Valid | Present | Both loads | Circulation only |
| C | Lost | Present | Both loads | Both loads |

For each row, apply the first matching condition. Bracketed owners are circulation and diagnostics respectively.

| Condition | Result | Final owners | Retained evidence |
|---|---|---|---|
| Selected reference invalid | Reference lost | [Primary, Primary] | Selected reference unavailable. In C live mode, initial reference is present and it drops before Auxiliary changes. |
| Guard disabled or the selected mode lacks capacity | Capacity refusal | [Primary, Primary] | Guard refuses before a contact moves. |
| Compatibility invalid | Interlock refusal | [Primary, Primary] | Coupler approaches and refuses. Auxiliary stays available unloaded. |
| Pilot demand | Pilot accepted | [Primary, Primary] | Pilot connection holds limited demand. Full-demand support is untested. |
| Critical demand and support insufficient | Brief acceptance, output drop, guarded rollback | [Primary, Primary] | Contact engaged, demand accepted, useful support insufficient, output fell, guard retook loads. |
| Critical demand and support ready | Handoff accepted | [Auxiliary, Auxiliary] | Guard held, contact engaged, and full demand held. Isolation and commissioning are still outstanding. |

The probe separately checks transitions of a split bus, both critical load orders, refusal to isolate Primary early, stale passes, repeat IDs, and protection and rollback. It reconstructs each load's ownership by replaying the raw events and verifies uninterrupted supply and operation through every emitted source transition.

## Fixed recipes

Each recipe starts Auxiliary, applies the named changes, then requests one handoff, attempts Primary isolation, and requests fresh commissioning.

| Recipe | A | B | C |
|---|---|---|---|
| Set compatible and transfer | Pass | Fail | Fail |
| Always use live mode | Fail | Fail | Fail |
| Always use isolated mode | Fail | Fail | Fail |
| Correct support first | Fail | Pass | Fail |
| Toggle all repair controls once | Fail | Fail | Fail |
| Always isolate the noncritical branch | Fail | Fail | Fail |
| Set both readiness controls and use live mode | Pass | Pass | Fail |
| Set both readiness controls and use isolated mode | Fail | Fail | Pass |

The noncritical branch is recorded separately. Its isolation never reduces the required critical demand. The two readiness settings can be combined in a blind recipe, but the opposing mode requirements prevent that recipe from commissioning all families in one attempt.

## Evidence-led vs blind

Count each startup, inspection, control request, test launch, safety reset, and Primary isolation attempt as one action. Tests are also counted separately. A reversal restores a previously moved sweep control. An unnecessary change touches a control the family can leave alone. Wrong-mode attempts count both pilot and handoff requests made in a mode that cannot qualify for that family, including deliberate diagnostic requests. The blind policy starts on the untouched setup, sweeps neighboring mode, compatibility and support combinations, and uses only handoff success and the protection latch to decide when to stop or reset. All six control orderings were executed. Ranges summarize those six sweeps. The run output gives each measured route.

| Family | Policy | Actions | Tests | Reversals | Wrong-mode attempts | Unnecessary changes |
|---|---|---:|---:|---:|---:|---:|
| A | Evidence-led | 7 | 4 | 0 | 0 | 0 |
| A | Blind | 6–19 | 3–9 | 0–4 | 0–4 | 0–6 |
| B | Evidence-led | 7 | 3 | 0 | 0 | 0 |
| B | Blind | 7–19 | 3–9 | 0–4 | 0–4 | 0–6 |
| C | Evidence-led | 9 | 4 | 0 | 1 | 0 |
| C | Blind | 8–17 | 4–8 | 0–3 | 1–4 | 0–2 |

Evidence-led recovery was faster in 12 comparisons and tied in three. Blind recovery won three comparisons, by one action each. Guessing compatibility first can save a pilot test in A. Guessing support then isolated mode can save an inspection in C. No tested fixed sweep order was faster across all families. The benchmark covers scripted policies. It leaves first-time strategy selection and the clarity of physical evidence for later testing.

## Raw telemetry contract

The envelope contains event index, event type, run ID, family, current revision, and data. The run ID is supplied by the caller and must be unique per recorded run. Test IDs derive from the run ID and a monotonic local sequence.

| Events | Data |
|---|---|
| `mb06_run_started`, `source_inspected`, `auxiliary_started` | Initial state, target observation, or startup sequence |
| `compatibility_changed`, `support_changed`, `transfer_control_changed`, `transfer_control_refused`, `protection_reset` | Target control, old and requested or resulting state, and refusal evidence where applicable |
| `reference_test_started` / `reference_test_result`, `pilot_test_started` / `pilot_test_result`, `handoff_started` / `handoff_result`, `full_service_test_started` / `full_service_test_result` | Test and previous UUIDs, family, frozen revision and mode, requested load set, launch Primary, Auxiliary, support, guard and per-load states, and pending or resolved outcome. Results add ordered evidence, final load owners and isolation state. |
| `transfer_stage_changed`, `continuity_state_changed`, `critical_load_source_changed` | Stage, guard movement, and independently reconstructable load ownership |
| `transfer_reversal_attempted`, `rollback_started`, `rollback_completed` | Reversal eligibility, cause, test reference if applicable, and load witnesses |
| `primary_isolation_attempted`, `primary_isolated` | Allowed/refused status and the dependent loads or isolated Primary state |
| `retained_receipt_updated`, `mission_completed` | Test identity, revision freshness, and the receipt that certified completion |

No psychological scores are computed. The model has no production integration.

## Observed checks

Godot 4.7.2 passed 1,892 MB06 checks with zero failures. The existing MB05 model and both MB04 headless model probes also passed. MB06 remained unavailable in an in-memory program with all five earlier chapters completed.
