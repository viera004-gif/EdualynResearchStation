# MB05 Phase 1R model verification

Run Godot 4.7.2 from the project root with:

```text
--headless --log-file .cache/mb05_phase1.log --path . --script res://verification/mb05_phase1/model_probe.gd
```

The probe exits nonzero on a failed check. It runs without loading a scene or opening a save or transport session. The progression check reads the real catalog and injects MB01–MB04 completion into an in-memory program instance.

## Model and evidence

The selected feeder route starts on MAIN in all families. A feeder test applies temporary demand. A pump restart sets the persistent command and tests pump response. Reseating the active MAIN contact clears the pump command, so a deliberate restart proves the restored feeder can sustain it. Transferring routes preserves the pump command. A MAIN contact adjustment while AUXILIARY is selected affects the inactive path only.

| Family | MAIN under demand | AUXILIARY rating | Service route |
|---|---|---|---|
| A | Marginal contact releases. Reseating restores demand delivery. | Pump only | MAIN |
| B | Seated contact and outgoing path hold. | Pump only | MAIN |
| C | Seated contact holds while its outgoing path drops. Reseating does not restore the outgoing path. | Pump and drive | AUXILIARY |

The demand receipt distinguishes the MAIN contact witness from the outgoing supply drop. AUXILIARY can sustain pump flow in A and B, but its pump-only rating prevents drive commissioning even with a valid thermal permit and re-armed protection. In C it is a service-rated alternate. With the pump already commanded, live circulation witnesses show the remaining bypass diversion after transfer. The evidence-led route can act on that observation before commissioning.

The pump's initial response and sustained operation are separate. A service bypass gives 100 normalized units of initial drive return; a diverting bypass gives 30. Supply loss reduces sustained return to zero. The thermal permit requires at least 70 sustained units, and losing it trips the protection latch. Reset can re-arm that latch while the permit is valid. The pump supply is independent of the protected drive branch and remains available for recovery with the drive parked or isolated.

Commissioning requires the configured service route, a supply that holds under demand, a sustained pump, sufficient return, the thermal permit, re-armed protection, and drive load acceptance in service mode. A healthy local state or energized drive branch cannot certify load acceptance. Eligibility requires a current linked-load receipt and no in-flight test. Completion is emitted once per model run.

Launch freezes controls and records the baseline. A second launch is rejected while a test is active. Resolution uses the internal snapshot, including feeder route, contact state, and route characteristics. The API returns receipt copies and computes the previous-evidence flag on access. Control changes preserve the last receipt and advance the revision, including when a control returns to its former position. A test replaces the displayed receipt on resolution. Older receipts remain in the event history with their original route. Repeating an unchanged setup produces equivalent observations under a fresh test identifier.

| Action | Observation | What it reveals |
|---|---|---|
| Restart the pump in A | Pump responds, then the supply drops, then return decays | A seized pump cannot explain the observed sequence |
| Divert cooling in A | Initial drive return falls and the supply still drops | Diverting coolant cannot correct the distinct feeder loss |
| Reset protection in B | Mechanism responds, feeder and pump supply hold, permit remains absent | The latch is held by a cooling prerequisite despite healthy supply |
| Disturb and then reseat the feeder in B | Disturbance introduces a supply drop; after reseating and restarting, stable supply still leaves diversion | Supply loss can be introduced independently of the original cooling fault |
| Switch away from MAIN in B | Previous MAIN receipt still shows stable supply. AUXILIARY sustains the pump with unchanged return and the drive rejects commissioning on its pump-only branch | MAIN was already healthy and is required for drive service |
| Reseat MAIN in C | Contact holds but the outgoing path still drops under demand | Reseating the contact cannot fix the outgoing path |
| Correct the feeder first in C | After restart, supply and the pump hold, sustained bypass flow is high, and drive return remains low | Stable power exposes a second fault |
| Correct cooling first in C | Initial drive return rises, then supply drops and sustained return still decays | Better routing cannot compensate for the marginal feeder |
| Attempt commissioning before finishing either repair in C | The drive refuses load with the permit absent | Either correction alone is insufficient |
| Try commissioning with the drive parked or isolated | Receipt names the active mode and the drive does not take load | Local observations in either mode cannot certify linked service |

