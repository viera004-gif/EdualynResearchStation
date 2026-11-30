# MB04 Phase 2 verification

Open `res://scenes/main/competing_signals_phase1.tscn` directly. The existing scene path remains the standalone entry point. Its exported `start_family` accepts stable IDs `A`, `B`, and `C`. Override it after Godot's argument separator with `--mb04-family=A`, `--mb04-family=B`, or `--mb04-family=C`. The room presents hardware and routes, with family IDs confined to configuration and the raw trace.

## Tests and the explanations they weaken

| Family | Test or intervention | Retained observation | Explanation weakened |
| --- | --- | --- | --- |
| A | Pulse in normal service | B in, B out, and C actuate on the current pulse. B still shows sample 0. | Physical loss of transfer explains B's report. |
| A | Isolate auxiliary and pulse | The same physical path arrives at C while B still shows sample 0. | Auxiliary routing accounts for the stale report. |
| A | Move the pickup to LIVE and pulse in isolation | B's report now matches the physical transfer. | A physical path repair is needed to correct the disagreement. |
| B | Pulse and inspect B's current sample | A, B in, and B out actuate. B reports transfer for that pulse. C records a missing arrival. | B failed to transfer, or B's displayed transfer came from an older event. |
| B | Move B's pickup to HOLD and pulse | B's report becomes stale while the outgoing contact and C's missing arrival stay the same. | Changing the measurement connection can restore lost physical delivery. |
| B | Restore LIVE, isolate auxiliary, and pulse | B's current report agrees with its raised outgoing contact, but C still records a missing arrival. | Auxiliary routing diverted the backbone before B sent it. |
| B | Seat the B OUT > C contact and pulse in isolation | The previous receipt remains until a new test. Then C receives the pulse. | C's receiver itself is unable to receive. |
| C | Pulse with both routes active | Both expected receivers actuate and the X port latches an unexpected twin-rail pulse. | The symptom is a simple drop or missing pulse. |
| C | Pulse the backbone on its own | Its expected port and current sample agree, with the X port quiet. | The backbone or its receiver port fails by itself. |
| C | Pulse the twin rail on its own | Its expected port and current sample agree, with the X port quiet. | The twin rail or its receiver port fails by itself. |
| C | Restore both routes and pulse | The cross-port arrival returns while both expected ports still receive. | Either route alone accounts for the extra arrival. |
| C | Move B's pickup to HOLD and pulse | B's sample becomes stale and the unexpected physical arrival persists. | A sampling issue accounts for the raised cross-port witness. |
| C | Open the downstream contact during dual service and pulse | The backbone receiver now misses its pulse. The cross-port arrival also disappears because the return leg is interrupted. | A quiet cross port alone proves that normal service is restored. |
| C | Lift the cross-link and pulse in isolation | The selected route still works. The prior dual-route evidence keeps its original identity until the pulse completes. | An isolated pass establishes whether the cross-link correction holds in dual service. |
| A, B, C | Restore normal service and manually launch a fresh pulse | Current expected arrivals agree with current samples. C also proves that both routes deliver and the cross port stays quiet. | Previous receipts or hardware position alone establish recovery. |

The downstream contact and cross-link can both be reversed. Changing a control increments the configuration revision. A completed result remains tied to the prior revision even if the player subsequently returns every control to its prior position. Tests resolve from the configuration frozen at launch.

## Test-only comparison

Both sequences start with a normal test and count control changes plus manual pulses through the first successful test. The blind policy flips every available repair fixture once in the first isolated mode, tests, returns to normal, and tests again. After failure it reverses unrelated fixture changes one at a time and retests. The evidence-led route uses the initial receipts in A and B and compares both individual paths in C. The rendered verification deliberately takes extra steps to exercise wrong interventions, reversals, and completion gates.

| Family | Evidence-led actions / pulses | Blind actions / pulses |
| --- | ---: | ---: |
| A | 3 / 2 | 6 / 3 |
| B | 3 / 2 | 9 / 4 |
| C | 8 / 4 | 13 / 5 |

The model checks all nine family/repair combinations. Only each family's own repair produces a passing fresh normal test. In B and C, the blind sweep disturbs the already-working measurement pickup. In C it also opens the already-seated downstream contact. There is no gameplay score or penalty.

## Trace and reproduction

The Phase 1 event envelope remains in use. Each accepted test emits one outcome plus discrete arrival events. Attempt UUID, pulse ID, previous-test UUID, and the frozen launch configuration link the events. B adds connection state, the missing/arrived C receipt, and the interruption location alongside the Phase 1 physical witness and sample data. C adds the selected route, per-route isolation, dual-route state, cross-link state, current channel-specific samples, and the expected and unexpected port receipts. All uncertainty labels in this document are for verification.

| Check | Godot arguments |
| --- | --- |
| Phase 1 model and legacy save | `--headless --script res://verification/mb04_phase1/model_probe.gd` |
| Phase 2 model, repair matrix, and test comparison | `--headless --script res://verification/mb04_phase2/model_probe.gd` |
| A first-person walkthrough | `--script res://verification/mb04_phase1/sector_probe.gd -- --mb04-family=A` |
| B or C first-person walkthrough | `--script res://verification/mb04_phase2/sector_probe.gd -- --mb04-family=B` (replace B with C for the second run) |
| MB01 through MB03 and progression lockout | `--script res://verification/mb04_phase1/regression_probe.gd -- --verify --verify-mb02-refinement --locale=en --coolant-config=C --progress-file=res://.cache/mb04_phase2_regression_fresh.json --api-base=http://127.0.0.1:1/api/v2/research-station` |

Use a new progress path on each regression run. The rendered probes write their local traces, evidence images, and performance samples under `.cache`. The standalone scene opens no transport or program progression session.
