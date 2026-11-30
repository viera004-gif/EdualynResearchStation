extends "res://scripts/intervention/mb04/signal_sector.gd"
## Localized room presentation. The base sector owns snapshots, witnesses and arrival timing.

var localization: Node
var rack_lamps: Array[MeshInstance3D] = []
var rack_blades: Array[MeshInstance3D] = []
var edge: StandardMaterial3D
var rail_skin: StandardMaterial3D
var deck_skin: StandardMaterial3D
var safety_skin: StandardMaterial3D

func build_room() -> void:
	shell = material(Color(.12, .19, .23))
	shell.metallic = .36
	shell.roughness = .67
	dark = material(Color(.032, .063, .08))
	trim = material(Color(.53, .65, .69))
	trim.metallic = .55
	trim.roughness = .58
	mechanism = material(Color(.88, .56, .24))
	mechanism.metallic = .24
	edge = material(Color(.25, .37, .42))
	rail_skin = material(Color(.55, .45, .34))
	deck_skin = material(Color(.19, .24, .27))
	safety_skin = material(Color(.65, .38, .13))
	super.build_room()
	box(self, Vector3(0, 2.96, 0), Vector3(8.79, .12, 7.79), dark)
	for x in [-3, 0, 3]:
		box(self, Vector3(x, .006, 0), Vector3(2.96, .012, 7.69), deck_skin)
	for x in [-4.30, 4.30]:
		box(self, Vector3(x, .12, 0), Vector3(.12, .24, 7.72), edge)
		box(self, Vector3(x, 2.78, 0), Vector3(.15, .28, 7.72), dark)
		for z in [-3, -1, 1, 3]:
			box(self, Vector3(x, 1.42, z), Vector3(.13, 2.83, .21), edge)
	for z in [-3.84, 3.84]:
		box(self, Vector3(0, 2.78, z), Vector3(8.49, .21, .13), edge)
	for z in [-2.55, .50, 2.91]:
		box(self, Vector3(0, 2.85, z), Vector3(8.42, .12, .17), edge)
	for x in [-3.85, -1.96, .06, 1.96, 3.85]:
		box(self, Vector3(x, 2.57, -3.83), Vector3(1.20, .05, .08), charge)
	for z in [1.45, 2.1, 2.73, 3.36]:
		for x in [-2.04, 1.65]:
			box(self, Vector3(x, .014, z), Vector3(.048, .013, .30), safety_skin)
	var nameplate := mark(Vector3(0, 2.37, -3.78), "SIGNAL SECTOR", "mb04.sector")
	nameplate.pixel_size = .0037
	var rack_at := Vector3(2.77, 0, -.43)
	box(self, rack_at + Vector3.UP * 1.10, Vector3(1.40, 1.94, .26), edge)
	box(self, rack_at + Vector3(0, 1.20, .15), Vector3(1.30, 1.54, .09), dark)
	mark(rack_at + Vector3(0, 2.04, .18), "", "mb04.rack")
	views["rack"] = label(rack_at + Vector3(0, 1.71, .205))
	for index in range(4):
		var height := 1.37 - index * .24
		rack_blades.append(box(self, rack_at + Vector3(-.03, height, .20), Vector3(1.12, .155, .08), shell))
		rack_lamps.append(box(self, rack_at + Vector3(.44, height, .276), Vector3(.12, .055, .020), mechanism))
	var environment := find_children("*", "WorldEnvironment", false, false)[0] as WorldEnvironment
	environment.environment.background_color = Color(.026, .037, .052)
	environment.environment.ambient_light_color = Color(.72, .83, 1)
	environment.environment.ambient_light_energy = .74

func build_router() -> void:
	super.build_router()
	box(self, Vector3(-3.65, .74, .55), Vector3(1.18, .46, .045), edge)
	box(self, Vector3(-3.65, .44, .556), Vector3(1.23, .11, .052), dark)
	box(self, Vector3(-4.03, .91, .60), Vector3(.24, .065, .11), safety_skin)
	box(self, Vector3(-3.27, .91, .60), Vector3(.33, .065, .11), dark)
	views["router"].pixel_size = .00147

func build_node(id: String, title: String, at: Vector3, witnesses: Array) -> void:
	super.build_node(id, title, at, witnesses)
	var z := at.z - .132
	var frame_width := 1.17
	match id:
		"A":
			box(self, Vector3(at.x, .42, z), Vector3(.48, .52, .09), edge)
			box(self, Vector3(at.x, .30, z + .05), Vector3(.30, .08, .045), safety_skin)
		"B":
			for side in [-1, 1]:
				box(self, Vector3(at.x + side * .40, .46, z), Vector3(.20, .55, .09), edge)
			box(self, Vector3(at.x, .37, z + .025), Vector3(.25, .22, .06), dark)
		"C":
			box(self, Vector3(at.x, .48, z), Vector3(.85, .21, .16), edge)
			box(self, Vector3(at.x, .35, z + .09), Vector3(.63, .055, .05), trim)
	box(self, Vector3(at.x, .99, z), Vector3(frame_width, .046, .055), edge)
	views[id].pixel_size = .00155

