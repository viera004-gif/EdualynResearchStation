extends Node3D

const Model := preload("res://scripts/intervention/mb05/dual_system_model.gd")
const Walker := preload("res://scripts/player/first_person.gd")
const DRIVE_MODES := ["parked", "isolated", "service"]
const MODE_NAMES := {"feeder_load": "FEEDER LOAD", "pump_restart": "PUMP RESTART",
	"circulation": "CIRCULATION", "linked_load": "LINKED LOAD"}
const OUTCOMES := {"not_tested": "NOT TESTED", "parked": "PARKED", "isolated": "ISOLATED",
	"auxiliary_pump_only": "PUMP BRANCH ONLY", "thermal_permit_unavailable": "THERMAL HOLD",
	"protection_not_rearmed": "RESET REQUIRED", "non_service_route": "ROUTE OUT OF SERVICE",
	"load_accepted": "LOAD ACCEPTED"}

class Fixture extends Area3D:
	var gallery: Node
	var id: String
	var caption: String
	var interaction_id: String:
		get: return id

	func scan_status() -> String:
		return gallery.scan_status_for(id)

	func prompt() -> String:
		return caption

	func interact(_player: Node) -> void:
		gallery.operate(id)

@export_enum("A", "B", "C") var start_family := "A"
var model: Model
var player: CharacterBody3D
var fixtures := {}
var receipts := {}
var palette := {}
var handles := {}
var strips := {}
var sounds := {}
var contact: MeshInstance3D
var outgoing: MeshInstance3D
var rotor: Node3D
var drive_rotor: Node3D
var return_column: MeshInstance3D
var permit_pin: MeshInstance3D
var latch: MeshInstance3D
var rating_plate: Label3D
var live_flow: Label3D
var drive_readout: Label3D
var prompt_label: Label
var pump_moving := false
var drive_moving := false
var running := false
var completed := false
var visible_step := ""
var _zone := ""
var _latch_motion: Tween
var _trace_path := ""

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if _standalone() and arg in ["--mb05-family=A", "--mb05-family=B", "--mb05-family=C"]:
			start_family = arg.right(1)
	var run_id := Crypto.new().generate_random_bytes(16).hex_encode()
	if "--mb05-record-trace" in OS.get_cmdline_user_args():
		var directory := "res://.cache/mb05_phase2"
		if DirAccess.make_dir_recursive_absolute(directory) == OK:
			_trace_path = "%s/run_%s.json" % [directory, run_id]
	model = Model.new(start_family, run_id)
	_build_palette()
	_build_room()
	_build_feeder()
	_build_cooling()
	_build_drive()
	_build_sounds()
	_bind_inputs()
	player = _make_player()
	player.bay = self
	player.position = Vector3(0, .04, 4.1)
	add_child(player)
	_build_prompt()
	_refresh()

func _standalone() -> bool:
	return true

func _make_player() -> CharacterBody3D:
	return Walker.new()

func scan_status_for(_id: String) -> String:
	return ""

func _phrase(value: String, values: Dictionary = {}) -> String:
	return value.format(values)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_flush_trace()

func _process(delta: float) -> void:
	if pump_moving:
		rotor.rotate_z(delta * 13.0)
	if drive_moving:
		drive_rotor.rotate_z(delta * 7.0)
	var target = player.target()
	var prompt := ""
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		prompt = _phrase("Click to look")
	elif target != null:
		prompt = ("F   " if target is Fixture else "") + _phrase(target.prompt())
	if prompt_label.text != prompt:
		prompt_label.text = prompt
	var p := player.position
	var next_zone := "aisle"
	if p.z < -2.8:
		next_zone = "drive"
	elif p.z < 1.5 and absf(p.x) > 1.0:
		next_zone = "feeder" if p.x < 0 else "cooling"
	if next_zone != _zone:
		_zone = next_zone
		model.record_approach(_zone)

