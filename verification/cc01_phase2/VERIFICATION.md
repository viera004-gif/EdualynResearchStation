# CC01 Phase 2 production verification

Enter CC01 through the Control Core fixture behind the player in MB06. The fixture unlocks after MB06 completion and requires an interaction. Use **WASD** and the mouse to move and look, **F** to interact, **E** to scan the focused fixture, and **L** to switch between Turkish and English. AI Help, replay, and the return to Module Bay use physical stations. Replay is offered after a successful run, and the return station is available during an unfinished run.

## Implementation

- The production sector is `scenes/control_core/cc01.tscn`. It inherits the Phase 1 dispatch gallery, with a production skin, open sightlines, a cradle, a moving diverter blade, receiver gates, two receipt panels, and a visible return track. Each carrier has localized tag text and two independent physical stamps. The vane moves during the scheduled release hold. Then the receiver plates update, a short tone plays, and the second batch becomes available. Both receiver lamps stay online.
- Rule A checks Origin. North goes left and South goes right. Rule B checks Service Class. Distribution goes left and Monitoring goes right. The verified model and four layouts handle acceptance, refusal, frozen release evidence, and return. Receipts show the carrier, policy revision, governing attribute, chosen lane, checked value, receiver condition, and outcome. Earlier receipts stay available and the default previous receipt favors a matching tag pair across revisions.
- Scanner reports evidence on the carrier, vane, receivers, and receipts. Its unchanged check uses semantic state and survives a locale switch. AI starts at L1, requires inspected receipts across revisions for L2, and requires the same pair of carrier tags across revisions for L3. Repeating a request leaves its tier unchanged when the evidence is unchanged. Dispatch and completion use the model exclusively.
- Completion requires the post-handover queue to be clear, the authority to be Service Class, both receiver connections to have accepted traffic, and the carrier and return loop to be clear. The throughput meter lights up, both routes show online, and a short local cue accompanies the CC01 completion status.
- `config/control_core_program.json` defines CC01 and reserves CC02–CC06. The existing schema-1 save adds optional `control_core.cc01_completed` and `control_core.cursor` fields. Locale shares the existing save key. The layout cursor is separate from the Module Bay configuration cursors, advances on entry or replay, and rotates `deck_a` through `deck_d`. A replay resets run and receipt identity.
- Module Bay integration is limited to the MB06 entry fixture and the shared progression store. CC01 returns to the existing MB01 operations hub. The CC01 adapter forwards raw model events through the existing transport and adds lifecycle, locale, layout cursor, Scanner, and AI events. Offline queues follow the existing process-lifetime behavior across scene changes.

## Reproduction

Run these commands with the Godot 4.7.2 console executable in the project root. Rendered probes save screenshots, raw transport traces, and profile JSON under `.cache/cc01_phase2`.

| Check | Godot arguments |
| --- | --- |
| Scientific model and blind baseline | `--headless --path . --script res://verification/cc01_phase1/model_probe.gd` |
| Production world-only | `--path . --script res://verification/cc01_phase2/production_probe.gd -- --locale=en --cursor=0` |
| Supported and live switching | Add `--supported`. Run once in each locale. |
| Layout matrix | Use cursor 0 through 3. Mix EN and TR. Add `--completed-return` to exercise the return directly after completion. |
| Unfinished window exit | Add `--close`. |
| Full Module Bay regression | `--path . --script res://verification/mb06_phase3/full_chain_probe.gd -- --verify --verify-mb02-refinement --locale=en --coolant-config=C --progress-file=res://.cache/mb06_phase3/full_chain_progress.json --api-base=http://127.0.0.1:1/api/v2/research-station` |

Run `verification/cc01_phase2/verify_transport.py` with the StudentPlanner Python environment and the Godot console executable as its only argument for the isolated production API check.

## Production results

