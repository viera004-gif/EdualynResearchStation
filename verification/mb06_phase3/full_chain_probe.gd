extends "res://verification/mb06_phase3/chapter_probe.gd"

const BootProbe := preload("res://verification/mb01_experience/playthrough.gd")
const CoolantProbe := preload("res://verification/phase2c/coolant_probe.gd")
const OPS_04 := Vector3(-3.5, .04, 1.20)
const ROUTER := Vector3(-2.65, 0, 1.92)
const FEEDER_05 := Vector3(-2.60, 0, .72)
const COOLING_05 := Vector3(2.60, 0, .72)
const DRIVE_05 := Vector3(0, 0, -2.53)

func run() -> void:
	create_timer(240).timeout.connect(func(): quit(3))
	run_name = "full_chain"
	root.size = Vector2i(1280, 720)
	var program := Program.new()
	program.name = "ModuleBayProgram"
	program.save_path = path("progress.json")
	var fixture := FileAccess.open(program.save_path, FileAccess.WRITE)
	fixture.store_string('{"schema_version": 1, "completed": []}')
	fixture.close()
	program.configure()
	root.add_child(program)
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	var boot := BootProbe.new()
	await boot.run(current_scene)
	check(not boot.failed and current_scene.definition.data.slot == "MB03", "MB01 and MB02 completed via physical chapter entries")
	if boot.failed or current_scene.definition.data.slot != "MB03":
		quit(1)
		return
	world = current_scene
	var coolant := CoolantProbe.new()
	coolant.bay = world
	if world.language_selector.opened:
		await tap("language")
	await coolant.adjust(world.regulator, 1)
	await coolant.adjust(world.primary, 1)
	await pause(8.5)
	check(not coolant.failed and world.phase == world.Phase.COMPLETE and program.available("MB04"), "MB03 completed and unlocked MB04")
	var outgoing = world.telemetry
	await position_at(OPS_04)
	var board: Node3D = world.operations_console
	await aim(board.global_position + Vector3(0, 1.51, .18))
	check(world.player.target() == board, "MB03 ray reaches MB04 console")
	await tap("interact")
	await pause(.45)
	if not entered("MB04", outgoing):
		return
	await fixture_at("TEST_LEVER", ROUTER)
	await pause(1.8)
	await fixture_at("MEASUREMENT_TAP", Vector3(1.38, 0, -.74))
	await fixture_at("TEST_LEVER", ROUTER)
	await pause(1.8)
	check(world.service_confirmed and program.available("MB05"), "MB04 completed and unlocked MB05")
	outgoing = world.telemetry
	await fixture_at("ENTER_MB05", Vector3(.26, 0, 3.60))
	await pause(.45)
	if not entered("MB05", outgoing):
		return
	await fixture_at("enter_mb06", Vector3(1.55, 0, 4.72))
	check(current_scene == world and not program.available("MB06"), "MB05 operations fixture refuses locked MB06")
	await fixture_at("feeder_load", FEEDER_05)
	await wait_done()
	await fixture_at("contact", FEEDER_05)
	await fixture_at("pump_restart", COOLING_05)
	await wait_done()
	while world.model.state().drive_mode != "service":
		await fixture_at("drive_mode", DRIVE_05)
		if failed:
			quit(1)
			return
	await fixture_at("reset", DRIVE_05)
	await pause(.34)
	await fixture_at("linked_load", DRIVE_05)
	await wait_done()
	await pause(.85)
	check(world.completed and program.available("MB06"), "MB05 linked service opens MB06")
	outgoing = world.telemetry
	await fixture_at("enter_mb06", Vector3(1.55, 0, 4.72))
	await pause(.45)
	if not entered("MB06", outgoing):
		return
	check(world.start_family == "A" and world.localization.locale == program.locale
		and world.telemetry.archive.front().metadata.source_slot == "MB05", "MB06 rotates and inherits locale and source slot")
	await verify_a()
	await finish_transfer()
	check(program.completed == ["MB01", "MB02", "MB03", "MB04", "MB05", "MB06"]
		and program.module_bay_completed(), "all six chapter completions persisted in order")
	check(program.configuration_cursors.MB04 == 1 and program.configuration_cursors.MB05 == 1
		and program.configuration_cursors.MB06 == 1, "MB04 to MB06 cursors saved through full chain")
	outgoing = world.telemetry
	await use("return_ops")
	await pause(.45)
	if not entered("MB01", outgoing):
		return
	check(world.program.module_bay_completed() and world.operations_console.screen.text == world.localization.text("mb06.ops.hub"),
		"return to MB01 displays Module Bay completion")
	quit(1 if failed else 0)

func entered(slot: String, outgoing: Node) -> bool:
	world = current_scene
	check(world.definition.data.slot == slot and outgoing.finished and outgoing.detached
		and not outgoing.pending.is_empty(), "entered " + slot + " with previous offline telemetry retained")
	if failed:
		quit(1)
	return not failed

func fixture_at(id: String, at: Vector3) -> void:
	await position_at(at)
	await press(id)

func tap(action: String) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)
	await process_frame
	event = InputEventAction.new()
	event.action = action
	Input.parse_input_event(event)
	await process_frame
