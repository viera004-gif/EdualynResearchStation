extends Node3D
## Standalone graybox. The program catalog does not reference this scene.

const Network := preload("res://scripts/intervention/mb04/signal_network.gd")
const Player := preload("res://scripts/player/first_person.gd")
const Trace := preload("res://scripts/intervention/cascade_telemetry.gd")
const CONTENT_ID := "MODULE_BAY_04_COMPETING_SIGNALS"
const SOURCE := Vector3(-2.72, .61, .85)
const A := Vector3(-2.72, .61, -1.65)
const B_IN := Vector3(-.89, .61, -1.65)
const B_OUT := Vector3(-.48, .61, -1.65)
const TURN := Vector3(2.85, .61, -1.65)
const C := Vector3(2.85, .61, -3.18)
const AUX := Vector3(-.48, .61, -.43)
const STOP := Vector3(1.92, .61, -1.65)
const RAIL_SOURCE := Vector3(-2.72, .77, 1.10)
const RAIL_CORNER := Vector3(1.48, .77, 1.10)
const CROSSING := Vector3(1.48, .77, -1.65)
const RAIL_END := Vector3(1.48, .77, -2.83)
const RAIL_C := Vector3(2.42, .77, -2.83)
const C_CROSS := Vector3(3.35, .61, -3.10)

class Fixture extends "res://scripts/interaction/interactable.gd":
	var prompt_text: String

	func prompt() -> String:
		return bay.fixture_prompt(interaction_id, prompt_text)

	func scan_status() -> String:
		return bay.scan_status_for(interaction_id)

	func interact(_player: Node) -> void:
		bay.operate(interaction_id)

class LocalTrace extends "res://scripts/intervention/cascade_telemetry.gd":
	func _ready() -> void:
		# Reuse the event envelope without opening a transport or progression session.
		set_process(false)

@export_enum("A", "B", "C") var start_family := "A"
var network := Network.new()
var player: CharacterBody3D
var retained: Dictionary = {}
var retained_attempt_uuid := ""
var in_flight_attempt_uuid := ""
var telemetry: Trace = LocalTrace.new()
var events: Array[Dictionary]:
	get:
		return telemetry.archive
var running := false
var service_confirmed := false
var views: Dictionary = {}
var contacts: Dictionary = {}
var contact_rest: Dictionary = {}
var contact_motion: Dictionary = {}
var control_motion: Dictionary = {}
var fixtures: Dictionary = {}
var pulse: MeshInstance3D
var rail_pulse: MeshInstance3D
var cross_pulse: MeshInstance3D
var downstream_contact: MeshInstance3D
var separator: MeshInstance3D
var router_lever: MeshInstance3D
var selector: MeshInstance3D
var sample_tap: MeshInstance3D
var auxiliary_contact: MeshInstance3D
var prompt_label: Label
var shell := material(Color(.22, .25, .28))
var dark := material(Color(.055, .073, .086))
var trim := material(Color(.49, .58, .60))
var mechanism := material(Color(.84, .62, .27))
var charge := material(Color(.63, .90, 1.0), 1.1)

func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--mb04-family="):
			var selected := argument.get_slice("=", 1)
			if selected in Network.FAMILIES:
				start_family = selected
			else:
				push_error("Invalid MB04 family ID: " + selected)
	network = Network.new(start_family)
	telemetry.content_id = CONTENT_ID
	add_child(telemetry)
	bind_inputs()
	build_room()
	build_router()
	build_node("A", "A   /   SOURCE WITNESS", A, ["A"])
	build_node("B", "B   /   JUNCTION", (B_IN + B_OUT) * .5, ["B_IN", "B_OUT"])
	build_node("C", "C   /   RECEIVER", C, ["C"])
	build_tap()
	for segment in [[SOURCE, A], [A, B_IN], [B_IN, B_OUT], [TURN, C]]:
		build_conduit(segment[0], segment[1])
	if start_family == "A":
		build_conduit(B_OUT, TURN)
	else:
		build_downstream()
	if start_family == "C":
		build_secondary()
	else:
		build_conduit(B_OUT, AUX)
		auxiliary_contact = box(self, AUX + Vector3.UP * .14, Vector3(.14, .12, .15), mechanism)
		contacts["AUX"] = auxiliary_contact
		mark(AUX + Vector3.UP * .39, "AUX BRANCH", "mb04.aux")
	pulse = box(self, SOURCE, Vector3(.19, .095, .19), charge)
	pulse.hide()
	player = make_player()
	player.bay = self
	player.position = Vector3(-2.65, .04, 3.12)
	add_child(player)
	for witness in contacts:
		contact_rest[witness] = contacts[witness].position.y
	build_hud()
	update_displays()
	var start := {"content_version": content_version(), "setup": network.setup()}
	if start_family == "A":
		start["retained_sample"] = {"node": "B", "pulse_id": 0, "detected": false, "sample_state": "STALE"}
	record("game_started", start)

