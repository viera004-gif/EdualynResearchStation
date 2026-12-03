extends "res://verification/cc02_phase1/render_probe.gd"

const Program := preload("res://scripts/program/module_bay_program.gd")
const PRODUCTION := "res://scenes/control_core/cc02.tscn"
const PRODUCTION_OUT := "res://.cache/cc02_phase2"
const HELP_POSITION := Vector3(-1.91, .04, 3.30)
const EXIT_POSITION := Vector3(1.94, .04, 3.24)

var program: Program
var session: Node
var cursor := 0
var locale_code := "en"
var mode := "world"
var supported := false
var online := false
var cc01_cursor := 3
var name_prefix := ""

func _open_sector() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cursor="):
			cursor = int(arg.get_slice("=", 1))
		if arg.begins_with("--locale="):
			locale_code = arg.get_slice("=", 1)
		if arg.begins_with("--case="):
			mode = arg.get_slice("=", 1)
	supported = mode == "supported"
	online = "--online" in OS.get_cmdline_user_args()
	name_prefix = "%s_%d_%s%s" % [locale_code, cursor, mode, "_online" if online else ""]
	DirAccess.make_dir_recursive_absolute(PRODUCTION_OUT)
	program = Program.new()
	program.name = "ModuleBayProgram"
	program.save_path = path("save.json")
	var file := FileAccess.open(program.save_path, FileAccess.WRITE)
	var save := {"schema_version": 1, "completed": ["MB01", "MB02", "MB03", "MB04", "MB05", "MB06"], "locale": locale_code}
	if mode != "integration":
		save.control_core = {"cc01_completed": true, "cursor": cc01_cursor, "cc02_cursor": cursor}
	file.store_string(JSON.stringify(save))
	file.close()
	program.configure()
	root.add_child(program)
	if mode == "integration":
		await _complete_cc01_and_enter()
	else:
		check(program.cc02_available(), "completed CC01 save unlocks CC02")
		program.entry_source = "CC01"
		change_scene_to_file(PRODUCTION)
		await scene_changed
	world = current_scene
	session = world.telemetry
	_watch(session, "chapter")
	check(world.scene_file_path == PRODUCTION and world.layout == world.Model.LAYOUTS.keys()[cursor]
		and program.cc02_cursor == cursor + 1 and program.control_core_cursor == cc01_cursor,
		"entry rotates the production CC02 cursor independently")
	check(not program.cc02_last_entry_replay and world.localization.locale == locale_code, "first entry persists locale and replay flag")

func _complete_cc01_and_enter() -> void:
	check(program.module_bay_completed() and program.control_core_available() and not program.cc02_available(),
		"legacy Module Bay save loads and leaves CC02 locked")
	var mb06: String = JSON.parse_string(FileAccess.get_file_as_string("res://config/missions/mb06.json")).scene
	change_scene_to_file(mb06)
	await scene_changed
	world = current_scene
	var outgoing := world
	var door: Area3D
	for child in world.get_children():
		if child is Area3D and child.get("id") == "control_core":
			door = child
	await place(Vector3(0, .04, 3.04))
	await aim(door.global_position)
	check(world.player.target() == door, "MB06 physical entry ray reaches CC01 fixture")
	await interact()
	await after_scene(outgoing)
	world = current_scene
	var cc01_session: Node = world.telemetry
	check(world.scene_file_path == program.control_core.chapter.scene,
		"MB06 enters production CC01")
	await place(Vector3(0, .04, 3.05))
	await press("cc02_entry")
	check(current_scene == world and not program.cc02_available(), "locked CC02 entry refuses interaction")
	await place(Vector3(0, .04, 1.68))
	for i in range(8):
		var plate: String = world.plates.left.text.get_slice("\n", 1)
		var condition := plate.get_slice(": ", 1).to_lower()
		var tags: PackedStringArray = world.carrier_tag.text.to_lower().split("\n")
		await release_to("left" if Array(tags).any(func(tag): return tag.ends_with(": " + condition)) else "right")
		await until_phase("complete" if i == 7 else "dispatch")
		if i == 3:
			check(world.model.authority == "service_class" and world.model.previous_authority == "origin"
				and world.vane.rotation.z < -.50, "production CC01 switches criterion")
	check(program.cc02_available() and current_scene == world, "CC01 completion unlocks CC02 without auto-launch")
	cc01_cursor = program.control_core_cursor
	outgoing = world
	await place(Vector3(0, .04, 3.05))
	await press("cc02_entry")
	await after_scene(outgoing)
	check(cc01_session.detached and cc01_session.finished and cc01_session.pending.size() == cc01_session.archive.size(),
		"CC01 transition keeps its offline evidence")