| Check | Observed result |
| --- | --- |
| World-only matrix | A (EN), B (TR), C (EN), D (TR) all completed using displayed evidence and first-person interaction. Each trace has zero Scanner and AI events. |
| Old rule | Three consecutive attempts on the first discriminating post-handover carrier were refused in every layout. The return track delivered the same carrier. The diverter stayed on the player's chosen lane. The current receipt checked Service Class, and a retained Origin receipt stayed available. |
| Scanner and AI | Rendered EN and TR runs read all four Scanner targets and repeated an unchanged scan. AI held at L1 with an earlier receipt only, advanced to L2 with before/after receipts, and advanced to L3 after comparable tags were inspected. Repeated requests stayed in the same tier. |
| Locale equivalence | EN and TR production runs completed with the same conditions. Both live switch directions changed the authority label and receipts during an in-flight dispatch. The snapshot, run, carrier, queue, and receipts kept their identities and values. All 12 tested Turkish glyphs were available. |
| Save and replay | An incomplete schema-1 save locked the physical fixture. Recording MB06 completion unlocked it. Replays advanced the cursor, reset attempt and receipt IDs, and retained CC01 completion. A completed return and an unfinished replay return both reopened the completed Module Bay hub. Locale and cursor reloaded from disk. |
| Module Bay | A fresh schema-1 save completed MB01 through MB06 by the existing first-person route, persisted all six flags and cursors, and reopened the completed MB01 display with its offline telemetry queued. The existing isolated MB06 API regression also matched all four sessions and closed them. |
| CC01 offline transport | Each world-only run retained 102 events through the scene change. Replay return retained its own queue. An unfinished window close recorded the exit with 16 pending events. The offline queue is in memory and ends with the process. |
| CC01 isolated API | The production router matched UUIDs, indices, types, mission IDs, and full metadata for 123 completion/replay transition events, 17 replay/return events, 16 unfinished window-exit events, and 102 completed-return events. All four sessions closed with zero pending or quarantined events. |
| CC02–CC06 | The catalog reserves their IDs. They have no scene or entry path. |

## Rendered performance

Godot 4.7.2 on Windows, Mobile Vulkan on AMD Radeon Graphics. Resolution 1280 × 720, VSync disabled. Ranges are per-state mean FPS across the runs that sampled the state. The probe sampled each state for 0.25 seconds, with two supported runs and four world-only runs.

| State | Mean FPS range | Peak visible draw calls |
| --- | ---: | ---: |
| Idle | 148.0–178.9 | 81 |
| Carrier movement | 127.5–174.4 | 81 |
| Return loop | 217.5–378.5 | 81 |
| Handover | 206.3–359.7 | 72 |
| Scanner | 210.5–255.8 | 60 |
| AI area active | 183.7–285.9 | 47 |
| Full input queue | 148.2–186.0 | 81 |
| Completion payoff | 277.9–352.5 | 72 |

The busiest queue has four logical carriers and one animated carrier mesh. The runs emitted the existing seven-texture-RID warning on shutdown after returning through the Module Bay hub. The isolated environment also emitted a Windows root certificate store warning. The verified local API used HTTP.

## Blind baseline

Counts are releases. All simulated strategies can eventually finish with recoverable returns.

| Layout | Evidence-led | Alternate after success, opposite on return | Repeat after success, opposite on return |
| --- | ---: | ---: | ---: |
| A | 8 | 10 | 13 |
| B | 8 | 13 | 10 |
| C | 8 | 11 | 12 |
| D | 8 | 9 | 14 |

The exhaustive fixed-sequence check found no universal sequence of 8–11 releases. At 12 releases there are 46. Each manifest contains two agreement and two conflict carriers, and two accepted deliveries per lane. At handover the correct response repeats in two layouts and switches in two. Both lane conditions also occur under a repeated policy.

The authority cue changes with the routing rule in every layout. CC01 therefore cannot isolate cue switching from task-rule switching. The blind baseline measures simulated action counts.

## Human playtest risks

All ten remain open. Verify whether first-time players identify Rule A, interpret the handover as a protocol change, notice that a different tag now governs, read both tags, learn from a return, avoid routinely retrying the opposite lane, understand retained receipts, explain the rule change after completion, and understand the Turkish wording at ages 11–14. Target-school-PC performance remains pending. Automated walkthroughs cover observable behavior and presentation.

**CONDITIONAL GO** for CC01. Technical verification passed. Human comprehension and target-school-PC performance remain open.