func operate(id: String) -> void:
	if id in ["feeder", "pump", "manifold", "protection"]:
		model.inspect(id)
		return
	if completed:
		return
	var current := model.state()
	match id:
		"feeder_load", "pump_restart", "circulation", "linked_load":
			if not running:
				_run_test(id)
			return
		"route":
			model.set_feeder_route("AUXILIARY" if current.power.feeder_route == "MAIN" else "MAIN")
		"contact":
			model.set_feeder_contact("seated" if current.power.feeder_contact == "marginal" else "marginal")
		"bypass":
			model.set_bypass("service" if current.cooling.bypass == "divert" else "divert")
		"drive_mode":
			model.set_drive_mode(DRIVE_MODES[(DRIVE_MODES.find(current.drive_mode) + 1) % DRIVE_MODES.size()])
		"reset":
			model.reset_protection()
			if not running:
				_animate_reset()
	_refresh()

func _run_test(mode: String) -> void:
	model.launch_test(mode)
	var preview := model.preview_test()
	running = true
	visible_step = "launch"
	_refresh()
	var lever := create_tween()
	lever.tween_property(handles[mode], "rotation:z", -.70, .10)
	lever.tween_property(handles[mode], "rotation:z", 0.0, .20)
	_apply_flow(0, 0)
	pump_moving = false
	drive_moving = false
	permit_pin.position.y = 1.63
	latch.rotation.z = -.62
	_show_feeder("not_tested", false, preview.power.feeder_route)
	var steps: Array = ["feeder_selected"]
	steps.append_array(preview.sequence)
	steps.append_array(["flow_settled", "thermal_permit_checked", "protection_checked", "drive_outcome"])
	for index in range(steps.size()):
		var step: String = steps[index]
		visible_step = step
		model.record_witness(preview, step, index + 1)
		_present_step(step, preview)
		await get_tree().create_timer(.22 if step != "return_started" else .42).timeout
	var result := model.resolve_test()
	running = false
	visible_step = ""
	completed = model.state().completion_eligible
	_refresh()
	if completed:
		if _standalone():
			model.record_standalone_completion(result)
		_flush_trace()
		_play("accept", drive_rotor.global_position)
	elif result.mode == "linked_load":
		_play("drop", drive_rotor.global_position)

func _present_step(step: String, result: Dictionary) -> void:
	match step:
		"feeder_selected", "pump_supply_present":
			_show_feeder("held" if result.power.feeder_route == "MAIN" else "not_tested",
				step == "pump_supply_present", result.power.feeder_route)
		"pump_responded":
			pump_moving = true
			_play("pump", rotor.global_position)
		"return_started":
			_apply_flow(result.cooling.initial_return, 100 - result.cooling.initial_return)
		"main_contact_released":
			_show_feeder("released", true, result.power.feeder_route)
			_play("release", contact.global_position)
		"main_outgoing_dropped":
			_show_feeder("held", false, result.power.feeder_route)
			_play("drop", outgoing.global_position)
		"pump_supply_dropped":
			_show_feeder(result.power.main_contact_under_demand, false, result.power.feeder_route)
			pump_moving = false
		"return_decayed":
			_apply_flow(0, 0)
		"flow_settled":
			_apply_flow(result.cooling.coolant_return, result.cooling.bypass_flow)
		"thermal_permit_checked":
			permit_pin.position.y = 1.84 if result.cooling.thermal_permit else 1.63
		"protection_checked":
			latch.rotation.z = 0.0 if result.protection.rearmed else -.62
		"drive_outcome":
			drive_moving = result.drive.outcome == "load_accepted"