func _before_dispatch() -> void:
	if not supported:
		return
	await key_event(KEY_E)
	check(world.text_labels[world.scan_line][0] == "scan_carrier", "Scanner reads carrier class")
	await key_event(KEY_E)
	check(world.scan_line.text == world.word("scan_repeat"), "Scanner unchanged repeat")
	await place(Vector3(0, .04, -2.10))
	await scan_target("criterion", "scan_criterion")
	await place(Vector3(-2.0, .04, -2.22))
	await scan_target("receiver_left", "scan_receiver")
	await ask(1)
	await ask(1)
	await place(CONTROL)

func _early_exit() -> bool:
	if mode != "close":
		return false
	await release_to(read_lane())
	await until_phase("dispatch")
	check(not program.cc02_completed, "unfinished window exit leaves completion unset")
	root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	return true

func _after_reassignment() -> void:
	if not supported:
		return
	await place(Vector3(0, .04, -2.10))
	await scan_target("criterion", "scan_repeat")
	await place(Vector3(-2.0, .04, -2.22))
	await scan_target("receiver_left", "scan_receiver")
	await place(Vector3(1.85, .04, 1.70))
	await scan_target("receipt_previous", "scan_receipt")
	await ask(1)

func _during_first_old_release() -> void:
	if not supported:
		return
	var before_state: Dictionary = world.model.state()
	var before_receipts: Array = world.model.receipts.duplicate(true)
	var before_release: Dictionary = world.model.events.filter(
		func(event): return event.event_type == "carrier_released").back().data
	for i in range(2):
		var original: String = world.localization.locale
		var sign_text: String = world.authority_label.text
		var old_receipt: String = world.receipt_previous.text
		await key_event(KEY_L)
		check(world.localization.locale != original and world.authority_label.text != sign_text
			and world.receipt_previous.text != old_receipt, "live switch repaints world evidence")
		check(world.model.state() == before_state and world.model.receipts == before_receipts
			and world.model.events.filter(func(event): return event.event_type == "carrier_released").back().data == before_release,
			"live switch preserves carrier, layout, revision, queue, receipt and in-flight snapshot")
	check(world.localization.locale == locale_code, "round-trip locale restored")
	for glyph in "ÇĞİÖŞÜçğıöşü":
		check(ThemeDB.fallback_font.has_char(glyph.unicode_at(0)), "fallback glyph " + glyph)

func _after_first_return() -> void:
	if not supported:
		return
	await ask(1)
	await place(Vector3(-1.90, .04, 1.70))
	await scan_target("receipt_current", "scan_receipt")
	await sample("scanner", .45)
	await capture("08_scanner")
	await ask(2)
	await ask(2)

func _after_retry() -> void:
	if not supported:
		return
	await place(Vector3(-1.90, .04, 1.70))
	# Observe the accepted retry without advancing the receipt display.
	await scan_target("receipt_current", "scan_receipt")
	await ask(3)
	await ask(3)
	await sample("ai", .45)
	await capture("09_ai")
	for tier in range(1, 4):
		var guidance: String = world.word("help_%d" % tier).to_lower()
		for forbidden in ["left", "right", "distribution", "monitoring", "sol", "sağ", "dağıtım", "izleme"]:
			check(not guidance.contains(forbidden), "help omits exact mapping")
	# The base walkthrough inspects both physical receipt panels next.