The probe covers both C action orders, reversals on both controls, recovery, premature reset and commissioning, stale passing and failing snapshots, receipt immutability, repeated test identity, telemetry correlation, and the progression lock.

## Fixed-recipe matrix

Each recipe is applied unchanged to every family and ends with re-arm, drive service selection, and a fresh linked test.

| Recipe | A | B | C |
|---|---|---|---|
| A — demand test, reseat MAIN, restart | Pass | Fail | Fail |
| B — circulation test, correct bypass | Fail | Pass | Fail |
| C — restart, select AUXILIARY, correct bypass | Fail | Fail | Pass |
| Previous universal — reseat MAIN, correct bypass, restart | Pass | Pass | Fail |
| Naive — toggle MAIN contact, route, and bypass once, then restart | Fail | Fail | Pass |
| AUXILIARY only — select AUXILIARY and restart | Fail | Fail | Fail |

The probe also checks all eight terminal contact, route, and bypass combinations per family. A and B require MAIN. C requires AUXILIARY. Every run starts on MAIN, so a fixed sequence of route operations has the same terminal route in every run and cannot commission all three on a single attempt.

## Evidence-led versus blind sweep

An action is an inspection, test launch, feeder or drive control operation, bypass change, or reset attempt. Pump restart counts as one test action. Reversals count contact, route, and bypass moves reinstating the previous position. Unnecessary changes count moves on controls that the successful repair for that family can leave alone, including undoing those moves. These are test measurements.

The evidence-led script uses demand or flow evidence before changing a fault control. Its first test reflects the approach under verification. In C, the restart localizes the outgoing drop and shows the alternate rating. The transfer then exposes the remaining diversion through live state. The blind script toggles all three repair controls once before commissioning. After failure it walks the remaining combinations with one control flip per attempt and stops on the first pass. It restarts only when the pump command is off.

| Family | Route | Actions | Tests | Reversals | Unnecessary changes |
|---|---|---:|---:|---:|---:|
| A | Evidence-led | 6 | 3 | 0 | 0 |
| A | Blind | 24 | 7 | 4 | 4 |
| B | Evidence-led | 5 | 2 | 0 | 0 |
| B | Blind | 14 | 3 | 2 | 4 |
| C | Evidence-led | 6 | 2 | 0 | 0 |
| C | Blind | 7 | 2 | 0 | 1 |

The evidence-led route uses fewer actions in every family and matches the sweep on test count in C. A lucky first guess of AUXILIARY and the correct bypass can still match the evidence-led C result. The scripted comparisons measure these specified policies. First-time interpretation and the readability of live transfer evidence remain playtest questions.

## Chapter-local telemetry contract

The model records ordered raw events in memory. The event envelope contains `event_index`, `event_type`, `run_id`, `family_id`, `control_revision`, and `data`. Future integration must supply a unique run identifier. Test identifiers are deterministic run-scoped strings formed from that identifier and a test sequence number.

| Event | Payload |
|---|---|
| `mb05_run_started` | Initial controls and subsystem state |
| `subsystem_inspected` | Target, subsystem, observed state and retained test reference |
| `feeder_action`, `pump_action`, `cooling_control_changed`, `protection_action` | Control, old/requested value, before and after states, and applicable observations. Route changes add `route_before` and `route_after` in the detail payload. Repeats and denied reset attempts remain in the trace. |
| `test_started` | `test_uuid`, `previous_test_uuid`, frozen `revision`, family, mode, controls, and baseline power, cooling, protection, and drive observations |
| `test_result` | Same launch fields plus resolved power, cooling, protection, drive and ordered physical observations, and the linked-load result. Power includes `feeder_route`, existing `feeder_contact`, `normal_service_route`, AUXILIARY rating, contact response under demand, and the existing demand result for the tested route. |
| `subsystem_state_changed`, `subsystem_stabilized` | Observed state changes and positive transitions into demand delivery or valid coolant return |
| `retained_evidence_updated` | Receipt ID, revision, previous receipt reference when replaced, and freshness. A control edit emits the transition to previous evidence. |
| `linked_service_confirmed`, `mission_completed` | First eligible linked result and its confirming test reference |

No behavioral or psychological scores are computed.