func _refresh() -> void:
	var live := model.state()
	var result := model.retained_evidence()
	handles.route.rotation.z = .62 if live.power.feeder_route == "MAIN" else -.62
	handles.contact.rotation.z = .42 if live.power.feeder_contact == "marginal" else 0.0
	handles.bypass.rotation.z = -.72 if live.cooling.bypass == "divert" else .72
	handles.drive_mode.rotation.z = [.65, 0.0, -.65][DRIVE_MODES.find(live.drive_mode)]
	rating_plate.text = _phrase("AUX  /  PUMP + DRIVE" if live.power.auxiliary_rating == "pump_and_drive" else "AUX  /  PUMP ONLY")
	var stamp := _phrase("NO TEST RECORDED")
	if not result.is_empty():
		stamp = "%s  #%s  %s" % [_phrase("PREVIOUS" if result.previous else "CURRENT"),
			result.test_uuid.get_slice(":", 1), _phrase(MODE_NAMES[result.mode])]
		receipts.feeder.text = stamp + "\n" + _phrase("{route}  |  CONTACT {contact}\nOUTGOING {supply}",
			{"route": _phrase(result.power.feeder_route), "contact": _word(result.power.main_contact_under_demand),
				"supply": _word(result.power.load_test_state)})
		receipts.cooling.text = stamp + "\n" + _phrase("PUMP {response} / {running}\nDRIVE RETURN {flow} / 100",
			{"response": _phrase("RESPONDED" if result.cooling.pump_initial_response else "IDLE"),
				"running": _phrase("SUSTAINED" if result.cooling.pump_sustained else "STOPPED"), "flow": result.cooling.coolant_return})
		receipts.drive.text = stamp + "\n" + _phrase("PERMIT {permit}  |  {latch}\n{outcome}",
			{"permit": _phrase("IN" if result.cooling.thermal_permit else "OUT"),
				"latch": _word(result.protection.state), "outcome": _phrase(OUTCOMES[result.drive.outcome])})
	else:
		for panel in receipts.values():
			panel.text = stamp
	if running:
		drive_readout.text = _phrase("TEST IN PROGRESS")
		return
	pump_moving = live.cooling.pump_sustained
	drive_moving = live.whole_system_stable
	_apply_flow(live.cooling.coolant_return, live.cooling.bypass_flow)
	permit_pin.position.y = 1.84 if live.cooling.thermal_permit else 1.63
	if not (_latch_motion and _latch_motion.is_running()):
		latch.rotation.z = 0.0 if live.protection.rearmed else -.62
	drive_readout.text = _phrase("SECTOR IN SERVICE") if completed else _word(live.drive_mode)
	var witness: String = result.power.main_contact_under_demand if not result.is_empty() else "not_tested"
	# The hinged blade and drop flag latch independently of the live branch lights.
	_show_feeder(witness, live.power.pump_branch_supply, live.power.feeder_route)
	if not result.is_empty():
		_set_outgoing_flag(result.power.load_test_state == "dropped")

func _animate_reset() -> void:
	if _latch_motion:
		_latch_motion.kill()
	var armed: bool = model.state().protection.rearmed
	_latch_motion = create_tween()
	_latch_motion.tween_property(latch, "rotation:z", .17, .12)
	_latch_motion.tween_property(latch, "rotation:z", 0.0 if armed else -.62, .20)
	_play("release" if armed else "drop", latch.global_position)

func _show_feeder(witness: String, supplied: bool, route: String) -> void:
	contact.rotation.z = -.87 if witness == "released" else 0.0
	_set_outgoing_flag(not supplied)
	_paint("main", "supply" if supplied and route == "MAIN" else "dark")
	_paint("aux", "supply" if supplied and route == "AUXILIARY" else "dark")
	_paint("branch", "supply" if supplied else "dark")

func _set_outgoing_flag(dropped: bool) -> void:
	outgoing.position.y = 1.56 if dropped else 1.87
	outgoing.material_override = palette.warning if dropped else palette.metal

func _apply_flow(useful: int, bypass_flow: int) -> void:
	return_column.scale.y = maxf(.06, useful / 100.0)
	return_column.position.y = .98 + .37 * return_column.scale.y
	_paint("return", "flow" if useful >= Model.RETURN_THRESHOLD else ("low_flow" if useful > 0 else "dark"))
	_paint("bypass", "flow" if bypass_flow > 0 else "dark")
	live_flow.text = _phrase("LIVE RETURN  {flow}\nBYPASS  {bypass}", {"flow": useful, "bypass": bypass_flow})

func _word(value: String) -> String:
	return _phrase(value.to_upper().replace("_", " "))

func _paint(id: String, material: String) -> void:
	for mesh in strips[id]:
		mesh.material_override = palette[material]

