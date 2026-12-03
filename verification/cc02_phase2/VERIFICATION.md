# CC02 Phase 2 production verification

Complete CC01 and use the CC02 fixture at the back of its dispatch sector. CC01 completion unlocks that fixture and the player chooses when to enter. In CC02 use **WASD** and the mouse to move and look, **F** to interact, **E** to scan the focused evidence, and **L** to switch between Turkish and English. AI Help, replay, and return use physical fixtures. Return opens the existing Module Bay operations hub. Replay becomes available when the current CC02 run finishes.

## Production design

- `scenes/control_core/cc02.tscn` uses the Phase 1 reassignment model and gallery, with a Control Core palette, overhead structure and assignment rail, a visible carrier route, localized receipt stations, and a throughput indicator.
- Service Class remains the governing criterion. Distribution starts at the left receiver and Monitoring at the right. After Manifest A clears, dispatch pauses while the assignment cards cross. The Service Class sign stays fixed. Both receivers stay online. Monitoring then goes left and Distribution right. The latch and tone mark the start of the second backlog.
- Refusal reports the receiving assignment and returns the same carrier without moving the diverter. Frozen releases and retained receipts keep the original revision, selected lane, carrier class, receiver assignment, evaluated criterion, outcome, and linked attempts. The previous panel remains available after reassignment.
- Scanner reads Service Class, the fixed criterion, each current receiver assignment, or the visible receipt. Repeats use semantic state, including across a language change. AI L1 prompts comparison. L2 needs an inspected receipt from the current revision. L3 needs observed accepted receipts for the same class under different revisions and receivers. The model and its completion predicate are independent of both aids.
- Completion is gated by Mapping B, a cleared post-reassignment backlog, accepted traffic at both receivers, and an empty staging/return path. Both lanes show steady flow, the return belt dims, the meter rises, and a short local tone marks CC02 complete.
- The CC02 catalog entry declares CC01 as its prerequisite. The existing shared save retains schema 1 and adds optional `cc02_completed`, `cc02_cursor`, and `cc02_last_entry_replay` fields inside `control_core`. The CC01 cursor stays independent and the four CC02 layout IDs remain internal. The shared locale is saved as before. An in-room replay or an entry after a previously completed CC02 run is tagged as replay.
- Shared integration touches the catalog, locale manifest, and additive save fields. CC01 adds the entry fixture and its scene handoff. MB01–MB06 intervention files and routing logic are unchanged. CC03–CC06 remain reserved.
- The chapter adapter forwards Phase 1 raw events through the existing station transport alongside lifecycle, locale, layout/cursor, replay, Scanner, and AI events. Offline events survive scene changes in memory. The queue has the existing process-lifetime limit.

## Reproduction

Use the Godot 4.7.2 console executable from the workspace root. Artifacts are written under `.cache/cc02_phase2`.

| Check | Arguments |
| --- | --- |
| Deterministic model and baseline | `--headless --path . --script res://verification/cc02_phase1/model_probe.gd` |
| World-only production | `--path . --script res://verification/cc02_phase2/production_probe.gd -- --locale=en --cursor=0 --case=world` |
| Production progression from a legacy Module Bay save | Use `--case=integration --locale=en --cursor=0`. The probe completes CC01 using the world cues. |
| Support, live language switching, and replay | Use `--case=supported`. Run in both languages. |
| Unfinished window exit | Use `--case=close`. |
| Full Module Bay run | `--path . --script res://verification/mb06_phase3/full_chain_probe.gd -- --verify --verify-mb02-refinement --locale=en --coolant-config=C --progress-file=res://.cache/cc02_phase2/mb_chain_save.json --api-base=http://127.0.0.1:1/api/v2/research-station` |

Run `verification/cc02_phase2/verify_transport.py` using the StudentPlanner Python environment and the Godot console executable as its only argument. It starts the same production API router against a temporary database with a synthetic roster.

## Scientific limits

