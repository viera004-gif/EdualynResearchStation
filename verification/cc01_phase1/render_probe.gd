extends SceneTree

const Scene := preload("res://scenes/labs/cc01_dispatch_greybox.tscn")
const OUT := "res://.cache/cc01_phase1"
const DESK := Vector3(0, .04, 1.68)
const VIEW := Vector3(0, .04, 3.04)
const FOCUS := Vector3(0, 1.31, -1.40)
var world: Node3D
var failed := false
var profile := {}

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	if DisplayServer.get_name() == "headless":
		quit(2)
		return
	create_timer(90).timeout.connect(func(): quit(3))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DirAccess.make_dir_recursive_absolute(OUT)
	world = Scene.instantiate()
	root.add_child(world)
	await pause(.32)
	await aim(Vector3(0, 1.65, -1.5))
	var spawn: Vector3 = world.player.position
	Input.action_press("move_forward")
	await pause(.48)
	Input.action_release("move_forward")
	await pause(.16)
	check(world.player.position.z < spawn.z - .65 and world.player.is_on_floor(), "first-person movement and deck collision")
	await place(VIEW)
	await aim(FOCUS)
	await capture("01_pre_handover_tags")
	await sample("idle", .50)
	await sample("busiest_queue", .55)
	await place(DESK)
	await press("carrier")
	check("ORIGIN" in world.authority_label.text and "North" in world.plates.left.text
		and "South" in world.plates.right.text and "NORTH" in world.carrier_tag.text
		and "MONITORING" in world.carrier_tag.text, "world plates and conflicting tags identify Origin")
	await place(Vector3(0, .04, -1.55))
	await press("authority")
	await place(Vector3(-1.7, .04, -1.65))
	await press("receiver_left")
	await place(DESK)
	var first_tags: PackedStringArray = world.carrier_tag.text.split("\n").slice(1)
	check(world_lane() == "left", "the initial conflict carrier uses Origin")
	await release_to(world_lane())
	await place(VIEW)
	await aim(FOCUS)
	await sample("carrier_moving", .44)
	await until_phase("dispatch")
	await capture("02_origin_accepted")
	for i in range(2):
		await place(DESK)
		await release_to(world_lane())
		await until_phase("dispatch")
	check(world.model.receipts.size() == 3 and world.model.revision == 1, "three accepted releases precede the handover")
	await release_to(world_lane())
	await place(VIEW)
	await aim(FOCUS)
	await until_phase("handover")
	check(world.model.receipts.size() == 4 and world.model.active.is_empty(), "fourth acceptance starts a release hold")
	await sample("handover", .38)
	await capture("03_handover_vane")
	await until_phase("dispatch")
	check(world.vane.rotation.z < -.50 and "SERVICE CLASS" in world.authority_label.text
		and "Distribution" in world.plates.left.text and "Monitoring" in world.plates.right.text,
		"vane latches to service class and both receiver plates change")
	check(world.health.left.material_override == world.palette.online and world.health.right.material_override == world.palette.online,
		"both physical health lamps stay online")
	check(world.carrier_tag.text.split("\n").slice(1) == first_tags and world_lane() == "right",
		"first changed-policy carrier repeats both tags and now maps right")
	await capture("04_service_class_plates")
	for retry in range(2):
		await place(DESK)
		await release_to("left")
		await place(VIEW)
		await aim(FOCUS)
		await until_phase("returning")
		check("Checked Service class: Monitoring" in world.receipt_panels.current.text
			and "Receiver accepts Distribution" in world.receipt_panels.current.text
			and "RETURNED" in world.receipt_panels.current.text
			and "Authority: Origin" in world.receipt_panels.history.text, "return receipt identifies the evaluated attribute and keeps prior authority")
		if retry == 0:
			await sample("return_loop", .53)
			await capture("05_old_rule_return")
		await until_phase("dispatch")
		check(world.carrier.position.is_equal_approx(world.STAGING)
			and world.carrier_tag.text.split("\n").slice(1) == first_tags, "returned carrier is unchanged and recoverable")
	await place(DESK)
	await release_to(world_lane())
	await until_phase("dispatch")
	await place(VIEW)
	await aim(FOCUS)
	check("ACCEPTED" in world.receipt_panels.current.text and "Authority: Service class" in world.receipt_panels.current.text,
		"same carrier accepts under service class on retry")
	await capture("06_service_class_accepted")
	for i in range(3):
		await place(DESK)
		var lane := world_lane()
		var tags: PackedStringArray = world.carrier_tag.text.split("\n")
		if tags[1] == "NORTH" and tags[2] == "DISTRIBUTION":
			check(lane == "left", "agreement carrier still uses left under both rules")
		if tags[1] == "SOUTH" and tags[2] == "MONITORING":
			check(lane == "right", "agreement carrier still uses right under both rules")
		await release_to(lane)
		await until_phase("complete" if i == 2 else "dispatch")
	check(world.model.receiver_deliveries == {"left": 2, "right": 2} and not world.carrier.visible
		and "BACKLOG CLEARED" in world.completion.text, "world-only completion clears queues with both receivers serviced")
	await place(Vector3(1.76, .04, 1.75))
	await press("receipt")
	verify_trace()
	check(world.export_trace(path("trace.json")) == OK, "raw trace exported")
	var file := FileAccess.open(path("profile.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(profile, "\t"))
	file.close()
	quit(1 if failed else 0)

func verify_trace() -> void:
	var outcomes := {}
	var releases := {}
	var inspected := []
	var presented := []
	for event in world.model.events:
		var data: Dictionary = event.data
		match event.event_type:
			"carrier_released": releases[data.attempt_id] = data
			"receiver_result":
				outcomes[data.attempt_id] = data
				check(releases[data.attempt_id].lane == data.lane and releases[data.attempt_id].revision == data.revision,
					"release and receiver event align")
			"cue_presented": presented.append(data.cue_id)
			"cue_inspected": inspected.append(data.cue_id)
	check(releases.size() == 10 and outcomes.size() == 10 and inspected.has("authority") and inspected.has("carrier")
		and presented.has("receiver_right") and not inspected.has("receiver_right"), "trace separates presentation from inspection")

func world_lane() -> String:
	var text: String = world.carrier_tag.text.to_lower()
	var condition: String = world.plates.left.text.get_slice(": ", 1).to_lower()
	return "left" if condition in text else "right"

func release_to(lane: String) -> void:
	await press(lane)
	await press("release")

func press(id: String) -> void:
	var fixture: Area3D = world.fixtures[id]
	await aim(fixture.global_position)
	var hit: bool = world.player.target() == fixture
	check(hit, "first-person ray reaches " + id)
	if not hit:
		return
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = "interact"
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame

func place(at: Vector3) -> void:
	world.player.position = at
	world.player.velocity = Vector3.ZERO
	await physics_frame
	await process_frame

func aim(at: Vector3) -> void:
	var delta: Vector3 = at - world.player.camera.global_position
	world.player.rotation.y = atan2(-delta.x, -delta.z)
	world.player.pitch = atan2(delta.y, Vector2(delta.x, delta.z).length())
	await physics_frame
	await process_frame

func until_phase(phase: String) -> void:
	var deadline := Time.get_ticks_msec() + 4500
	while world.model.phase != phase and Time.get_ticks_msec() < deadline:
		await process_frame
	check(world.model.phase == phase, "reached " + phase)
	if world.model.phase != phase:
		quit(1)

func capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(path(name + ".png")) == OK, "capture " + name)

func sample(name: String, duration: float) -> void:
	var start := Time.get_ticks_usec()
	var peak := 0
	var frames := 0
	while Time.get_ticks_usec() - start < duration * 1000000:
		await RenderingServer.frame_post_draw
		peak = maxi(peak, root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
		frames += 1
	profile[name] = {"mean_fps": frames * 1000000.0 / (Time.get_ticks_usec() - start), "peak_visible_draws": peak}

func path(name: String) -> String:
	return "%s/%s_%s" % [OUT, world.layout, name]

func pause(seconds: float) -> void:
	await create_timer(seconds).timeout

func check(condition: bool, detail: String) -> void:
	print("PASS " if condition else "FAIL ", detail)
	failed = failed or not condition