func build_conduit(from: Vector3, to: Vector3) -> void:
	var along_x := absf(to.x - from.x) > absf(to.z - from.z)
	var length := from.distance_to(to)
	var rail := from.y > .70
	var center := (from + to) * .5
	var dims := Vector3(length, .045, .075) if along_x else Vector3(.075, .045, length)
	box(self, center - Vector3.UP * .057, dims, rail_skin if rail else trim)
	dims.y = .059
	if along_x:
		dims.z += .077 if not rail else .025
	else:
		dims.x += .077 if not rail else .025
	box(self, center - Vector3.UP * .104, dims, dark)

func mark(at: Vector3, _fallback: String, key: String) -> Label3D:
	var engraving := label(at)
	engraving.pixel_size = .00165
	engraving.outline_size = 2
	engraving.modulate = Color(.74, .84, .87)
	localization.bind_label(engraving, key)
	return engraving

func update_displays() -> void:
	var router_lines := [word("router"), selected_route(network.setup())]
	if service_confirmed:
		router_lines.append(word("confirmed") + test_number(retained.launch.pulse_id))
	elif retained.is_empty():
		router_lines.append(word("no_test"))
	else:
		router_lines.append(receipt_header())
		router_lines.append(selected_route(retained.launch))
	if running:
		router_lines.append(word("in_transit"))
	views["router"].text = "\n".join(router_lines)
	views["tap"].text = word("tap") + "\n" + word("live" if network.tap == "LIVE" else "hold")
	if views.has("connection"):
		views["connection"].text = word("b_to_c") + "\n" + word("seated" if network.downstream_connection_state == "SEATED" else "open")
	if views.has("separator"):
		views["separator"].text = word("separator") + "\n" + word("separated" if network.cross_feed_state == "SEPARATED" else "bridged")
		update_rail_displays()
	views["rack"].text = word("rack_active" if service_confirmed else "rack_idle")
	for id in ["A", "B", "C"]:
		var receipt := node_receipt(id)
		if receipt.is_empty():
			views[id].text = word("no_test") + "\n" + (
				word("older") + test_number(0) if id == "B" and start_family == "A" else word("no_sample"))
			continue
		var lines := [receipt_header()]
		match id:
			"A":
				lines.append(word("source") + "  " + physical_state("A"))
				lines.append(selected_route(retained.launch))
			"B":
				lines.append(word("in") + "  " + physical_state("B_IN"))
				lines.append(word("out") + "  " + physical_state("B_OUT"))
			"C":
				lines.append(word("receiver") + "  " + physical_state("C"))
		lines.append(sample_line(receipt.sample))
		views[id].text = "\n".join(lines)

func update_rail_displays() -> void:
	if retained.is_empty():
		views["rail_a"].text = word("no_test")
		views["rail_c"].text = word("rail.mark") + " / X\n" + word("no_test")
		return
	var expected: bool = retained.branch_receipts.expected_branch.arrived
	var crossed: bool = retained.branch_receipts.unexpected_branch.arrived
	views["rail_a"].text = receipt_header() + "\n|| " + word("arrived" if expected else "not_tested")
	views["rail_c"].text = "\n".join([receipt_header(), channel_selection(retained.launch),
		"|| " + word("receiver") + "  " + word("arrived" if expected else "not_tested"),
		"X  " + (word("unexpected") + " ||" if crossed else word("missing")),
		sample_line(retained.rail_reports.receiver)])

func physical_state(witness: String) -> String:
	if retained.launch.mode == "RAIL_ONLY":
		return word("not_tested")
	return word("backbone" if network.has_arrival(retained, witness) else "missing")

func word(key: String) -> String:
	return localization.text("mb04." + key)

func selected_route(setup: Dictionary) -> String:
	if start_family == "C":
		return channel_selection(setup) + " / " + word("normal" if setup.mode == "NORMAL" else "isolated")
	return word("backbone") + " / " + word("normal" if setup.mode == "NORMAL" else "isolated")

func channel_selection(setup: Dictionary) -> String:
	match setup.selected_route:
		"BOTH": return word("both")
		Network.SECONDARY: return word("rail")
	return word("backbone")

func receipt_header() -> String:
	return word("previous" if network.is_previous(retained) else "current") + test_number(retained.launch.pulse_id)

func test_number(id: int) -> String:
	return " #%02d" % id

func sample_line(report: Dictionary) -> String:
	return word("older" if report.sample_state == "STALE" else "sample") + test_number(report.pulse_id) + "  " + word("signal" if report.detected else "silent")

func light_monitoring_rack() -> void:
	var wave := create_tween()
	for index in range(rack_lamps.size()):
		wave.tween_callback(engage_monitoring_blade.bind(index))
		wave.tween_interval(.09)

func engage_monitoring_blade(index: int) -> void:
	rack_lamps[index].material_override = charge
	var blade := rack_blades[index]
	move_control(blade, "position:z", blade.position.z + .022)
