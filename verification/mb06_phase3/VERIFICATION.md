# MB06 Phase 3 production verification

MB06 starts from the physical transfer fixture in MB05 after linked service is confirmed. The room uses F for fixtures, E for the focused Scanner, and L for live language switching. The return fixture goes to MB01 operations. The MB06 completion flag also represents Module Bay completion, and the existing schema-1 cursor continues to rotate A, B, and C on every entry.

## Technical verification

| Check | Result |
| --- | --- |
| Transfer rules | The Phase 1 model passed 1,893 checks. The production adapter forwards raw model events without changing evaluation, frozen snapshots, receipt revision, or the confirmation gate. |
| Support-free matrix | A, B, C reference-first, and C support-first completed in both EN and TR. The world-only traces contain zero Scanner or AI events. The rendered runs cover actual first-person input and raycasts. |
| Supported matrix | A, B, and C temporal Scanner findings and unchanged repeats passed. One current witness qualifies L2 and a relevant pair qualifies L3. Duplicated requests preserve the existing tier. Rendered EN and TR runs also exercise the Scanner and the physical AI fixture. |
| Language | Both locales exercised the transition, hardware, retained receipts, commissioning, and final text. Round-trip changes preserved model state, test UUIDs, receipts, and load ownership before commissioning and after completion. The font contains all 12 tested Turkish glyphs. Rendered label and receipt captures are under `.cache/mb06_phase3`. |
| Full chain | A fresh schema-1 save completed MB01 → MB02 → MB03 → MB04 → MB05 → MB06 and returned to MB01. The physical MB05 fixture refused before completion, then opened MB06 and carried the locale. All six completion flags persisted. |
| Save and replay | Legacy schema-1 saves opened with absent cursors. A completed and an unfinished return preserved completion, locale, and cycle position. A replay starts a fresh transfer run and retains completion history. Receipts remain available within the run. |
| Telemetry | The isolated production router matched IDs, indices, event types, mission IDs, and full serialized metadata for 102 completion/return events, six replay/return events, six unfinished-exit events, and 85 completed-exit events. All four sessions closed. Offline pending evidence survived return in memory, with the existing process-lifetime limit. Both offline close paths recorded the expected completed flag in the exit event. |
| Earlier chapters | MB01–MB03 ran their existing first-person regression as part of the full chain. Both MB04 model probes and the MB05 model passed. MB04 and MB05 each passed their six-run rendered A/B/C replay and support matrices. Rendered returns through legacy rooms emitted the known seven-texture-RID shutdown warning. |

The verified commissioning gate requires safe Primary isolation before the final full-service test. The Primary bus powers down at isolation while both Aux-fed loads keep running. Fresh confirmation then displays the Module Bay payoff, pulses the sector lights, and plays a station-wide tone. Guard hardware returns to idle while the local receiving-end flags stay on AUX.

The shared transport gained a parent check in `detach_for_transition()`. MB06 creates its telemetry under the scene-tree root to keep an in-flight HTTP request attached during return. An isolated-router test reproduced a stranded final batch when the node was reparented. After the fix, that batch and the completion request both reached the API. Earlier chapter repair logic was preserved. The earlier chapter changes required by MB06 are the MB05 entry fixture and the MB01 completion display.

## Rendered performance

Godot 4.7.2 Mobile Vulkan, Windows AMD Radeon Graphics, 1280 × 720, VSync disabled. Ranges span sampled walkthroughs. Draw calls are peak visible counts.

| State | Mean FPS | Peak visible draws |
| --- | ---: | ---: |
| Idle | 309.8–326.3 | 177 |
| Auxiliary startup | 278.3–297.0 | 100 |
| A compatibility refusal | 272.5–297.1 | 145 |
| Pilot | 235.3–293.8 | 152 |
| B full-load failure | 318.4 | 177 |
| Guard carrying both loads | 242.7–307.3 | 179 |
| C reference drop | 310.6–323.7 | 177 |
| Scanner | 258.1–313.6 | 146 |
| Full transfer | 258.4–293.6 | 154 |
| Final Module Bay payoff | 262.2–304.6 | 51 |

## Reproduction

Run the Godot console executable from the project directory.

- MB06 walkthrough with rendered first-person input. Use `--path . --script res://verification/mb06_phase3/chapter_probe.gd -- --locale=en`. Add `--family-b` or `--family-c`, `--mb06-support-first` for the second C route, and `--supported` for Scanner and AI. Repeat with `--locale=tr`. Add `--headless` before `--path` for state checks without GPU samples.
- Fresh full chain. Use `--path . --script res://verification/mb06_phase3/full_chain_probe.gd -- --verify --verify-mb02-refinement --locale=en --coolant-config=C --progress-file=res://.cache/mb06_phase3/full_chain_progress.json --api-base=http://127.0.0.1:1/api/v2/research-station`.
- Isolated API. Run `verification/mb06_phase3/verify_transport.py` with the StudentPlanner Python environment and the Godot executable as the sole argument.

## Human playtesting

All ten questions remain open. First-time players must be observed distinguishing reference from source loss and pilot readiness from full-load readiness, tracking both load owners, understanding Guard continuity and previous receipts, revising after both compatibility refusal and support failure, checking both owners before isolation, and recognizing that local success still requires commissioning. The target school PC still needs a performance run. Automated input verifies behavior and presentation only.
