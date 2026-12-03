extends "res://verification/cc01_phase1/render_probe.gd"

const CC02 := preload("res://scenes/labs/cc02_receiver_reassignment.tscn")
const OUTPUT := "res://.cache/cc02_phase1"
const CONTROL := Vector3(0, .04, 1.78)
const OVERVIEW := Vector3(0, .04, 3.22)
const CENTER := Vector3(0, 1.53, -2.4)
var checks := 0

func run() -> void:
	if DisplayServer.get_name() == "headless":
		quit(2)
		return
	create_timer(75).timeout.connect(func(): quit(3))
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	await _open_sector()
	await pause(.22)
	await aim(CENTER)
	var spawn: Vector3 = world.player.position
	Input.action_press("move_forward")
	await pause(.48)
	Input.action_release("move_forward")
	await pause(.12)
	check(world.player.position.z < spawn.z - .65 and world.player.is_on_floor(), "walk and deck collision")
	await place(OVERVIEW)
	await aim(CENTER)
	await sample("idle", .5)
	await sample("busiest_queue", .5)
	check(world.queue_slots.all(func(slot): return slot.visible), "full queue has six staged entries")
	check(read_assignment("left") == "distribution" and read_assignment("right") == "monitoring",
		"Mapping A visible at decision point")
	var fixed_criterion: String = world.authority_label.text
	var fixed_transform: Transform3D = world.authority_label.transform
	check(fixed_criterion == world.word("criterion_sign"), "fixed Service Class sign")
	await place(Vector3(0, .04, -2.10))
	await press("criterion")
	await inspect_receiver("left")
	await inspect_receiver("right")
	await place(CONTROL)
	await press("carrier")
	check(read_class() in ["distribution", "monitoring"], "carrier class is readable")
	await _before_dispatch()
	if _early_exit():
		return
	for i in range(6):
		await release_to(read_lane())
		if i == 0:
			await place(OVERVIEW)
			await aim(CENTER)
			await sample("carrier_movement", .5)
		if i < 5:
			await until_phase("dispatch")
			check(world.model.receipts[i].outcome == "accepted", "Mapping A acceptance %d" % (i + 1))
			if i == 0:
				await capture("01_pre_assignment_accepted")
			await place(CONTROL)
	await until_phase("reassignment")
	check(world.model.receipts[5].outcome == "accepted" and world.model.revision == 1,
		"six accepts precede reassignment")
	var previous: Dictionary = world.model.receipts[5].duplicate(true)
	await place(OVERVIEW)
	await aim(CENTER)
	await sample("reassignment", .48)
	check(world.model.phase == "reassignment" and world.authority_label.text == fixed_criterion and world.authority_label.transform == fixed_transform,
		"criterion stays fixed while the plates move")
	check(absf(world.cards.left.position.x) < 1.90 and absf(world.cards.right.position.x) < 1.90,
		"both physical assignment cards travel")
	check(healthy(), "both receivers healthy during reassignment")
	await capture("02_assignment_plates_moving")
	await until_phase("dispatch")
	check(world.authority_label.text == fixed_criterion and read_assignment("left") == "monitoring"
		and read_assignment("right") == "distribution" and healthy(), "Mapping B reverses plates with both receivers online")
	check(world.receipt_previous.text.begins_with(world.word("previous"))
		and world.receipt_now.text == world.word("no_current"),
		"pre-reassignment receipt is explicitly previous")
	await capture("03_assignments_latched")
	await inspect_receiver("right")
	await place(CONTROL)
	var class_id := read_class()
	var item: Dictionary = world.model.carrier()
	var old_lane := "left" if class_id == "distribution" else "right"
	await _after_reassignment()
	await place(CONTROL)
	for i in range(3):
		await release_to(old_lane)
		if i == 0:
			await place(OVERVIEW)
			await aim(CENTER)
		if i == 0:
			await _during_first_old_release()
		await until_phase("returning")
		check(world.model.receipts.back().outcome == "returned"
			and world.word(class_id + "_label") in world.receipt_now.text
			and world.word(read_assignment(old_lane) + "_label") in world.receipt_now.text
			and world.word("returned") in world.receipt_now.text
			and world.result_label.text == world.word("refusal") % [world.word(old_lane), world.word(read_assignment(old_lane))],
			"old mapping %d yields visible current assignment evidence" % (i + 1))
		if i == 0:
			await sample("rejection", .27)
			await capture("04_old_mapping_return")
			await sample("return_loop", .60)
		await until_phase("dispatch")
		check(world.carrier.position.is_equal_approx(world.STAGING) and world.model.carrier() == item
			and read_class() == class_id and world.model.selected_lane == old_lane, "return preserves carrier and lane")
		if i == 0:
			await capture("05_same_carrier_back_at_cradle")
			await _after_first_return()
		await place(CONTROL)
	await release_to(read_lane())
	await until_phase("dispatch")
	check(world.model.receipts.back().carrier == item and world.model.receipts.back().outcome == "accepted"
		and world.model.receipts.back().lane != old_lane, "same carrier accepts under the new assignment")
	await place(OVERVIEW)
	await aim(CENTER)
	await capture("06_new_mapping_accepted")
	await _after_retry()
	await place(Vector3(-1.90, .04, 1.70))
	await press("receipt_current")
	await place(Vector3(1.85, .04, 1.70))
	await press("receipt_previous")
	for i in range(5):
		await place(CONTROL)
		await release_to(read_lane())
		await until_phase("complete" if i == 4 else "dispatch")
	var state: Dictionary = world.model.state()
	check(state.completed and world.model.revision == 2 and state.deliveries == {"left": 3, "right": 3}
		and not world.carrier.visible and state.carrier.is_empty() and not state.return_loop
		and state.active_attempt_id.is_empty() and world.authority_label.text == fixed_criterion and healthy(),
		"both receivers in service, staging and return clear, Service Class unchanged")
	check(world.model.receipts[5] == previous, "revision 1 receipt remains unchanged")
	await place(OVERVIEW)
	await aim(CENTER)
	await sample("completion", .5)
	await capture("07_receiver_flow_restored")
	verify_events()
	check(world.export_trace(path("trace.json")) == OK, "raw trace exported")
	var file := FileAccess.open(path("profile.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(profile, "\t"))
	file.close()
	print("SUMMARY ", world.layout, " ", checks, " checks")
	await _after_completion()
	quit(int(failed))

func _open_sector() -> void:
	world = CC02.instantiate()
	root.add_child(world)

func _before_dispatch() -> void:
	pass

func _early_exit() -> bool:
	return false

func _after_reassignment() -> void:
	pass

func _during_first_old_release() -> void:
	pass

func _after_first_return() -> void:
	pass

func _after_retry() -> void:
	pass

func _after_completion() -> void:
	pass

func read_class() -> String:
	return class_id_for(world.carrier_tag.text.get_slice("\n", 1))

func read_assignment(lane: String) -> String:
	return class_id_for(world.assignments[lane].text)

func class_id_for(label: String) -> String:
	for id in ["distribution", "monitoring"]:
		if label == world.word(id):
			return id
	return ""

func read_lane() -> String:
	var value := read_class()
	check(value == read_assignment("left") or value == read_assignment("right"),
		"carrier class matches a visible plate")
	return "left" if value == read_assignment("left") else "right"

func healthy() -> bool:
	return world.health.left.material_override == world.palette.online and world.health.right.material_override == world.palette.online

func inspect_receiver(lane: String) -> void:
	await place(Vector3(world.LANES[lane], .04, -2.22))
	await press("receiver_" + lane)

func verify_events() -> void:
	var counts := {}
	var releases := {}
	var outcomes := {}
	var assignments_by_class := {"distribution": {}, "monitoring": {}}
	var inspected := []
	var presented := []
	var prior := ""
	for event in world.model.events:
		var kind: String = event.event_type
		var data: Dictionary = event.data
		counts[kind] = counts.get(kind, 0) + 1
		match kind:
			"carrier_released":
				check(data.previous_attempt_id == prior, "linked launch " + data.attempt_id)
				prior = data.attempt_id
				releases[data.attempt_id] = data
			"receiver_result":
				outcomes[data.attempt_id] = data
				var launch: Dictionary = releases[data.attempt_id]
				check(launch.lane == data.lane and launch.carrier == data.carrier
					and launch.receiver_assignment == data.receiver_assignment
					and launch.revision == data.revision and data.evaluated_attribute == "service_class",
					"result agrees with frozen launch")
				if data.outcome == "accepted":
					assignments_by_class[data.evaluated_value][data.lane] = true
			"cue_inspected": inspected.append(data.cue_id)
			"cue_presented": presented.append(data.cue_id)
	check(world.model.events.all(func(event): return event.criterion == "service_class"), "all raw events have the fixed criterion")
	check(counts.get("receiver_mapping_changed", 0) == 1 and counts.get("return_completed", 0) == 3
		and counts.get("receiver_flow_restored", 0) == 1 and releases.size() == 15 and outcomes.size() == 15,
		"raw mapping boundary, launches, outcomes, returns and completion reconstruct")
	check(assignments_by_class.distribution.size() == 2 and assignments_by_class.monitoring.size() == 2,
		"both classes accepted by both receivers across revisions")
	check(counts.get("receipt_inspected", 0) == 2 and presented.count("receiver_left") == 2
		and presented.count("receiver_right") == 2 and inspected.count("receiver_left") == 1
		and inspected.count("receiver_right") == 2 and inspected.has("criterion") and inspected.has("carrier"),
		"presentation and inspection events are distinct")
	_verify_support_counts(counts)

func _verify_support_counts(counts: Dictionary) -> void:
	check(not counts.has("scanner_used") and not counts.has("ai_help_requested")
		and not counts.has("ai_help_delivered"), "world-only completion")

func path(name: String) -> String:
	return "%s/%s_%s" % [OUTPUT, world.layout, name]

func check(condition: bool, detail: String) -> void:
	checks += 1
	super.check(condition, detail)