func content_version() -> String:
	return "competing_signals_phase2"

func make_player() -> CharacterBody3D:
	return Player.new()

func mark(at: Vector3, fallback: String, _key: String) -> Label3D:
	var engraving := label(at)
	engraving.text = fallback
	return engraving

func scan_status_for(_id: String) -> String:
	return ""

func fixture_prompt(_id: String, fallback: String) -> String:
	return fallback

func _process(_delta: float) -> void:
	var target = player.target()
	prompt_label.text = target.prompt() if target != null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else ""

func operate(id: String) -> void:
	match id:
		"TEST_LEVER":
			if not running:
				run_pulse()
		"ROUTE_SELECTOR":
			var before := network.setup()
			var next_mode := "ISOLATED" if network.mode == "NORMAL" else "NORMAL"
			if start_family == "C" and network.mode == "ISOLATED":
				next_mode = "RAIL_ONLY"
			network.set_mode(next_mode)
			var angle := -.42 if next_mode != "NORMAL" else .42
			if next_mode == "ISOLATED" and start_family == "C":
				angle = 0.0
			move_control(selector, "rotation:z", angle)
			if auxiliary_contact != null:
				auxiliary_contact.rotation.y = PI / 2 if network.mode == "ISOLATED" else 0.0
			configuration_changed("route_changed", id, before)
		"MEASUREMENT_TAP":
			var before := network.setup()
			network.set_tap("LIVE" if network.tap == "HOLD" else "HOLD")
			move_control(sample_tap, "position:x", .21 if network.tap == "LIVE" else -.21)
			configuration_changed("measurement_connection_changed", id, before)
		"DOWNSTREAM_CONNECTION":
			var before := network.setup()
			network.toggle_downstream()
			move_control(downstream_contact, "rotation:y", 0.0 if network.downstream_connection_state == "SEATED" else PI / 2)
			configuration_changed("downstream_connection_changed", id, before)
		"CHANNEL_SEPARATOR":
			var before := network.setup()
			network.toggle_separation()
			move_control(separator, "rotation:z", PI / 2 if network.cross_feed_state == "SEPARATED" else 0.0)
			configuration_changed("channel_separation_changed", id, before)
		_:
			if id in Network.NODE_WITNESSES:
				record("node_inspected", {"node": id, "receipt": node_receipt(id),
					"last_test_uuid": retained_attempt_uuid}, id)

func configuration_changed(kind: String, id: String, before: Dictionary) -> void:
	service_confirmed = false
	record(kind, {"before": before, "after": network.setup(),
		"last_test_uuid": retained_attempt_uuid, "in_flight_test_uuid": in_flight_attempt_uuid}, id)
	update_displays()

func move_control(part: Node3D, property: String, value: float) -> void:
	if control_motion.has(part):
		control_motion[part].kill()
	var motion := create_tween().set_trans(Tween.TRANS_SINE)
	control_motion[part] = motion
	motion.tween_property(part, property, value, .18)