func _build_palette() -> void:
	for entry in [["floor", "293743"], ["wall", "394958"], ["panel", "17242e"],
		["trim", "586d7b"], ["metal", "c5d4da"], ["handle", "d89d54"],
		["warning", "f4a957"], ["dark", "192b34"], ["supply", "f0c66e"],
		["flow", "55dccf"], ["low_flow", "397e8a"]]:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(entry[1])
		mat.roughness = .82
		if entry[0] in ["warning", "supply", "flow", "low_flow"]:
			mat.emission_enabled = true
			mat.emission = mat.albedo_color
			mat.emission_energy_multiplier = .8
		palette[entry[0]] = mat

func _build_room() -> void:
	_solid(Vector3(0, -.18, 0), Vector3(10, .36, 11), "floor")
	_solid(Vector3(-5.1, 1.65, 0), Vector3(.22, 3.3, 11), "wall")
	_solid(Vector3(5.1, 1.65, 0), Vector3(.22, 3.3, 11), "wall")
	_solid(Vector3(0, 1.65, -5.5), Vector3(10, 3.3, .22), "wall")
	_solid(Vector3(0, 1.65, 5.5), Vector3(10, 3.3, .22), "wall")
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("18252f")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("e5edf2")
	env.environment.ambient_light_energy = .78
	add_child(env)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-53, -21, 0)
	light.light_energy = .8
	add_child(light)
	_box(Vector3(0, .006, 1.4), Vector3(.05, .012, 7.6), "trim")
	_label("DUAL-SYSTEM SERVICE GALLERY", Vector3(0, 2.94, -5.34), .008)

func _build_feeder() -> void:
	_solid(Vector3(-2.6, 1.24, -1.30), Vector3(3.40, 2.48, .55), "panel")
	_label("01    FEEDER CABINET", Vector3(-2.60, 2.35, -.98), .006)
	_label("MAIN  /  [ I ]", Vector3(-3.47, 2.10, -.97), .0034)
	_label("OUTGOING  /  [ > ]", Vector3(-1.74, 2.10, -.97), .0034)
	_box(Vector3(-3.47, 1.72, -.96), Vector3(.75, .48, .09), "trim")
	_box(Vector3(-1.74, 1.72, -.96), Vector3(.75, .48, .09), "trim")
	contact = _box(Vector3(-3.47, 1.76, -.89), Vector3(.57, .11, .08), "metal")
	outgoing = _box(Vector3(-1.74, 1.87, -.89), Vector3(.18, .16, .08), "metal")
	_box(Vector3(-2.57, 1.78, -1.00), Vector3(1.11, .15, .10), "trim")
	receipts.feeder = _label("", Vector3(-2.58, 1.25, -.95), .0029)
	rating_plate = _label("", Vector3(-2.58, 2.02, -.93), .0024)
	_control("route", "SELECT ROUTE", Vector3(-3.55, .86, -.80))
	_label("I  MAIN", Vector3(-3.86, 1.04, -.92), .0022)
	_label("II  AUX", Vector3(-3.24, 1.04, -.92), .0022)
	_control("contact", "MAIN CONTACT", Vector3(-2.60, .86, -.80))
	_control("feeder_load", "FEEDER LOAD", Vector3(-1.65, .86, -.80))
	_fixture("feeder", "Inspect feeder witnesses", Vector3(-2.58, 1.67, -.78), Vector3(2.7, .64, .23))
	# MAIN uses one broad bus. AUX uses a pair of narrow runs.
	strips.main = [_box(Vector3(-2.59, .23, -.95), Vector3(2.72, .12, .15), "dark")]
	strips.aux = [_box(Vector3(-2.59, .36, -.95), Vector3(2.72, .032, .10), "dark"),
		_box(Vector3(-2.59, .43, -.95), Vector3(2.72, .032, .10), "dark")]
	strips.branch = [_box(Vector3(0, .035, -.42), Vector3(4.74, .07, .15), "dark"),
		_box(Vector3(-2.34, .04, -.68), Vector3(.12, .075, .56), "dark"),
		_box(Vector3(2.34, .04, -.68), Vector3(.12, .075, .56), "dark"),
		_box(Vector3(-2.34, .15, -.60), Vector3(.12, .28, .12), "dark"),
		_box(Vector3(2.34, .18, -.60), Vector3(.12, .34, .12), "dark")]
	_label("LIVE PUMP SUPPLY", Vector3(0, .15, -.36), .0028)