CC01 changes the criterion. CC02 keeps the Service Class sign and criterion fixed, changes the mapping revision, and updates the assignment cards. Its Scanner reports the assigned class. With two classes and two lanes, two same-class boundary layouts require a motor switch and two changed-class boundaries permit a motor repeat. The cue movement coincides with reassignment. The cue or new backlog could still be read as a new criterion or a disruption by a first-time player.

The production model baseline passed 240 checks. Evidence-led play took 12 releases in every layout. Completing blind methods took 17–19, including the old mapping followed by an opposite-lane retry at 18. Strict reuse of the previous successful lane stalled. No fixed sequence of 12–17 releases cleared all four layouts. The shortest universal length was 18 with 61 fixed sequences.

## Rendered and production results

| Check | Observed result |
| --- | --- |
| World-only | A and C in EN, B and D in TR. All four completed with zero Scanner and AI events. Each run retained 154 transported events offline. |
| Repeated old mapping | Three consecutive releases after reassignment were rejected in each layout. Each returned the same carrier, kept the diverter position and recorded Service Class and the current assignment. A player-selected retry succeeded. |
| Supported | EN and TR exercised all Scanner targets, unchanged repeats, and the L1/L2/L3 gates. Each supported run logged nine scans and eight AI requests/deliveries, with tiers 1, 1, 1, 1, 2, 2, 3, 3. |
| Locale | Both live switch directions updated the visible world text within a frozen release, with identical carrier, layout, mapping revision, queue, receipts and attempt evidence. All 12 tested Turkish glyphs were present. Rendered receipts, cards and support labels fit. |
| Progression and replay | A legacy schema-1 MB save loaded, the MB06 fixture entered CC01, and the CC02 fixture refused interaction while CC01 was incomplete. Completing CC01 unlocked CC02 in place. The fixture then entered CC02. Completion, locale, independent cursors and replay flag reloaded. Replay wrapped from D to A with fresh run, receipt and attempt IDs. |
| Earlier chapter regression | The rendered MB01–MB06 chain completed from a fresh schema-1 save and returned to the completed hub. The 51-check CC01 deterministic regression passed. The CC01 progression test completed the existing Origin → Service Class dispatch, then manually entered CC02 with its outgoing evidence queued. An integrity comparison of 134 earlier scene, script, config and locale files found no unexpected changes outside the documented shared integration files. |
| Offline | Scene entry, completed return and unfinished replay return retained their queued evidence. The unfinished window-close trace retained its exit event and 20 pending events until shutdown. |
| Isolated API | The production router matched UUIDs, indices, types, mission IDs and full metadata for 181 completion/replay events, 18 unfinished replay return events, 20 unfinished window-exit events and 154 completed return events. All four sessions closed with zero pending or quarantined events. |

Windows, Godot 4.7.2 Mobile Vulkan on AMD Radeon Graphics, 1280 × 720, VSync disabled. Figures are ranges of per-state mean FPS from the short rendered samples and the peak visible draw count. The test used four world-only and two supported walkthroughs. The existing seven-texture-RID shutdown warning was observed after returning to the Module Bay hub.

| State | Mean FPS range | Peak visible draw calls |
| --- | ---: | ---: |
| Idle | 168.8–325.3 | 91 |
| Carrier movement | 165.7–368.0 | 91 |
| Reassignment | 304.2–388.7 | 81 |
| Rejection | 343.8–374.8 | 91 |
| Return loop | 339.5–360.8 | 91 |
| Scanner | 317.4–327.8 | 61 |
| AI area | 318.0–330.6 | 65 |
| Busiest queue | 162.3–359.0 | 91 |
| Completion | 346.8–386.8 | 81 |

## Human validation

Human testing is postponed. All ten items remain open.

1. Players establish Mapping A.
2. Players understand Service Class stays active.
3. Players interpret the event as receiver reassignment.
4. Players use the moving assignment cards.
5. Players learn from rejection.
6. Players use PREVIOUS receipts.
7. Players avoid blind opposite-lane retry as their default.
8. Players can explain the mapping reversal afterward.
9. The Turkish wording is clear to ages 11–14.
10. Performance on target school PCs meets the usage needs.

**Conditional GO for completing CC02.** Human comprehension and performance on target hardware remain open.