func run_pulse() -> void:
	running = true
	var snapshot := network.launch()
	var result := network.resolve(snapshot)
	var previous: Dictionary = retained.get("launch", {}).duplicate(true)
	previous.erase("pulse_id")
	previous.erase("revision")
	var comparable := snapshot.duplicate(true)
	comparable.erase("pulse_id")
	comparable.erase("revision")
	var repeated := previous == comparable
	var attempt := telemetry.uuid()
	var test_context := {"attempt_uuid": attempt, "previous_test_uuid": retained_attempt_uuid,
		"pulse_id": snapshot.pulse_id, "launch": snapshot}
	in_flight_attempt_uuid = attempt
	record("signal_test_started", test_context.merged({"same_setup_as_previous": repeated}), "TEST_LEVER")
	update_displays()
	test_launch_reaction()
	await animate_pulse(result, test_context)
	running = false
	in_flight_attempt_uuid = ""
	retained = result
	retained_attempt_uuid = attempt
	update_contact_receipts()
	record("signal_test_result", test_context.merged({"result": result, "previous_setup": network.is_previous(result),
		"physical_witnesses": {"A": network.has_arrival(result, "A"), "B_IN": network.has_arrival(result, "B_IN"),
			"B_OUT": network.has_arrival(result, "B_OUT"), "C": network.has_arrival(result, "C")}}), "TEST_LEVER")
	if not result.conflict_nodes.is_empty():
		record("signal_conflict_exposed", test_context.merged({"nodes": result.conflict_nodes}), "TEST_LEVER")
	var was_confirmed := service_confirmed
	service_confirmed = network.confirms_current_service(result)
	if service_confirmed and not was_confirmed:
		record("system_stabilized", test_context, "TEST_LEVER")
		on_service_stabilized(test_context)
	update_displays()

func test_launch_reaction() -> void:
	var throw := create_tween()
	throw.tween_property(router_lever, "rotation:z", -.63, .13)
	throw.tween_property(router_lever, "rotation:z", 0.0, .19)

func on_service_stabilized(context: Dictionary) -> void:
	record("standalone_success", context, "TEST_LEVER")

func animate_pulse(result: Dictionary, context: Dictionary) -> void:
	var backbone: Tween
	var rail: Tween
	var cross: Tween
	if result.launch.mode != "RAIL_ONLY":
		pulse.position = SOURCE
		pulse.show()
		backbone = create_tween()
		for entry in result.arrivals:
			if entry.channel != Network.CHANNEL:
				continue
			if entry.witness == "C":
				backbone.tween_property(pulse, "position", TURN, .22)
			backbone.tween_property(pulse, "position", witness_position(entry.witness), .25)
			backbone.tween_callback(on_arrival.bind(entry, context))
		if result.get("physical_interruption_location", "") == Network.INTERRUPTION:
			backbone.tween_property(pulse, "position", STOP - Vector3.RIGHT * .12, .23)
			backbone.tween_interval(.22)
		backbone.tween_callback(pulse.hide)
	if network.has_arrival(result, "RAIL_SOURCE", Network.SECONDARY):
		rail_pulse.position = RAIL_SOURCE
		rail_pulse.show()
		rail = create_tween()
		rail.tween_property(rail_pulse, "position", RAIL_SOURCE, .16)
		rail.tween_callback(on_arrival.bind(find_arrival(result, "RAIL_SOURCE"), context))
		rail.tween_property(rail_pulse, "position", RAIL_CORNER, .42)
		rail.tween_property(rail_pulse, "position", CROSSING, .32)
		rail.tween_property(rail_pulse, "position", RAIL_END, .22)
		rail.tween_property(rail_pulse, "position", RAIL_C, .19)
		rail.tween_callback(on_arrival.bind(find_arrival(result, "RAIL_C"), context))
		rail.tween_callback(rail_pulse.hide)
	if network.witnessed(result, "C_CROSS"):
		cross_pulse.position = CROSSING
		cross = create_tween()
		cross.tween_interval(.90)
		cross.tween_callback(cross_pulse.show)
		cross.tween_property(cross_pulse, "position", TURN, .22)
		cross.tween_property(cross_pulse, "position", Vector3(TURN.x, TURN.y, C_CROSS.z), .25)
		cross.tween_property(cross_pulse, "position", C_CROSS, .15)
		cross.tween_callback(on_arrival.bind(find_arrival(result, "C_CROSS"), context))
		cross.tween_callback(cross_pulse.hide)
	for motion in [backbone, rail, cross]:
		if motion != null and motion.is_running():
			await motion.finished