func _build_cooling() -> void:
	_solid(Vector3(2.60, 1.24, -1.30), Vector3(3.40, 2.48, .55), "panel")
	_label("02    PUMP & MANIFOLD", Vector3(2.60, 2.35, -.98), .006)
	rotor = _wheel(Vector3(1.66, 1.78, -.89), .64)
	_label("IMPELLER", Vector3(1.66, 2.20, -.86), .0031)
	_box(Vector3(3.70, 1.35, -.95), Vector3(.34, .78, .12), "trim")
	return_column = _box(Vector3(3.70, 1.35, -.86), Vector3(.20, .74, .10), "flow")
	live_flow = _label("", Vector3(3.11, 1.87, -.96), .0035)
	receipts.cooling = _label("", Vector3(2.51, 1.24, -.94), .0029)
	_control("pump_restart", "PUMP RESTART", Vector3(1.59, .86, -.80))
	_control("circulation", "CIRCULATION TEST", Vector3(2.62, .86, -.80))
	_control("bypass", "BYPASS VALVE", Vector3(3.66, .86, -.80))
	_label("RETURN", Vector3(3.37, 1.07, -.93), .0024)
	_label("DIVERT", Vector3(3.98, 1.07, -.93), .0024)
	_fixture("pump", "Inspect pump", Vector3(1.67, 1.80, -.74), Vector3(.75, .67, .20))
	_fixture("manifold", "Inspect return and bypass", Vector3(3.28, 1.64, -.74), Vector3(1.20, .75, .20))
	strips.bypass = [_box(Vector3(3.20, .39, -.91), Vector3(1.47, .13, .13), "dark"),
		_box(Vector3(3.87, .60, -.91), Vector3(.13, .42, .13), "dark")]
	strips.return = [_box(Vector3(3.84, .06, -2.52), Vector3(.25, .12, 4.10), "dark"),
		_box(Vector3(2.44, .06, -4.51), Vector3(2.9, .12, .25), "dark"),
		_box(Vector3(1.04, .20, -4.51), Vector3(.23, .40, .23), "dark"),
		_box(Vector3(3.83, .28, -.74), Vector3(.23, .54, .23), "dark")]
	_label("TO DRIVE  >>>", Vector3(3.86, .22, -1.1), .0032)

func _build_drive() -> void:
	_solid(Vector3(0, 1.25, -4.94), Vector3(4.50, 2.50, .53), "panel")
	_label("03    PROTECTED DRIVE", Vector3(0, 2.38, -4.64), .006)
	drive_rotor = _wheel(Vector3(0, 1.82, -4.60), .67)
	_label("THERMAL PERMIT", Vector3(-1.45, 2.08, -4.64), .0033)
	_label("PROTECTION", Vector3(1.45, 2.08, -4.64), .0033)
	_box(Vector3(-1.45, 1.75, -4.63), Vector3(.62, .41, .10), "trim")
	permit_pin = _box(Vector3(-1.45, 1.63, -4.55), Vector3(.24, .14, .10), "flow")
	_box(Vector3(1.45, 1.75, -4.63), Vector3(.65, .41, .10), "trim")
	latch = _box(Vector3(1.45, 1.78, -4.54), Vector3(.51, .11, .10), "handle")
	receipts.drive = _label("", Vector3(0, 1.23, -4.62), .0031)
	drive_readout = _label("", Vector3(0, .44, -4.63), .0045)
	_control("drive_mode", "DRIVE MODE", Vector3(-1.45, .87, -4.46))
	_control("linked_load", "COMMISSION", Vector3(0, .87, -4.46))
	_control("reset", "RE-ARM", Vector3(1.45, .87, -4.46))
	_fixture("protection", "Inspect protection witnesses", Vector3(1.45, 1.77, -4.45), Vector3(.72, .55, .20))

