# MB05 production chapter verification

Use Godot 4.7.2 with the project’s Mobile Vulkan renderer. In normal progression, complete MB04 and operate its **05** console. Return from MB05 with the **04** console. The next MB05 entry advances its own persisted configuration cursor. The standalone Phase 2 scene remains available for diagnostics.

Use WASD and the mouse to navigate, F to use the focused fixture, L to change language, and Q to put down the Scanner. When carrying the Scanner, left click a hardware witness and hold it in view through acquisition.

## Bilingual production matrix

Run from the repository root with the Godot console executable and the following arguments:

```text
--log-file .cache/mb05_p3_en.log --path . --script res://verification/mb05_phase3/chapter_probe.gd -- --locale=en --progress-file=res://.cache/mb05_p3_en_progress.json
```

Repeat with `--locale=tr` and a separate progress filename. The probe creates a schema-1 fixture without cursors under `.cache`. It exercises the locked and available console, actual movement from entry, and successful physical interaction through first-person raycasts. Fixed approach positions keep the matrix reproducible. It runs A/B/C world-only, then A/B/C with support, returns to MB04 after every run, verifies the reloaded save, and exports artifacts under `.cache/mb05_phase3`.

- The production geometry keeps the Phase 2 blade and outgoing flag physically independent. A has a short release snap. C keeps the blade seated and drops the outgoing flag and route output with a lower trip cue.
- An active pump and diverted flow can coexist. The return gauge and permit pin report whether coolant reached the drive. Commissioning requires the original fresh linked-load gate and starts the protected and linked machinery with a staged service indication and station chord.
- The optional handheld Scanner reports an observation for the targeted hardware. Identical evidence gives the localized unchanged message. The subdued diagnostic station can be ignored throughout.
- L1 asks for a comparison. L2 requires a completed current diagnostic test and an observation of one relevant subsystem. L3 requires power and cooling observations tied to the same current diagnostic receipt. Requests supply no observations. Each L2 and L3 message describes evidence or a relationship without a device setting, route instruction, or repair order.
- The local model remains the source of raw action, state, frozen test and receipt events. The production adapter adds entry source, cursor, replay, locale, support and exit events. Pendings detach on physical return. An ordinary window close gives the active session a bounded flush attempt. The existing in-memory offline queue survives scene transitions and does not survive a full application exit.

## Isolated API and legacy verification

`verify_transport.py` uses the sibling StudentPlanner Python environment and the existing synthetic router fixture. Pass the Godot console executable as its only argument. It starts the router on an ephemeral loopback port and uses a temporary database and a synthetic roster. It verifies acknowledgement, persisted event metadata, and session closure after return.

The MB05 model probe remains at `res://verification/mb05_phase1/model_probe.gd`. Its production check now verifies the MB04 prerequisite and MB06 lock. The existing MB04 Phase 3 probe likewise verifies the new unlock after MB04 completion. Earlier MB01–MB03 regression instructions remain in the [MB04 verification guide](../mb04_phase3/VERIFICATION.md).

## Observed Windows results

The English and Turkish production matrices each passed 268 checks. Together they cover six world-only and six supported completions. Both locale directions preserved the same test ID and restored the corresponding translated receipt. All supported runs delivered L1, L1, L1, L2, L2, L3, L3 and verified the unchanged Scanner response. The isolated API acknowledged and persisted all 98 events from its English supported run, including return, and closed the session.

The MB05 model passed all 1,493 checks. The MB01–MB03 rendered regression and the MB04 rendered matrix passed, as did both MB04 headless model probes. The two legacy rendered regressions issued Godot texture-RID warnings at shutdown.

Short 1280×720 samples on the Windows AMD Radeon verification PC with Mobile Vulkan and VSync disabled:

| State | Mean FPS range | Peak visible draws |
|---|---:|---:|
| Idle | 286.6–363.8 | 136 |
| A contact release | 285.7–319.2 | 92 |
| B cooling diversion | 265.2–321.9 | 88 |
| C outgoing drop | 314.9–334.2 | 92 |
| Pump and useful coolant return | 259.5–329.5 | 91 |
| Scanner acquisition | 290.7–338.1 | 93 |
| Linked commissioning | 248.0–336.1 | 45 |

## Human questions

Automated runs verify physical presentation, supported and support-free recoverability, and the completion gate. They do not establish whether first-time players distinguish A from C, compare feeder and pump behavior across the room, understand previous receipts, distinguish pump motion from useful return, or mistake local recovery for completion. Target-school-PC performance requires its own measurement.