func find_arrival(result: Dictionary, witness: String) -> Dictionary:
	for entry in result.arrivals:
		if entry.witness == witness:
			return entry
	return {}

func witness_position(id: String) -> Vector3:
	match id:
		"A": return A
		"B_IN": return B_IN
		"B_OUT": return B_OUT
		"C": return C
		"AUX": return AUX
	return SOURCE

func on_arrival(arrival: Dictionary, test_context: Dictionary) -> void:
	var was_latched := not retained.is_empty() and network.witnessed(retained, arrival.witness)
	var contact: MeshInstance3D = contacts[arrival.witness]
	contact.material_override = charge
	var bounce := create_tween()
	contact_motion[arrival.witness] = bounce
	var rest := contact.position.y
	bounce.tween_property(contact, "position:y", rest + .08, .09)
	bounce.tween_property(contact, "position:y", rest, .10)
	bounce.tween_callback(func(): contact.material_override = charge if was_latched else mechanism)
	record("signal_pulse_progress", test_context.merged({"arrival": arrival}), arrival.witness)

func update_contact_receipts() -> void:
	for witness in contacts:
		if contact_motion.has(witness):
			contact_motion[witness].kill()
		var contact: MeshInstance3D = contacts[witness]
		var latched := network.witnessed(retained, witness)
		contact.position.y = contact_rest[witness] + (.055 if latched else 0.0)
		contact.material_override = charge if latched else mechanism
	contact_motion.clear()

func node_receipt(node: String) -> Dictionary:
	if retained.is_empty():
		return {}
	var physical: Array = []
	for arrival in retained.arrivals:
		if arrival.witness == node or (node == "B" and arrival.witness.begins_with("B_")) or (
			node == "A" and arrival.witness == "RAIL_SOURCE") or (node == "C" and arrival.witness in ["RAIL_C", "C_CROSS"]):
			physical.append(arrival)
	var receipt := {"pulse_id": retained.launch.pulse_id, "arrivals": physical,
		"sample": retained.reports[node], "launch_mode": retained.launch.mode, "previous_setup": network.is_previous(retained)}
	if node == "C" and retained.has("downstream_receipt"):
		receipt["downstream_receipt"] = retained.downstream_receipt
	if retained.has("branch_receipts") and node in ["A", "C"]:
		receipt["selected_route"] = retained.launch.selected_route
		receipt["rail_sample"] = retained.rail_reports.source if node == "A" else retained.rail_reports.receiver
		if node == "C":
			receipt["branch_receipts"] = retained.branch_receipts
	return receipt

func update_displays() -> void:
	var result_status := "NO TEST"
	if not retained.is_empty():
		result_status = "PREVIOUS TEST" if network.is_previous(retained) else "LAST TEST"
		result_status += " #%02d\nTESTED  %s / %s" % [retained.launch.pulse_id, retained.launch.mode, retained.launch.tap]
	if running:
		result_status += "\nPULSE IN TRANSIT"
	var route: String = network.setup().selected_route if start_family == "C" else "BACKBONE  |  " + network.mode
	views["router"].text = "TRANSFER TEST\n%s\n%s" % [
		route, "SERVICE CONFIRMED  #%02d" % retained.launch.pulse_id if service_confirmed else result_status]
	if views.has("connection"):
		views["connection"].text = "B OUT > C\n" + network.downstream_connection_state
	if views.has("separator"):
		views["separator"].text = "CHANNEL SEPARATOR\n" + network.cross_feed_state
		update_rail_displays()
	views["tap"].text = "MEASUREMENT TAP\n%s" % ("LIVE PICKUP" if network.tap == "LIVE" else "HOLD PORT")
	for node in ["A", "B", "C"]:
		var receipt := node_receipt(node)
		if receipt.is_empty():
			views[node].text = "NO TEST RECEIPT\n" + ("SAMPLE #00   NO SIGNAL" if node == "B" and start_family == "A" else "NO SAMPLE")
			continue
		var header := "%s #%02d" % ["PREVIOUS" if receipt.previous_setup else "TEST", receipt.pulse_id]
		var lines: Array[String] = [header]
		match node:
			"A":
				lines.append("LAUNCH   " + arrival_summary(receipt, "A"))
				lines.append(receipt.launch_mode)
			"B":
				lines.append("IN   " + arrival_summary(receipt, "B_IN"))
				lines.append("OUT   " + arrival_summary(receipt, "B_OUT"))
			"C":
				var received := arrival_summary(receipt, "C")
				if receipt.get("downstream_receipt", {}).get("state") == "NOT_TESTED":
					received = "NOT TESTED"
				lines.append("RECEIVER   " + received)
		lines.append("SAMPLE #%02d   %s" % [receipt.sample.pulse_id, "SIGNAL" if receipt.sample.detected else "NO SIGNAL"])
		views[node].text = "\n".join(lines)

