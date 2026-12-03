# CC02 Phase 1 verification

Receiver Reassignment is a standalone Control Core dispatch sub-sector. Walk with **WASD**, aim with the mouse, and press **F** to inspect an assignment, select a lane, release a carrier, or browse a receipt. The objective is to restore flow across both receivers after their assignments swap. Each dispatch can be planned at the player's pace.

## Run the greybox

Use the Godot 4.7.2 console executable from the project root.

| Check | Arguments |
| --- | --- |
| Standalone play | `--path . res://scenes/labs/cc02_receiver_reassignment.tscn -- --cc02-layout=relay_a` |
| Standalone play with raw trace | Add `--cc02-record-trace` after the argument separator. The local trace is written on completion or window close. |
| Deterministic model and baselines | `--headless --path . --script res://verification/cc02_phase1/model_probe.gd` |
| Rendered verification | `--path . --script res://verification/cc02_phase1/render_probe.gd -- --cc02-layout=relay_a` |

Run the rendered probe once per layout from `relay_a` to `relay_d`. It walks the floor and uses real first-person rays and interaction input. It reads the carrier class and receiver assignments from the displayed world text. Camera positions are fixed for repeatable captures. Profiles, screenshots, traces, and the model report are under `.cache/cc02_phase1`.

## Operational behavior

Service Class is a constant in the CC02 model, and the physical criterion plate stays in place. Mapping A assigns Distribution to Left and Monitoring to Right. Six initial deliveries clear Manifest A. The queue pauses as the two class assignment cards cross the overhead rail and a short signal plays. Health indicators remain online. Mapping B assigns Monitoring to Left and Distribution to Right. The queue then stages Manifest B.

An outdated lane choice returns the carrier. The current receipt and receiver witness identify Service Class and the receiver's new assignment. The return path brings the same carrier back to the cradle and leaves the selector where the player put it. The previous panel is explicitly marked PREVIOUS and initially shows an accepted revision-1 receipt for the first staged revision-2 class. The current panel and previous panel browse their respective revisions. Receipts retain their original values and linked attempt IDs.

The launch freezes its carrier, criterion, mapping revision, selected lane, and assignment. The model disallows a dispatch during a return or reassignment and disallows reassignment in flight. The evaluation function resolves frozen data even when called again after the mapping changes. Completion requires Mapping B, positive deliveries to both receivers under Mapping B, exhausted staging and queue, and no active attempt or return.

## Layout balance and scientific distinction

D and M stand for Distribution and Monitoring. An arrow separates the manifests.

| Layout | Service classes | Correct lanes | Boundary |
| --- | --- | --- | --- |
| A | MMDDDM → MMDDMD | RRLLLR → LLRRLR | Same class (Monitoring), lane switch |
| B | DMMMDD → DMMMDD | LRRRLL → RLLLRR | Same class (Distribution), lane switch |
| C | DDMMDM → DDMMMD | LLRRLR → RRLLLR | Class switch, lane repeat |
| D | MMMDDD → MDDMDM | RRRLLL → LRRLRL | Class switch, lane repeat |

Every manifest includes three of each class and lane, and includes both lane repeats and switches. The defining CC02 contrast is a reversal of the receiver mapping while Service Class stays active. The CC01 reference changes from Origin to Service Class and uses each criterion's structurally fixed mapping. The same-class boundary necessarily changes the correct lane in a two-class, two-lane reversal. Lane repeats at reversal require a class change, so this layout set does not independently isolate stimulus changes, receiver-cue changes, and motor response changes. The moving cards also always coincide with the reversal.

Working-memory support comes from the carrier tag, fixed criterion sign, both current assignment cards, and the retained receipt pair. The moving cards and changed queue could still be read as a new rule or new kind of carrier by a first-time player. Human interpretation remains open.

## Blind baselines

Cells show releases / returns / unnecessary handling cycles / control actions. One lane selection and one release count as two control actions. Evidence-led routing assumes the visible plates are read correctly. Strict repeat starts on Left and retries the previous successful lane even after a refusal. Its 36-release limit applies only to the verification probe.

| Strategy | A | B | C | D |
| --- | --- | --- | --- | --- |
| Evidence-led | 12/0/0/24 | 12/0/0/24 | 12/0/0/24 | 12/0/0/24 |
| Strict previous successful lane | 36/36/36/72, stalled | 36/35/35/72, stalled | 36/34/34/72, stalled | 36/36/36/72, stalled |
| Previous success, opposite after return | 19/7/7/38 | 17/5/5/34 | 17/5/5/34 | 18/6/6/36 |
| Alternate each release | 18/6/6/36 | 18/6/6/36 | 18/6/6/36 | 19/7/7/38 |
| Old mapping, opposite after return | 18/6/6/36 | 18/6/6/36 | 18/6/6/36 | 18/6/6/36 |
| Start each carrier Left, opposite after return | 18/6/6/36 | 18/6/6/36 | 18/6/6/36 | 18/6/6/36 |

An exhaustive search over lane commands found zero universal fixed sequences of 12–17 releases. The shortest length is 18, with 61 sequences. These are action counts, and recoverable blind play can still finish.

## Technical results

The model suite passed 240 checks. The unchanged CC01 model suite passed its 51 checks. The production catalog still reserves CC02 and provides no entry even with MB06 complete. A SHA-256 comparison covers 773 pre-existing workspace files including the in-progress CC01 changes. StudentPlanner data was outside the changes.

Raw events contain stable run, layout, carrier and linked attempt IDs, Service Class, mapping revisions and change, assignments, cue presentation and explicit inspection, diverter selection, release snapshots, receiver result, return, queue state, and completion. An inspection event records an interaction. Repeated outdated choices can be reconstructed from the launches and receipts. No psychological scoring or comprehension inference is implemented.

## Rendered results and performance

All four rendered walkthroughs passed 136 checks each. Each run produced 149 raw events, including 15 launches, three informative returns on the same post-reassignment carrier, and 12 accepted deliveries. Every run completed with both receivers serving Mapping B, with zero Scanner and AI events. Seven captures per layout cover Mapping A acceptance, moving and latched assignment cards, refusal, the same carrier back in the cradle, successful retry, and restored flow.

Windows, Godot 4.7.2, Mobile Vulkan on AMD Radeon Graphics, 1280 × 720 with VSync off. These are per-state mean FPS ranges across four short samples and the maximum visible draw count. Target-school-PC testing remains pending.

| State | Mean FPS range | Peak visible draw calls |
| --- | ---: | ---: |
| Idle | 172.6–173.5 | 74 |
| Carrier movement | 173.3–331.3 | 74 |
| Reassignment | 344.9–365.6 | 64 |
| Rejection | 319.5–372.9 | 74 |
| Return loop | 303.1–374.1 | 74 |
| Busiest queue | 171.2–174.2 | 74 |
| Completion | 314.9–376.9 | 64 |

## Remaining human playtest risks

First-time players still need to demonstrate that they establish Mapping A, read the swap as receiver reassignment with the same criterion, understand the old-assignment refusal and previous receipt, and recover using world evidence. Whether six initial dispatches establish a meaningful mapping, whether blind retry remains tempting for students, and target-school-PC performance also remain unverified.

**Conditional GO for Phase 2.** Technical verification passed. Human interpretation and target-school-PC performance remain open.
