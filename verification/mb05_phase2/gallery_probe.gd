extends SceneTree

const Gallery := preload("res://scenes/main/dual_system_failure_greybox.tscn")
const OUTPUT := "res://.cache/mb05_phase2"
const FEEDER := Vector3(-2.60, 0, .78)
const COOLING := Vector3(2.60, 0, .78)
const DRIVE := Vector3(0, 0, -2.9)
const AISLE := Vector3(0, 0, 1.35)
const WIDE := Vector3(0, 0, 3.42)
const FEEDER_FOCUS := Vector3(-2.59, 1.57, -.93)

var world: Node3D
var profile := {}
var run_name := ""
var failed := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("The MB05 gallery probe requires a rendered viewport.")
		quit(2)
		return
	create_timer(145).timeout.connect(func(): quit(3))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	world = Gallery.instantiate()
	root.add_child(world)
	var cooling_first := "--mb05-cooling-first" in OS.get_cmdline_user_args()
	run_name = world.start_family + ("_cooling_first" if cooling_first else "")
	await pause(.4)
	check(world.player.is_on_floor(), "first-person player starts on floor")
	await walk(WIDE)
	await aim(Vector3(0, 1.40, -1.02))
	check(world.player.camera.is_position_in_frustum(world.contact.global_position)
		and world.player.camera.is_position_in_frustum(world.rotor.global_position),
		"shared aisle view contains both MAIN witness and pump impeller")
	await capture("01_entry")
	await sample("idle")
	match world.start_family:
		"A":
			await family_a()
		"B":
			await family_b()
		"C":
			await family_c(cooling_first)
	await finish()
	verify_trace()
	check(world.export_trace(path("trace.json")) == OK, "trace export")
	var file := FileAccess.open(path("profile.json"), FileAccess.WRITE)
	check(file != null, "profile export")
	if file != null:
		file.store_string(JSON.stringify(profile, "\t"))
	# Let the synthesized commissioning cue finish before tearing down the scene.
	await pause(.4)
	quit(1 if failed else 0)

func family_a() -> void:
	await walk(AISLE)
	await walk(FEEDER)
	await press("feeder")
	check(world.model.state().power.load_test_state == "unloaded"
		and world.model.state().power.pump_branch_supply, "A MAIN appears supplied unloaded")
	await feeder_failure(true)
	await walk(AISLE)
	await walk(COOLING)
	await press("pump")
	await press("pump_restart")
	await wait_step("return_started")
	check(world.pump_moving and world.return_column.scale.y > .9, "A restart shows moving pump and initial return")
	await wait_done()
	check(not world.pump_moving and world.return_column.scale.y < .10, "A pump stops and useful return decays")
	await walk(AISLE)
	await walk(FEEDER)
	await press("route")
	check("PREVIOUS" in world.receipts.feeder.text and "MAIN" in world.receipts.feeder.text, "A route edit preserves MAIN receipt")
	await walk(AISLE)
	await walk(DRIVE)
	await drive_service()
	await press("reset")
	await press("linked_load")
	await wait_done()
	check(world.model.retained_evidence().drive.outcome == "auxiliary_pump_only" and not world.completed,
		"A AUXILIARY raises permit locally and cannot commission")
	await capture("03_pump_only")
	await walk(AISLE)
	await walk(FEEDER)
	await press("route")
	await press("contact")
	await walk(AISLE)
	await walk(COOLING)
	await press("pump_restart")
	await wait_done()
	check(world.pump_moving and world.return_column.scale.y > .9 and not world.completed, "A MAIN reseat and restart restore local circulation")
	await sample("pump_operation")
	await capture("04_local_recovery")
	await walk(AISLE)