func arrival_summary(receipt: Dictionary, witness: String) -> String:
	var arrivals: Array[String] = []
	for item in receipt.arrivals:
		if item.witness == witness:
			arrivals.append(item.channel if item.kind == "EXPECTED" else "UNEXPECTED " + item.channel)
	return "NO ARRIVAL" if arrivals.is_empty() else " / ".join(arrivals)

func record(kind: String, metadata: Dictionary, target := "") -> void:
	telemetry.record(kind, metadata, null, target if not target.is_empty() else null)

func export_trace(path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({"events": events}, "\t"))
	return OK

func build_router() -> void:
	var position := Vector3(-3.65, 0, .28)
	pedestal(position, Vector3(1.42, 1.08, .53))
	views["router"] = label(position + Vector3(0, 1.53, .29))
	box(self, position + Vector3(0, 1.49, .15), Vector3(1.42, .72, .15), dark)
	router_lever = box(self, position + Vector3(-.35, 1.04, .32), Vector3(.12, .29, .16), mechanism)
	selector = box(self, position + Vector3(.35, 1.04, .32), Vector3(.28, .075, .13), trim)
	selector.rotation.z = .42
	fixture("TEST_LEVER", "F  Test pulse", position + Vector3(-.35, 1.09, .32), Vector3(.42, .44, .28))
	fixture("ROUTE_SELECTOR", "F  Select both / backbone / twin rail" if start_family == "C" else "F  Change service mode", position + Vector3(.35, 1.09, .32), Vector3(.42, .44, .28))

func build_node(id: String, title: String, at: Vector3, witnesses: Array) -> void:
	var position := Vector3(at.x, 0, at.z - .36)
	pedestal(position, Vector3(1.17, 1.55, .38))
	mark(position + Vector3(0, 1.73, .21), title, "mb04.node." + id)
	views[id] = label(position + Vector3(0, 1.28, .225))
	box(self, position + Vector3(0, 1.27, .193), Vector3(1.11, .58, .035), dark)
	for index in range(witnesses.size()):
		var offset := 0.0 if witnesses.size() == 1 else (-.21 if index == 0 else .21)
		var dimensions := Vector3(.29, .085, .15) if id == "C" else Vector3(.14, .14, .15)
		contacts[witnesses[index]] = box(self, position + Vector3(offset, .84, .25), dimensions, mechanism)
		if id == "B":
			mark(position + Vector3(offset, .70, .34), "IN" if index == 0 else "OUT",
				"mb04.in" if index == 0 else "mb04.out")
	fixture(id, "F  Inspect " + id, position + Vector3(0, 1.29, .225), Vector3(1.08, .59, .15))

func build_tap() -> void:
	var at := Vector3(.55, 0, -1.65)
	pedestal(at, Vector3(.84, 1.05, .35))
	views["tap"] = label(at + Vector3(0, 1.34, .22))
	for x in [-.21, .21]:
		box(self, at + Vector3(x, .92, .19), Vector3(.22, .21, .08), dark)
	# The handle slides between two actual pickup faces.
	sample_tap = box(self, Vector3(0, .95, .27), Vector3(.16, .14, .13), mechanism)
	var rail := Node3D.new()
	rail.position = at
	add_child(rail)
	sample_tap.reparent(rail, false)
	sample_tap.position.x = -.21
	fixture("MEASUREMENT_TAP", "F  Move sampling connection", at + Vector3(0, .98, .25), Vector3(.78, .33, .22))

