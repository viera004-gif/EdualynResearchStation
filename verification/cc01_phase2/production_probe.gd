extends "res://verification/cc01_phase1/render_probe.gd"

const Production := "res://scenes/control_core/cc01.tscn"
const Program := preload("res://scripts/program/module_bay_program.gd")
const OUTPUT := "res://.cache/cc01_phase2"

var variant := 0
var locale_code := "en"
var supported := false
var program: Program
var session: Node

func run() -> void:
	create_timer(80).timeout.connect(func(): quit(3))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--locale="):
			locale_code = arg.get_slice("=", 1)
		if arg.begins_with("--cursor="):
			variant = int(arg.get_slice("=", 1))
	supported = "--supported" in OS.get_cmdline_user_args()
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	program = Program.new()
	program.name = "ModuleBayProgram"
	program.save_path = path("save.json")
	var save := FileAccess.open(program.save_path, FileAccess.WRITE)
	save.store_string(JSON.stringify({"schema_version": 1, "completed": ["MB01", "MB02", "MB03", "MB04", "MB05"]}))
	save.close()
	program.configure()
	root.add_child(program)
	check(not program.control_core_available(), "schema-1 incomplete save locks Control Core")
	var mb_path: String = JSON.parse_string(FileAccess.get_file_as_string("res://config/missions/mb06.json")).scene
	change_scene_to_file(mb_path)
	await scene_changed
	var bay := current_scene
	world = bay
	var door: Area3D
	for node in bay.get_children():
		if node is Area3D and node.get("id") == "control_core":
			door = node
	check(door != null, "physical Control Core entry exists")
	await place(Vector3(0, .04, 3.0))
	await aim(door.global_position)
	check(bay.player.target() == door, "first-person ray reaches the Control Core door")
	bay.operate("control_core")
	check(not bay.leaving, "locked door refuses entry")
	program.complete("MB06")
	program.control_core_cursor = variant
	await interact()
	# The shared walker uses the interact action, not a raw key injected by this probe.
	await after_scene(bay)
	world = current_scene
	session = world.telemetry
	watch_trace(session, "completed")
	check(world.scene_file_path == Production and world.layout == world.Dispatch.LAYOUTS.keys()[variant],
		"physical entry selects the expected production layout")
	check(program.control_core_cursor == variant + 1 and world.localization.locale == locale_code, "entry persists cursor and locale")
	await place(VIEW)
	await aim(FOCUS)
	await visual_state("idle")
	await visual_state("busiest_queue")
	if "--close" in OS.get_cmdline_user_args():
		await place(DESK)
		await release_to(displayed_lane())
		await until_phase("dispatch")
		check(world.model.phase == "dispatch" and not program.control_core_completed, "closing an unfinished run")
		root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
		return
	await place(DESK)
	await press("carrier")
	check(displayed_lane() == "left" and world.model.revision == 1, "initial conflict follows Origin")
	if supported:
		await scan_target("carrier")
		check("SCAN CARRIER" == world.scanner_line.get_meta("caption_key"), "Scanner reads both carrier tags")
		await scan_target("carrier")
		check(world.scanner_line.text == world.words("SCAN UNCHANGED"), "Scanner unchanged repeat")
		await place(Vector3(0, .04, -1.50))
		await scan_target("authority")
		check(world.scanner_line.get_meta("caption_key") == "SCAN AUTHORITY", "Scanner reads authority")
		await place(Vector3(-1.7, .04, -1.65))
		await scan_target("receiver_left")
		check(world.scanner_line.get_meta("caption_key") == "SCAN RECEIVER", "Scanner reads receiver condition")
		await place(Vector3(-1.65, .04, 3.18))
		await press("help")
		check(world.help_tier == 1, "L1 before dispatch")
		await press("help")
		check(world.help_tier == 1, "repeat alone stays L1")
	await place(DESK)
	for i in range(4):
		await release_to(displayed_lane())
		if i == 0:
			await place(VIEW)
			await aim(FOCUS)
			await visual_state("carrier_moving")
			await place(DESK)
		if i == 3:
			await until_phase("handover")
			check(world.model.active.is_empty() and world.model.revision == 1, "handover holds release")
			await place(VIEW)
			await aim(FOCUS)
			await visual_state("handover")
		await until_phase("dispatch")
		if i == 1 and supported:
			await place(Vector3(-1.60, .04, 1.65))
			await scan_target("latest_receipt")
		await place(DESK)
	check(world.model.revision == 2 and world.vane.rotation.z < -.50 and displayed_lane() == "right",
		"physical handover activates Service Class for the same tags")
	for lane in ["left", "right"]:
		check(world.health[lane].material_override == world.palette.online, "%s receiver stays online" % lane)
	var same_tags: Dictionary = world.model.carrier()
	for i in range(3):
		await release_to("left")
		if i == 0 and supported:
			await verify_locale_swap()
		await until_phase("returning")
		var receipt: Dictionary = world.model.receipts.back()
		check(receipt.carrier == same_tags and receipt.evaluated_attribute == "service_class"
			and receipt.receiver_condition == "distribution" and receipt.outcome == "returned",
			"old-rule attempt %d gets current-policy evidence" % (i + 1))
		check(world.displayed_history.revision == 1, "pre-change receipt remains visible")
		if i == 0:
			await place(VIEW)
			await aim(FOCUS)
			await visual_state("return_loop")
			await place(DESK)
		await until_phase("dispatch")
		check(world.model.carrier() == same_tags and world.model.diverter == "left",
			"return preserves tags and the player's choice")
	if supported:
		await place(Vector3(-1.65, .04, 3.18))
		await press("help")
		check(world.help_tier == 1, "earlier receipt alone stays L1")
		await place(Vector3(-1.68, .04, 1.68))
		await scan_target("latest_receipt")
		check(world.scanner_line.get_meta("caption_key") == "SCAN RECEIPT", "Scanner reads revision, criterion and outcome")
		await visual_state("scanner")
		await place(Vector3(-1.65, .04, 3.18))
		await press("help")
		check(world.help_tier == 2, "different-tag before/after receipts unlock L2")
		await press("help")
		check(world.help_tier == 2, "request repetition cannot unlock L3")
		await place(Vector3(1.68, .04, 1.68))
		await scan_target("receipt")
		await place(Vector3(-1.65, .04, 3.18))
		await press("help")
		check(world.help_tier == 3, "matching-tag before/after evidence unlocks L3")
		for tier in range(1, 4):
			var guidance: String = world.words("HELP %d" % tier).to_lower()
			for term in ["left", "right", "monitoring", "distribution", "service class", "sol", "sağ", "izleme", "dağıtım", "hizmet türü"]:
				check(not guidance.contains(term), "L%d omits routing answer (%s)" % [tier, term])
		await visual_state("ai_active")
	await place(DESK)
	for i in range(4):
		await release_to(displayed_lane())
		await until_phase("complete" if i == 3 else "dispatch")
	check(world.model.receipts.size() == 11 and world.model.receiver_deliveries == {"left": 2, "right": 2}
		and world.model.carrier().is_empty() and world.model.active.is_empty()
		and world.model.authority == "service_class" and not world.carrier.visible,
		"completion clears staging and the return loop with both receivers connected")
	check(world.throughput.back().material_override == world.palette.online, "local throughput payoff")
	check(program.control_core_completed and program.completed.size() == 6, "independent completion persists")
	await place(VIEW)
	await aim(FOCUS)
	await visual_state("payoff")
	verify_production_trace()
	if "--completed-return" in OS.get_cmdline_user_args():
		var outgoing := world
		await place(Vector3(1.67, .04, 3.18))
		await press("return")
		await after_scene(outgoing)
		check(current_scene.definition.data.slot == "MB01" and program.control_core_completed,
			"completed return opens Module Bay with CC01 saved")
		await finish_trace(session, "completed")
		write_profile()
		return
	var attempt_id: String = world.model.receipts[0].attempt_id
	var prior_run: String = world.model.run_id
	await place(Vector3(1.67, .04, 3.18))
	var completed_scene := world
	await press("replay")
	await after_scene(completed_scene)
	world = current_scene
	var replay_session: Node = world.telemetry
	watch_trace(replay_session, "replay")
	check(world.model.run_id != prior_run and world.model.receipts.is_empty()
		and program.control_core_cursor == variant + 2 and program.control_core_completed, "replay has fresh state and advances cursor")
	await place(DESK)
	await release_to(displayed_lane())
	await until_phase("dispatch")
	check(world.model.receipts[0].attempt_id != attempt_id, "replay creates fresh receipt IDs")
	await place(Vector3(1.67, .04, 3.18))
	var replay_scene := world
	await press("return")
	await after_scene(replay_scene)
	check(current_scene.definition.data.slot == "MB01" and program.module_bay_completed(), "unfinished return opens completed Module Bay")
	check(current_scene.localization.locale == locale_code, "locale survives return")
	var reopened := Program.new()
	reopened.save_path = program.save_path
	reopened.configure()
	check(reopened.control_core_completed and reopened.control_core_cursor == variant + 2 and reopened.locale == locale_code,
		"completion, cursor and locale reload")
	reopened.free()
	await finish_trace(session, "completed")
	await finish_trace(replay_session, "replay")
	write_profile()

