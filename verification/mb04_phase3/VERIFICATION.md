# MB04 Phase 3 verification

The playable scene is `res://scenes/main/competing_signals.tscn`. Enter it from MB03's physical operations console after coolant stabilization. The return console takes the player to MB03, where the same entry runs the next internal configuration. The schema-1 save keeps the MB04 cursor and locale. The Phase 2 standalone scene remains available separately for deterministic model work.

## Support and completion

- Node screens and latched contacts provide the complete evidence for all three repairs. Scanner and AI controls sit away from the diagnostic router and stay idle until used.
- The Scanner presents locale-specific readouts of retained physical or sampled evidence. The same target and evidence state produce the unchanged message. Acquisition cancels if the player loses the physical target.
- AI L1 asks the player to compare readings. L2 requires a current test and inspection or scan of a relevant node. L3 requires observations and completed diagnostic comparisons across routes. A/B require observations of B and C with normal and isolated evidence. C requires normal and both single-route observations. Requests never advance a tier on their own.
- The original evidence model and normal-service gate determine completion. The confirming test enters a locked normal state, synchronizes the current displays, brings the monitoring rack online, and plays a single station-wide chord. Support tools have no effect on the repair or gate.

## Reproducing checks

Use Godot 4.7.2 with the project Mobile Vulkan renderer. The chapter probe checks first-person movement from entry and uses fixed observation positions with actual interaction input and raycast targets for the chapter matrix.

| Check | Arguments |
| --- | --- |
| Phase 1 model and legacy save | `--headless --script res://verification/mb04_phase1/model_probe.gd` |
| Phase 2 rules and repair matrix | `--headless --script res://verification/mb04_phase2/model_probe.gd` |
| MB01–MB03 and post-MB03 unlock | `--script res://verification/mb04_phase1/regression_probe.gd -- --verify --verify-mb02-refinement --locale=en --coolant-config=C --progress-file=res://.cache/mb04_p3_regression_fresh.json --api-base=http://127.0.0.1:1/api/v2/research-station` |
| EN chapter matrix | `--script res://verification/mb04_phase3/chapter_probe.gd -- --locale=en --coolant-config=C --progress-file=res://.cache/mb04_p3_en_render.json --api-base=http://127.0.0.1:1/api/v2/research-station` |
| TR chapter matrix | Use the EN invocation with `--locale=tr` and a separate progress filename. |
| Isolated production-router transport | Run `verification/mb04_phase3/verify_transport.py <Godot console executable>` with the sibling StudentPlanner Python environment. The harness imports the existing router and creates a synthetic roster and temporary SQLite database under `.cache`. |

The two chapter runs start from a synthetic legacy save with MB01 and MB02 complete, physically finish MB03, and replay A/B/C twice, once per support condition. The chapter's local telemetry recorder retains pending evidence while offline. An explicit `--api-base` enables a transport endpoint, and MB04 defaults to the offline endpoint when launched without that argument. Captures, performance profiles, and traces are written under `.cache`.

## Observed results

Both rendered chapter matrices passed. The twelve offline traces contained 52 one-to-one test launches and outcomes. All six supported traces contained the tier sequence L1, L1, L2, L2, L3, L3 and an unchanged Scanner result. All six world-only traces reached monitoring online without using the tools. MB01–MB03 and the Phase 1 and Phase 2 model probes also passed.

The isolated production-router run acknowledged and persisted all 56 events from a supported English chapter run. The harness compared event IDs, indices, types, mission IDs, and metadata with the client archive and verified session completion.

The 24 short GPU samples on the AMD Radeon desktop with Forward Mobile Vulkan averaged 118.4–123.1 FPS, with a peak of 74 visible draw calls. They cover retained conflicts, isolated routes and normal confirmation. Classroom hardware and unaided first-time interpretation remain to be measured.