func build_downstream() -> void:
	build_conduit(B_OUT, STOP - Vector3.RIGHT * .17)
	build_conduit(STOP + Vector3.RIGHT * .17, TURN)
	for side in [-1, 1]:
		box(self, STOP + Vector3.RIGHT * side * .18, Vector3(.13, .14, .19), dark)
	downstream_contact = box(self, STOP, Vector3(.37, .09, .12), mechanism)
	downstream_contact.rotation.y = PI / 2 if network.downstream_connection_state == "OPEN" else 0.0
	views["connection"] = label(STOP + Vector3(0, .42, .16))
	fixture("DOWNSTREAM_CONNECTION", "F  Turn downstream contact", STOP + Vector3(0, .12, .07), Vector3(.32, .29, .30))

func build_secondary() -> void:
	for segment in [[RAIL_SOURCE, RAIL_CORNER], [RAIL_CORNER, RAIL_END], [RAIL_END, RAIL_C]]:
		var offset := Vector3.FORWARD if segment[0].z == segment[1].z else Vector3.RIGHT
		for side in [-1, 1]:
			build_conduit(segment[0] + offset * side * .09, segment[1] + offset * side * .09)
	for point in [RAIL_SOURCE, RAIL_CORNER, CROSSING, RAIL_END]:
		box(self, point - Vector3.UP * .10, Vector3(.28, .05, .28), dark)
		label(point + Vector3.UP * .18).text = "||"
	mark(RAIL_SOURCE + Vector3(0, .43, .12), "|| TWIN RAIL", "mb04.rail.mark")
	mark(A + Vector3(0, -.18, .32), "| BACKBONE", "mb04.backbone.mark")
	contacts["RAIL_SOURCE"] = box(self, RAIL_SOURCE, Vector3(.28, .06, .105), mechanism)
	contacts["RAIL_C"] = box(self, RAIL_C, Vector3(.28, .06, .105), mechanism)
	contacts["C_CROSS"] = box(self, C_CROSS, Vector3(.13, .13, .13), mechanism)
	build_conduit(Vector3(TURN.x, TURN.y, C_CROSS.z), C_CROSS)
	label(RAIL_C + Vector3.UP * .19).text = "||"
	label(C_CROSS + Vector3.UP * .20).text = "X"
	var midpoint := (CROSSING + Vector3(CROSSING.x, STOP.y, CROSSING.z)) * .5
	separator = box(self, midpoint, Vector3(.13, .25, .095), mechanism)
	views["separator"] = label(CROSSING + Vector3(-.16, .52, .16))
	fixture("CHANNEL_SEPARATOR", "F  Lift or lower cross-link", CROSSING + Vector3(0, .03, .07), Vector3(.34, .35, .30))
	views["rail_a"] = label(RAIL_SOURCE + Vector3(0, -.23, .12))
	views["rail_c"] = label(Vector3(3.91, 1.18, -3.315))
	pedestal(Vector3(3.91, 0, -3.49), Vector3(.24, 1.16, .24))
	box(self, Vector3(3.91, 1.18, -3.34), Vector3(.95, .59, .034), dark)
	for readout in [views["rail_a"], views["rail_c"]]:
		readout.pixel_size = .00165
	rail_pulse = box(self, RAIL_SOURCE, Vector3(.25, .06, .095), charge)
	cross_pulse = box(self, CROSSING, Vector3(.105, .12, .105), charge)
	rail_pulse.hide()
	cross_pulse.hide()

