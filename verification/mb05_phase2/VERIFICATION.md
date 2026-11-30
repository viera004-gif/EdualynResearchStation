# MB05 Phase 2 standalone greybox

Open `res://scenes/main/dual_system_failure_greybox.tscn` in Godot 4.7.2 or pass it as the scene on the command line. Use Mobile Vulkan to reproduce the rendered walkthroughs. Each launch starts a new local run.

```text
--path . res://scenes/main/dual_system_failure_greybox.tscn -- --mb05-family=A --mb05-record-trace
```

Replace A with B or C to select the other starting configurations. The selector is a developer launch argument. Use WASD to move, mouse to look, F to operate or inspect the targeted fixture, and Esc to release the pointer. The optional trace flag writes a run-scoped JSON file in `.cache/mb05_phase2` at completion and on a normal window close.

## Physical evidence

- The feeder and pump face the entrance on either side of a central aisle. The floor-level power cable connects the feeder to the pump. The coolant return line runs from the manifold to the drive at the far end.
- A's MAIN witness blade releases with a short metallic snap. C's blade holds while the separate outgoing flag drops, the cable extinguishes, and a lower trip sound plays. The same two physical witnesses remain latched after the test. MAIN is a broad bus and AUXILIARY uses paired runs with separate selector markings and a pump-only or pump-and-drive plate.
- The impeller visibly starts and turns while supplied. The bypass and drive return illuminate separately. The useful-return column remains low with diversion even when the pump sustains operation. A separate mechanical permit pin serves the drive.
- The protection latch lifts on reset and falls back without a thermal permit. The drive selector cycles parked, isolated, and service. The commissioning lever proves linked load with the model's fresh-test gate. The drive rotor and sector service indication remain active at completion.
- Cabinet receipts retain route, contact and outgoing result. Cooling receipts retain response, sustained behavior and useful return. Drive receipts retain permit, protection, and load outcome. All carry the test number, mode and current or previous status. Physical flags and receipts describe the test while the cable, impeller and return column indicate live state between tests.

The controller previews an immutable copy of the active model snapshot for presentation, then resolves that same snapshot when the sequence ends. Revisions changed during a test apply to the next launch. Discrete raw events include approach zones, inspections, control operations, ordered consequences with the frozen test identity, result and freshness, stabilization, and standalone completion. The sequence and model events are exported together. The scene uses no production session, progression cursor, or save data.

## Rendered walkthroughs

```text
--log-file .cache/mb05_gallery.log --path . --script res://verification/mb05_phase2/gallery_probe.gd -- --mb05-family=A
```

Repeat for B and C, then use `--mb05-family=C --mb05-cooling-first` for C's alternate recovery order. The probe walks with movement input, aims the first-person camera, and operates fixtures through the interaction input and raycast. It captures viewport PNGs, profiles and raw event traces into `.cache/mb05_phase2`.

| Run | Verified progression through the room |
|---|---|
| A | Feeder inspection, demand test, released blade and dropped outgoing flag, pump restart with transient return, pump-only AUXILIARY commissioning rejection, MAIN reseat, local circulation, fresh commissioning |
| B | Manifold inspection, sustained pump and diverted return, early reset springs back, route transfer retains healthy MAIN evidence, bypass correction, pump-only rejection with a valid permit, MAIN restoration, isolation rejection with healthy equipment, fresh commissioning |
| C | MAIN blade stays seated while outgoing drops, actual contact reseat reproduces the drop, drive-rated AUXILIARY restores sustained pumping, diversion remains and power-only commissioning fails, bypass correction, fresh commissioning |
| C cooling first | Coolant correction increases initial return and MAIN still drops. Reseated MAIN with corrected bypass fails commissioning. AUXILIARY transfer restores supply and a fresh linked test passes. |

The physical distinction is captured from the feeder approach in `A_02_cabinet_witness.png` and `C_02_cabinet_witness.png`. Other screenshots cover entry, local recovery, wrong-route or thermal behavior, and linked service. Short performance samples use the rendered viewport with VSync disabled and describe the verification machine.

## Observed results

The four rendered walks passed 467 checks in total. Their traces contain 20 test results with 204 ordered physical consequences and one standalone completion per run. A and B confirmed MAIN. Both C walks confirmed AUXILIARY. The earlier MB05 model probe passed all 1,492 checks, including the production catalog lock. Both existing MB04 headless model probes passed.

The AMD Radeon verification machine ran Godot 4.7.2 Mobile Vulkan at 1280×720. The ranges below are sample means across the applicable walks. Peak draw calls are visible draw calls.

| State | Mean FPS | Peak draw calls |
|---|---:|---:|
| Idle | 381.7–391.3 | 89 |
| Feeder failure | 299.4–327.0 | 57 |
| Sustained pump | 314.8 | 82 |
| Cooling diversion | 331.1 | 58 |
| Linked commissioning | 276.9–288.8 | 27 |

First-time interpretation and classroom-hardware performance were outside this automated run.