func write_profile() -> void:
	var file := FileAccess.open(path("profile.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(profile, "\t"))
	file.close()
	quit(1 if failed else 0)

func verify_production_trace() -> void:
	var by_type := {}
	for event in session.archive:
		var metadata: Dictionary = event.metadata
		if event.event_type == "carrier_released":
			check(metadata.carrier.has("origin") and metadata.carrier.has("service_class")
				and metadata.layout_id == world.layout and metadata.has("previous_authority")
				and metadata.has("mapping"), "raw release snapshot and stable layout ID")
		by_type[event.event_type] = by_type.get(event.event_type, 0) + 1
	check(by_type.get("return_completed", 0) == 3, "three old-rule attempts retained in transport")
	check(by_type.get("scanner_used", 0) == (7 if supported else 0), "Scanner event count")
	check(by_type.get("ai_help_requested", 0) == (6 if supported else 0)
		and by_type.get("ai_help_delivered", 0) == (6 if supported else 0), "AI event counts")

func watch_trace(trace: Node, name: String) -> void:
	if "--online" in OS.get_cmdline_user_args() or "--close" in OS.get_cmdline_user_args():
		trace.tree_exiting.connect(func(): trace.export_trace(path(name + "_trace.json")))

func finish_trace(trace, name: String) -> void:
	if "--online" in OS.get_cmdline_user_args():
		var deadline := Time.get_ticks_msec() + 5000
		while is_instance_valid(trace) and not trace.session_closed and Time.get_ticks_msec() < deadline:
			# Record before detached nodes are freed on their next process tick.
			await process_frame
		check(not is_instance_valid(trace) or trace.session_closed, name + " API session closed")
	else:
		check(trace.detached and trace.finished and trace.pending.size() == trace.archive.size(),
			name + " offline queue survives scene transition")
	if is_instance_valid(trace):
		trace.export_trace(path(name + "_trace.json"))

func verify_locale_swap() -> void:
	var before: Dictionary = world.model.state()
	var frozen: Dictionary = world.model.active.duplicate(true)
	var receipts: Array = world.model.receipts.duplicate(true)
	for i in range(2):
		var previous_locale: String = world.localization.locale
		var previous_plate: String = world.authority_label.text
		var previous_receipt: String = world.receipt_panels.current.text
		await key_event(KEY_L)
		check(world.localization.locale != previous_locale and world.authority_label.text != previous_plate
			and world.receipt_panels.current.text != previous_receipt, "visible authority and receipt relocalize")
		check(world.model.state() == before and world.model.active == frozen and world.model.receipts == receipts,
			"live locale switch preserves carrier, layout, queue, policy, receipts and attempt")
	check(world.localization.locale == locale_code, "round-trip switching restores original locale")
	for glyph in "ÇĞİÖŞÜçğıöşü":
		check(ThemeDB.fallback_font.has_char(glyph.unicode_at(0)), "font supports " + glyph)

func displayed_lane() -> String:
	var plate: String = world.plates.left.text.get_slice("\n", 1)
	var condition := plate.get_slice(": ", 1)
	var tags: PackedStringArray = world.carrier_tag.text.split("\n")
	return "left" if condition == tags[1].get_slice(": ", 1) or condition == tags[2].get_slice(": ", 1) else "right"

func scan_target(id: String) -> void:
	var fixture: Area3D = world.fixtures[id]
	await aim(fixture.global_position)
	check(world.player.target() == fixture, "Scanner ray reaches " + id)
	await key_event(KEY_E)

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

func after_scene(outgoing) -> void:
	while current_scene == null or (is_instance_valid(outgoing) and current_scene == outgoing):
		await process_frame

func interact() -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = "interact"
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame

func visual_state(id: String) -> void:
	if DisplayServer.get_name() != "headless":
		await sample(id, .25)
		await capture(id)

func path(name: String) -> String:
	return "%s/%s_%d_%s_%s%s" % [OUTPUT, locale_code, variant, "supported" if supported else "world",
		"online_" if "--online" in OS.get_cmdline_user_args() else "", name]