func _control(id: String, caption: String, at: Vector3) -> void:
	_box(at + Vector3(0, 0, -.09), Vector3(.40, .34, .13), "trim")
	handles[id] = _box(at, Vector3(.10, .28, .10), "handle")
	_label(caption, at + Vector3(0, -.25, -.045), .0028)
	_fixture(id, caption, at, Vector3(.63, .45, .27))

func _fixture(id: String, caption: String, at: Vector3, size: Vector3) -> void:
	var target := Fixture.new()
	target.gallery = self
	target.id = id
	target.caption = caption
	target.position = at
	target.collision_layer = 2
	target.collision_mask = 0
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = size
	target.add_child(collision)
	add_child(target)
	fixtures[id] = target

func _wheel(at: Vector3, size: float) -> Node3D:
	_box(at + Vector3(0, 0, -.04), Vector3(size * 1.1, size * 1.1, .12), "trim")
	var hub := Node3D.new()
	hub.position = at + Vector3(0, 0, .05)
	add_child(hub)
	for index in range(3):
		var blade := _box(Vector3.ZERO, Vector3(size, size * .16, .085), "metal", hub)
		blade.rotation.z = index * PI / 3.0
	return hub

func _label(value: String, at: Vector3, size: float) -> Label3D:
	var label := Label3D.new()
	label.text = _phrase(value)
	label.set_meta("source_phrase", value)
	label.position = at
	label.font_size = 36
	label.pixel_size = size
	label.outline_size = 4
	add_child(label)
	return label

func _box(at: Vector3, size: Vector3, material: String, parent: Node3D = self) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	mesh.material_override = palette[material]
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.position = at
	parent.add_child(mesh)
	return mesh

func _solid(at: Vector3, size: Vector3, material: String) -> void:
	_box(at, size, material)
	var body := StaticBody3D.new()
	body.position = at
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = size
	body.add_child(collision)
	add_child(body)

func _bind_inputs() -> void:
	for entry in [["move_forward", KEY_W], ["move_back", KEY_S], ["move_left", KEY_A],
		["move_right", KEY_D], ["release_mouse", KEY_ESCAPE], ["interact", KEY_F]]:
		if not InputMap.has_action(entry[0]):
			InputMap.add_action(entry[0])
			var key := InputEventKey.new()
			key.physical_keycode = entry[1]
			InputMap.action_add_event(entry[0], key)
	# The shared walker also queries these optional actions.
	for action in ["rotate_left", "rotate_right", "place"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)

func _build_prompt() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var reticle := Label.new()
	reticle.text = "+"
	reticle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reticle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(reticle)
	prompt_label = Label.new()
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	prompt_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	prompt_label.offset_bottom = -32
	prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	prompt_label.add_theme_constant_override("shadow_offset_x", 2)
	prompt_label.add_theme_constant_override("shadow_offset_y", 2)
	hud.add_child(prompt_label)

func _build_sounds() -> void:
	for entry in [["release", 820.0, .09, .20], ["drop", 220.0, .24, .38],
		["pump", 125.0, .25, 1.36], ["accept", 390.0, .34, 1.42]]:
		var stream := AudioStreamWAV.new()
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.mix_rate = 22050
		var frames := int(stream.mix_rate * entry[2])
		var pcm := PackedByteArray()
		pcm.resize(frames * 2)
		for index in range(frames):
			var fraction := float(index) / frames
			var phase: float = TAU * entry[1] * index / stream.mix_rate * lerpf(1.0, entry[3], fraction)
			var envelope := minf(fraction * 40.0, 1.0) * pow(1.0 - fraction, 2)
			pcm.encode_s16(index * 2, int(sin(phase) * envelope * 12000.0))
		stream.data = pcm
		sounds[entry[0]] = stream

func _play(id: String, at: Vector3) -> void:
	var source := AudioStreamPlayer3D.new()
	source.stream = sounds[id]
	source.position = at
	source.unit_size = 5
	source.finished.connect(source.queue_free)
	add_child(source)
	source.play()

func export_trace(path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(model.events(), "\t"))
	return OK

func _flush_trace() -> void:
	if not _trace_path.is_empty() and export_trace(_trace_path) != OK:
		push_warning("Could not write standalone MB05 telemetry")
