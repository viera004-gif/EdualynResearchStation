# MB06 Phase 2 standalone transfer gallery

Open `res://scenes/main/auxiliary_transfer_greybox.tscn` directly in Godot 4.7.2 or launch it with:

```text
--path . res://scenes/main/auxiliary_transfer_greybox.tscn -- --mb06-family=A --mb06-record-trace
```

Use B or C to select the other deterministic starts. Family codes are developer arguments and raw metadata. WASD moves, the mouse looks, F operates or inspects the targeted fixture, and Esc releases the pointer. The optional trace flag writes a run-scoped JSON trace in `.cache/mb06_phase2` at completion and on normal window close.

## World evidence

- Primary is on the left, Auxiliary and useful support on the right, and transfer controls in the center. A side aisle passes the console to the two critical machines and the receipt bank.
- Primary has independent bus and reference witnesses. The broad supply route and local load markers can stay on Primary while the small reference flag drops and its reference line extinguishes. The reference uses a short high cue. The lower Auxiliary trip cue follows demand acceptance and weak support.
- A working Auxiliary impeller indicates startup. The separate pilot wheel and branch light indicate limited demand. Useful support and sustained full output each have their own witnesses. The pilot remains readable in its own retained receipt.
- Circulation and diagnostic control each have a moving operation witness, a mechanical PRI/G/AUX source flag, and an illuminated guard witness. The guard rail runs around the transfer cabinet toward both loads. The flag and count at the cabinet distinguish one load, both loads, available idle, and refusal.
- The reference selector, guard switch, support regulator, compatibility control, and selected load control can be changed while a test displays its frozen result. The next launch uses the updated settings. The current/previous stamps reflect the control revision. Pilot, handoff, and full-service receipts each show identity, mode, load set, reference, compatibility, Auxiliary output, support, guard result, and both final load owners.
- A refused Primary isolation visibly throws and releases the handle. The cabinet lists which load still uses Primary. Successful isolation opens its witness. A separate manual full-service command verifies both load owners and steady support under the unchanged Phase 1 completion gate.

## Rendered first-person matrix

```text
--log-file .cache/mb06_gallery.log --path . --script res://verification/mb06_phase2/gallery_probe.gd -- --mb06-family=A
```

Repeat for B and C. Use `--mb06-family=C --mb06-support-first` for the second C recovery path. The probe uses actual first-person motion from entry and through the side passage in A. Other approaches use fixed first-person positions for reproducible tests. Controls are operated through camera targeting and interaction input. The probe exports viewport PNGs, raw traces, and short Mobile Vulkan performance samples in `.cache/mb06_phase2`.

| Run | What the rendered walk verifies |
|---|---|
| A | Startup, visible compatibility refusal and spring return, previous pilot receipt, successful limited pilot, wrong isolated mode refusal, split load ownership and early isolation refusal, transfer of the other load, safe isolation and fresh commissioning |
| B | Limited pilot, critical demand visibly accepted with valid reference, support drop, both guard witnesses active, and rollback to Primary. Five physical edits during a second handoff leave the frozen receipt intact; the next attempt uses the edits. Correct support and clear protection lead to full service. |
| C reference-first | Primary reference drops while Primary still carries both loads and Auxiliary runs. A compatibility edit reproduces the loss. Isolated mode proves limited demand, then exposes the remaining support fault. Correcting it permits transfer, isolation and commissioning. |
| C support-first | Support is inspected and corrected first. Primary’s reference still drops under the probe. An isolated pilot and full handoff then hold, followed by isolation and fresh commissioning. |

Visual proof files include `A_02_compatibility_refused.png`, `A_03_split_load_ownership.png`, `B_02_demand_accepted.png`, `B_03_output_drop_guard.png`, `C_02_reference_drop_primary_holds.png`, and each run’s `04_final_auxiliary_service.png`.

The raw trace retains the Phase 1 contract. Phase 2 adds first/subsequent approach zones and ordered presentation witnesses correlated by test UUID, previous UUID, frozen revision, and mode. The probe reconstructs authoritative per-load source changes and checks the presentation and resolved outcome against the same attempt. Telemetry contains no psychological scores.

No catalog entry, save schema, production scene, support tool, or server integration is used by the standalone gallery. The Phase 1 lock and model probes remain applicable. Phase 2 fixed a retained-read freshness bug in which the stored flag could hide a later revision change. A model assertion and a physical receipt check now cover it.

## Observed Windows results

The four walks passed 356 checks with no failures. Their traces contain 23 test results, 74 ordered presentation witnesses, and one completion per run. The MB06 headless model passed 1,893 checks. The existing MB05 model and both MB04 headless model probes also passed. The production catalog still rejects MB06 after MB05 completion.

Short 1280×720 samples on the Windows AMD Radeon verification PC with Godot 4.7.2, Mobile Vulkan, and VSync disabled:

| State | Mean FPS range | Peak visible draws |
|---|---:|---:|
| Idle | 330.7–360.1 | 130 |
| Auxiliary startup | 305.0–309.8 | 74 |
| Pilot | 281.3–331.6 | 112 |
| Compatibility refusal | 313.9 | 111 |
| Guarded fallback | 345.8 | 132 |
| Both critical loads moving | 310.3–327.6 | 38 |
| Full transfer | 322.8–325.5 | 114 |
| Final commissioning | 263.7–325.9 | 112 |

First-time cue interpretation and target-school-PC performance remain untested. The scripted walkthroughs verify the presence of the cues and the ability to complete through the physical controls alone.