func update_rail_displays() -> void:
	if retained.is_empty():
		views["rail_a"].text = "NO TEST RECEIPT"
		views["rail_c"].text = "|| TWIN RAIL / X CROSS PORT\nNO TEST RECEIPT"
		return
	var prefix := "PREVIOUS" if network.is_previous(retained) else "TEST"
	var route: String = retained.launch.selected_route
	var header := "%s #%02d  %s" % [prefix, retained.launch.pulse_id, route]
	var source: Dictionary = retained.rail_reports.source
	var receiver: Dictionary = retained.rail_reports.receiver
	var crossed: bool = retained.branch_receipts.unexpected_branch.arrived
	views["rail_a"].text = "%s\n|| SOURCE  %s" % [header, "ARRIVED" if source.detected else "NO ARRIVAL"]
	views["rail_c"].text = "%s\n|| RECEIVER  %s\nX  %s\n|| SAMPLE #%02d  %s" % [
		header, "ARRIVED" if receiver.detected else "NO ARRIVAL",
		"UNEXPECTED || ARRIVAL" if crossed else "NO ARRIVAL",
		receiver.pulse_id, "SIGNAL" if receiver.detected else "NO SIGNAL"]

func build_conduit(from: Vector3, to: Vector3) -> void:
	var distance := from.distance_to(to)
	var size := Vector3(distance, .055, .09) if absf(to.x - from.x) > absf(to.z - from.z) else Vector3(.09, .055, distance)
	box(self, (from + to) * .5 - Vector3.UP * .055, size, trim)

func build_room() -> void:
	pedestal(Vector3(0, -.2, 0), Vector3(9, .2, 8))
	for x in [-4.5, 4.5]:
		pedestal(Vector3(x, 0, 0), Vector3(.18, 3, 8))
	for z in [-4, 4]:
		pedestal(Vector3(0, 0, z), Vector3(9, 3, .18))
	pedestal(Vector3(2.77, 0, -.55), Vector3(1.35, 2.1, .18))
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(.83, .90, 1)
	environment.environment.ambient_light_energy = .78
	add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48, -22, 0)
	light.light_energy = .75
	add_child(light)

func build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := Control.new()
	layer.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var reticle := Label.new()
	reticle.text = "+"
	panel.add_child(reticle)
	reticle.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	reticle.offset_left = -8
	reticle.offset_top = -12
	prompt_label = Label.new()
	panel.add_child(prompt_label)
	prompt_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_label.offset_left = -240
	prompt_label.offset_right = 240
	prompt_label.offset_top = -55
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func bind_inputs() -> void:
	for item in [["move_left", KEY_A], ["move_right", KEY_D], ["move_forward", KEY_W], ["move_back", KEY_S],
		["interact", KEY_F], ["release_mouse", KEY_ESCAPE], ["rotate_left", KEY_R], ["rotate_right", KEY_T]]:
		if not InputMap.has_action(item[0]):
			InputMap.add_action(item[0])
		var input := InputEventKey.new()
		input.physical_keycode = item[1]
		InputMap.action_add_event(item[0], input)
	if not InputMap.has_action("place"):
		InputMap.add_action("place")

func fixture(id: String, prompt_text: String, at: Vector3, dimensions: Vector3) -> void:
	var target := Fixture.new()
	target.name = id
	target.interaction_id = id
	target.bay = self
	target.prompt_text = prompt_text
	target.position = at
	target.bounds = dimensions
	add_child(target)
	fixtures[id] = target

func pedestal(at: Vector3, dimensions: Vector3) -> void:
	var center := at + Vector3.UP * dimensions.y * .5
	box(self, center, dimensions, shell)
	var body := StaticBody3D.new()
	body.position = center
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = dimensions
	collision.shape = shape
	body.add_child(collision)
	add_child(body)

func label(at: Vector3) -> Label3D:
	var readout := Label3D.new()
	readout.position = at
	readout.pixel_size = .002
	readout.font_size = 32
	readout.outline_size = 4
	add_child(readout)
	return readout

func material(color: Color, energy := 0.0) -> StandardMaterial3D:
	var surface := StandardMaterial3D.new()
	surface.albedo_color = color
	surface.emission_enabled = energy > 0
	surface.emission = color
	surface.emission_energy_multiplier = energy
	return surface

func box(parent: Node3D, at: Vector3, dimensions: Vector3, surface: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = dimensions
	part.mesh = shape
	part.material_override = surface
	part.position = at
	parent.add_child(part)
	return part