func _verify_support_counts(_counts: Dictionary) -> void:
	var events: Array = session.archive
	var scans := events.filter(func(event): return event.event_type == "scanner_used")
	var requests := events.filter(func(event): return event.event_type == "ai_help_requested")
	var deliveries := events.filter(func(event): return event.event_type == "ai_help_delivered")
	var tiers := deliveries.map(func(event): return event.metadata.tier)
	check(scans.size() == (9 if supported else 0) and requests.size() == (8 if supported else 0),
		"expected Scanner and AI event counts")
	check(tiers == ([1, 1, 1, 1, 2, 2, 3, 3] if supported else []), "AI follows evidence gates and duplicate requests hold tier")
	for event in events:
		if event.metadata.layout_id != world.layout or event.metadata.criterion != "service_class":
			check(false, "transport lost stable layout or criterion metadata")
			break

func _after_completion() -> void:
	check(program.cc02_completed and world.throughput.back().material_override == world.palette.online,
		"completion persists and throughput rises")
	check(not program.available("CC03") and "CC03" in program.control_core.reserved, "CC03 remains unavailable")
	var outgoing := world
	if supported:
		var initial_run: String = world.model.run_id
		var initial_attempt: String = world.model.receipts[0].attempt_id
		await place(EXIT_POSITION)
		await press("replay")
		await after_scene(outgoing)
		world = current_scene
		var replay_session: Node = world.telemetry
		_watch(replay_session, "replay")
		check(world.model.run_id != initial_run and world.model.receipts.is_empty()
			and world.layout == world.Model.LAYOUTS.keys()[(cursor + 1) % 4] and program.cc02_cursor == cursor + 2
			and program.cc02_last_entry_replay, "replay starts fresh and rotates with saved replay flag")
		await place(CONTROL)
		await release_to(read_lane())
		await until_phase("dispatch")
		check(world.model.receipts[0].attempt_id != initial_attempt, "replay has fresh receipt and attempt ID")
		outgoing = world
		await place(EXIT_POSITION)
		await press("return")
		await after_scene(outgoing)
		await _finish(replay_session, "replay")
	else:
		await place(EXIT_POSITION)
		await press("return")
		await after_scene(outgoing)
	await _finish(session, "chapter")
	check(current_scene.definition.data.slot == "MB01" and program.cc02_completed,
		"return opens the completed Module Bay hub")
	var reopened := Program.new()
	reopened.save_path = program.save_path
	reopened.configure()
	check(reopened.cc02_completed and reopened.cc02_cursor == cursor + (2 if supported else 1)
		and reopened.locale == locale_code and reopened.cc02_last_entry_replay == supported
		and reopened.control_core_cursor == cc01_cursor, "CC02 fields and independent CC01 cursor reload")
	reopened.free()

func _watch(trace: Node, name: String) -> void:
	if online or mode == "close":
		trace.tree_exiting.connect(func(): trace.export_trace(path(name + "_transport.json")))

func _finish(trace, name: String) -> void:
	if online:
		var deadline := Time.get_ticks_msec() + 6000
		while is_instance_valid(trace) and not trace.session_closed and Time.get_ticks_msec() < deadline:
			await process_frame
		check(not is_instance_valid(trace) or trace.session_closed, name + " API session closes")
	else:
		check(trace.detached and trace.finished and trace.pending.size() == trace.archive.size(), name + " preserves offline queue")
		trace.export_trace(path(name + "_transport.json"))

func ask(tier: int) -> void:
	await place(HELP_POSITION)
	await press("help")
	check(world.help_tier == tier, "AI evidence gate L%d" % tier)

func scan_target(id: String, key: String) -> void:
	var fixture: Area3D = world.fixtures[id]
	await aim(fixture.global_position)
	check(world.player.target() == fixture, "Scanner ray reaches " + id)
	await key_event(KEY_E)
	check(world.text_labels[world.scan_line][0] == key, "Scanner shows " + key)

func key_event(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	await process_frame
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await process_frame

func interact() -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = "interact"
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame

func after_scene(outgoing) -> void:
	while current_scene == null or (is_instance_valid(outgoing) and current_scene == outgoing):
		await process_frame

func path(name: String) -> String:
	return "%s/%s_%s" % [PRODUCTION_OUT, name_prefix, name]