func family_b() -> void:
	await walk(AISLE)
	await walk(COOLING)
	await press("manifold")
	await press("circulation")
	await wait_done()
	var receipt: Dictionary = world.model.retained_evidence()
	check(receipt.power.feeder_route == "MAIN" and receipt.power.feeder_stable and world.pump_moving
		and world.return_column.scale.y < .4 and receipt.cooling.bypass_flow == 70,
		"B stable MAIN and running pump still have diverted return")
	await aim(Vector3(2.60, 1.52, -.93))
	await sample("cooling_diversion")
	await capture("02_diverted_return")
	await walk(AISLE)
	await walk(DRIVE)
	await press("protection")
	await press("reset")
	await pause(.14)
	check(world.latch.rotation.z > -.15, "B reset physically lifts latch")
	await pause(.26)
	check(world.latch.rotation.z < -.5 and world.permit_pin.position.y < 1.7, "B latch falls without thermal permit")
	await capture("03_reset_rejected")
	await walk(AISLE)
	await walk(FEEDER)
	await press("route")
	check("PREVIOUS" in world.receipts.feeder.text and "OUTGOING HELD" in world.receipts.feeder.text,
		"B previous receipt keeps healthy MAIN evidence")
	await walk(AISLE)
	await walk(COOLING)
	await press("bypass")
	check(world.return_column.scale.y > .9 and not world.completed, "B corrected return grants local success")
	await capture("04_local_recovery")
	await walk(AISLE)
	await walk(DRIVE)
	await drive_service()
	await press("reset")
	await press("linked_load")
	await wait_done()
	check(world.model.retained_evidence().drive.outcome == "auxiliary_pump_only" and not world.completed,
		"B commissioning rejects pump-only AUX with valid permit")
	await walk(AISLE)
	await walk(FEEDER)
	await press("route")
	await walk(AISLE)
	await walk(DRIVE)
	await press("drive_mode")
	await press("drive_mode")
	await press("linked_load")
	await wait_done()
	check(world.model.retained_evidence().drive.outcome == "isolated" and not world.completed,
		"B healthy linked equipment still cannot commission in isolation")
	await walk(AISLE)

func family_c(cooling_first: bool) -> void:
	await walk(AISLE)
	await walk(FEEDER)
	await press("feeder")
	await feeder_failure(false)
	await press("contact")
	await press("contact")
	await press("feeder_load")
	await wait_done()
	check(world.model.retained_evidence().sequence.has("main_outgoing_dropped") and absf(world.contact.rotation.z) < .03,
		"C reseat leaves MAIN holding with outgoing drop")
	if cooling_first:
		await walk(AISLE)
		await walk(COOLING)
		await press("bypass")
		await press("pump_restart")
		await wait_done()
		var wrong_order: Dictionary = world.model.retained_evidence()
		check(wrong_order.cooling.initial_return == 100 and not wrong_order.cooling.pump_sustained,
			"C cooling-first improves brief return while MAIN still drops")
		await walk(AISLE)
		await walk(DRIVE)
		await drive_service()
		await press("reset")
		await press("linked_load")
		await wait_done()
		check(world.model.retained_evidence().drive.outcome == "thermal_permit_unavailable" and not world.completed,
			"C reseated MAIN and corrected bypass still fail commissioning")
		await walk(AISLE)
		await walk(FEEDER)
	await press("route")
	await walk(AISLE)
	await walk(COOLING)
	await press("pump_restart")
	await wait_done()
	var alternate: Dictionary = world.model.retained_evidence()
	check(alternate.power.feeder_route == "AUXILIARY" and alternate.power.feeder_stable and world.pump_moving,
		"C AUXILIARY sustains actual pump motion")
	if not cooling_first:
		check(world.return_column.scale.y < .4 and alternate.cooling.bypass_flow == 70,
			"C power-only recovery makes remaining diversion visible")
		await capture("03_aux_diversion")
		await walk(AISLE)
		await walk(DRIVE)
		await drive_service()
		await press("reset")
		await press("linked_load")
		await wait_done()
		check(world.model.retained_evidence().drive.outcome == "thermal_permit_unavailable" and not world.completed,
			"C AUXILIARY alone cannot commission with return still diverted")
		await walk(AISLE)
		await walk(COOLING)
		await press("bypass")
	check(world.return_column.scale.y > .9 and not world.completed, "C both corrections restore return locally")
	await capture("04_local_recovery")
	await walk(AISLE)

func feeder_failure(releases: bool) -> void:
	await press("feeder_load")
	await aim(FEEDER_FOCUS)
	await wait_step("return_started")
	check(world.pump_moving and world.return_column.scale.y > .20, "feeder demand briefly starts pump and return")
	await sample("feeder_failure", 1.10)
	await wait_done()
	check((absf(world.contact.rotation.z) > .7) == releases and world.outgoing.position.y < 1.65,
		"physical blade and outgoing flag independently latch")
	check(("CONTACT RELEASED" if releases else "CONTACT HELD") in world.receipts.feeder.text
		and "OUTGOING DROPPED" in world.receipts.feeder.text, "retained cabinet receipt matches physical witnesses")
	await capture("02_cabinet_witness")

