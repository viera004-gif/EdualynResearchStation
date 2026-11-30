# CC01 Phase 1 verification

The standalone scene is `res://scenes/labs/cc01_dispatch_greybox.tscn`. It uses the existing first-person camera and raycast interaction. Walk with WASD, aim with the mouse, and press F on the left/right selector, release handle, or inspection target. The left receipt panel supports inspection and the right panel browses earlier attempts. The chapter uses English greybox labels and includes no Scanner or AI.

## Reproduce

Run the Godot console executable from the project root.

| Check | Arguments |
| --- | --- |
| Manual play | `--path . res://scenes/labs/cc01_dispatch_greybox.tscn -- --cc01-layout=deck_a` |
| Deterministic model and boundary | `--headless --path . --script res://verification/cc01_phase1/model_probe.gd` |
| Rendered route, captures, trace, and profile | `--path . --script res://verification/cc01_phase1/render_probe.gd -- --cc01-layout=deck_a` |

The layout argument accepts `deck_a` through `deck_d`. Add `--cc01-record-trace` for a local trace export on completion or window close. The rendered probe writes artifacts under `.cache/cc01_phase1`. It checks walking, uses fixed camera placements for repeatable captures, and routes by reading the displayed carrier tags and receiver conditions. All dispatches use real first-person raycasts and input. The probe also deliberately replays the old mapping twice.

## Authored layouts

Each side of the handover contains all four combinations of origin and service class. North + Monitoring appears first in both manifests of every layout. It goes left under Origin and right under Service Class. The first manifest takes four accepted deliveries before the scheduled handover. The second is complete when its required carriers are delivered, both receivers have received traffic, and staging and return are clear.

| Layout | Correct lanes before → after | Boundary motor response |
| --- | --- | --- |
| A | L R R L → R L L R | Switch |
| B | L L R R → R R L L | Repeat |
| C | L R L R → R R L L | Repeat |
| D | L R R L → R L R L | Switch |

Both policy-repeat lane conditions also occur. The sole authority handover is accompanied by a distinct cue in every layout. This phase does not isolate a change of authority cue without a policy change.

## Baselines

Entries are releases / returns / extra handling cycles / control uses. One attempt uses a lane selection and a release. Simulated evidence-led routing assumes the displayed rule is read correctly. These are gameplay action counts rather than a comparison of human reading or completion time.

| Layout | Evidence-led | Alternate after success, opposite on return | Repeat successful lane, opposite on return |
| --- | --- | --- | --- |
| A | 8 / 0 / 0 / 16 | 10 / 2 / 2 / 20 | 13 / 5 / 5 / 26 |
| B | 8 / 0 / 0 / 16 | 13 / 5 / 5 / 26 | 10 / 2 / 2 / 20 |
| C | 8 / 0 / 0 / 16 | 11 / 3 / 3 / 22 | 12 / 4 / 4 / 24 |
| D | 8 / 0 / 0 / 16 | 9 / 1 / 1 / 18 | 14 / 6 / 6 / 28 |

All strategies completed all layouts. Two layouts alone admitted a common 10-release sequence. The four-layout matrix removes that shortcut. An exhaustive search found zero universal fixed sequences of 8, 9, 10, or 11 releases. At 12 releases, 46 fixed sequences cleared all four. This is an efficiency check with recoverable returns. It does not make blind completion impossible.

## Verification scope

The deterministic suite passed 51 checks. It checks both rule revisions, manifest balance, the handover release hold, frozen decision data, three repeated returns, an unchanged earlier receipt, and linked attempt IDs. The rendered probe verifies paired receipts, keeps both receiver lamps online throughout the handover, and shows the same tag pairing accepted under the new rule after a return.

Phase 1 telemetry stays chapter-local. The model and world produce raw events, and the rendered probe exports them as JSON. Cue presentation and explicit inspection are separate events. There is no psychological scoring or connection to StudentPlanner.

Pre/post SHA-256 checks matched 759 existing repository files. The model probe also confirms that a completed MB06 save does not expose CC01. Neither the normal catalog nor progression and save behavior was changed. CC02–CC06 remain outside this phase.

Each of four rendered walkthroughs passed 71 checks. Six captures per layout cover pre-handover tags, Origin acceptance, the turning vane, Service Class plates, the old-rule return, and Service Class acceptance. At 1280 × 720 with VSync disabled, Godot 4.7.2 Mobile Vulkan on Windows AMD Radeon Graphics produced the following short samples. The busiest queue has four logical carriers and one animated carrier mesh.

| State | Mean FPS range | Peak visible draws |
| --- | ---: | ---: |
| Idle | 393.4–400.3 | 49 |
| Carrier moving | 392.3–400.0 | 49 |
| Return loop | 385.4–394.6 | 49 |
| Handover | 380.9–397.7 | 42 |
| Full queue | 392.5–400.8 | 49 |

First-time players still need to show that they notice the changed criterion, distinguish the handover from a fault, use the two attributes consistently, learn from a returned carrier, and prefer evidence over blind retries. Desktop profiles do not establish school-PC performance.