func finish() -> void:
	await walk(DRIVE)
	await drive_service()
	await press("reset")
	await pause(.38)
	check(world.permit_pin.position.y > 1.8 and absf(world.latch.rotation.z) < .05 and not world.completed,
		"thermal permit and an engaged latch are still local success")
	await press("linked_load")
	await aim(Vector3(0, 1.58, -4.61))
	await sample("linked_commissioning", 2.65)
	await wait_done()
	check(world.completed and world.drive_moving and world.model.state().completion_eligible
		and "LOAD ACCEPTED" in world.receipts.drive.text, "fresh linked load produces coordinated service")
	await capture("05_commissioned")

func drive_service() -> void:
	for index in range(2):
		if world.model.state().drive_mode != "service":
			await press("drive_mode")

func verify_trace() -> void:
	var previous := ""
	var active := ""
	var steps := 0
	var completion := 0
	var zones := {}
	for event in world.model.events():
		var data: Dictionary = event.data
		match event.event_type:
			"approach_zone":
				zones[data.zone] = true
			"test_started":
				check(active.is_empty() and data.previous_test_uuid == previous, "trace chains launches")
				active = data.test_uuid
				steps = 0
			"ordered_consequence":
				steps += 1
				check(data.test_uuid == active and data.step_index == steps, "trace orders physical consequences")
			"test_result":
				check(steps >= 5 and active == data.test_uuid, "each launch retains an outcome")
				previous = active
				active = ""
			"standalone_completed":
				completion += 1
				check(data.test_uuid == previous, "standalone completion links to confirmation")
	check(active.is_empty() and completion == 1 and zones.has_all(["aisle", "feeder", "cooling", "drive"]),
		"trace covers approaches and one completion")

func press(id: String) -> void:
	var fixture: Area3D = world.fixtures[id]
	await aim(fixture.global_position)
	var targeted: bool = world.player.target() == fixture
	check(targeted, "ray reaches " + id)
	if targeted:
		var event := InputEventAction.new()
		event.action = "interact"
		event.pressed = true
		Input.parse_input_event(event)
		await process_frame
		event = InputEventAction.new()
		event.action = "interact"
		Input.parse_input_event(event)
		await process_frame

func aim(at: Vector3) -> void:
	var delta: Vector3 = at - world.player.camera.global_position
	world.player.rotation.y = atan2(-delta.x, -delta.z)
	world.player.pitch = atan2(delta.y, Vector2(delta.x, delta.z).length())
	await physics_frame
	await process_frame

func walk(at: Vector3) -> void:
	await aim(Vector3(at.x, world.player.camera.global_position.y, at.z))
	var deadline := Time.get_ticks_msec() + 3500
	Input.action_press("move_forward")
	while Time.get_ticks_msec() < deadline and world.player.position.distance_to(at) > .19:
		var remaining: Vector3 = at - world.player.position
		world.player.rotation.y = atan2(-remaining.x, -remaining.z)
		await physics_frame
	Input.action_release("move_forward")
	await pause(.18)
	check(world.player.position.distance_to(at) < .36, "walk reached %s from %s" % [at, world.player.position])

func wait_done() -> void:
	var deadline := Time.get_ticks_msec() + 5000
	while world.running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not world.running, "test animation finished")

func wait_step(step: String) -> void:
	var deadline := Time.get_ticks_msec() + 4000
	while world.visible_step != step and Time.get_ticks_msec() < deadline:
		await process_frame
	check(world.visible_step == step, "observed " + step)

func capture(id: String) -> void:
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(path(id + ".png")) == OK, "capture " + id)

func sample(id: String, seconds := .75) -> void:
	var start := Time.get_ticks_usec()
	var frames := 0
	var total := 0
	var peak := 0
	while Time.get_ticks_usec() - start < seconds * 1000000.0:
		await RenderingServer.frame_post_draw
		var draws := root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		peak = maxi(peak, draws)
		total += draws
		frames += 1
	var elapsed := (Time.get_ticks_usec() - start) / 1000000.0
	profile[id] = {"frames": frames, "mean_fps": frames / elapsed,
		"mean_draw_calls": float(total) / frames, "peak_draw_calls": peak}

func path(name: String) -> String:
	return "%s/%s_%s" % [OUTPUT, run_name, name]

func pause(seconds: float) -> void:
	await create_timer(seconds).timeout

func check(condition: bool, detail: String) -> void:
	if not condition:
		failed = true
		printerr("FAIL ", run_name, " ", detail)
	else:
		print("PASS ", run_name, " ", detail)
