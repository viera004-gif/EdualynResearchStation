extends Node3D

const Model := preload("res://scripts/intervention/mb06/transfer_model.gd")
const Walker := preload("res://scripts/player/first_person.gd")
const LOAD_NAMES := {"circulation": "STATION CIRCULATION", "diagnostics": "DIAGNOSTIC CONTROL"}
const RECEIPTS := {"pilot": "PILOT", "handoff": "HANDOFF", "full_service": "FULL SERVICE"}
const SOURCES := {"primary": "PRIMARY", "auxiliary": "AUXILIARY", "continuity": "GUARD"}

class Fixture extends Area3D:
	var gallery: Node
	var id: String
	var caption: String

	func prompt() -> String:
		return gallery._ui(caption)

	func interact(_player: Node) -> void:
		gallery.operate(id)

@export_enum("A", "B", "C") var start_family := "A"
var model: Model
var player: CharacterBody3D
var fixtures := {}
var handles := {}
var labels := {}
var materials := {}
var routes := {}
var load_views := {}
var sounds := {}
var receipt_views := {}
var prompt_label: Label
var reference_flag: MeshInstance3D
var primary_bus_flag: MeshInstance3D
var output_flag: MeshInstance3D
var guard_flag: MeshInstance3D
var coupler: MeshInstance3D
var matching_flag: MeshInstance3D
var support_column: MeshInstance3D
var pilot_wheel: Node3D
var auxiliary_wheel: Node3D
var running := false
var completed := false
var startup_active := false
var visible_step := ""
var shown := {}
var _zone := ""
var _approached := {}
var _trace_path := ""

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if _standalone() and arg in ["--mb06-family=A", "--mb06-family=B", "--mb06-family=C"]:
			start_family = arg.right(1)
	var run_id := Crypto.new().generate_random_bytes(16).hex_encode()
	if _standalone() and "--mb06-record-trace" in OS.get_cmdline_user_args():
		if DirAccess.make_dir_recursive_absolute("res://.cache/mb06_phase2") == OK:
			_trace_path = "res://.cache/mb06_phase2/run_%s.json" % run_id
	model = Model.new(start_family, run_id)
	_build_palette()
	_build_room()
	_build_sources()
	_build_transfer()
	_build_loads()
	_build_audio()
	_build_input()
	player = Walker.new()
	player.position = Vector3(0, .04, 4.7)
	add_child(player)
	_build_hud()
	_refresh()

func _standalone() -> bool:
	return true

func _ui(value: String) -> String:
	return value

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_flush_trace()

func _process(delta: float) -> void:
	if shown.get("auxiliary_running", false):
		auxiliary_wheel.rotate_z(delta * (3.0 if shown.get("output") == "fallen" else 12.0))
	elif startup_active:
		auxiliary_wheel.rotate_z(delta * 5.0)
	if shown.get("pilot", false):
		pilot_wheel.rotate_z(delta * 11.0)
	for load in Model.LOADS:
		if shown.get("owners", {}).get(load, "none") != "none":
			var view: Dictionary = load_views[load]
			view.rotor.rotate_z(delta * view.speed)
	var target = player.target()
	var prompt := ""
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		prompt = _ui("Click to look")
	elif target != null:
		prompt = "F   " + target.prompt()
	if prompt != prompt_label.text:
		prompt_label.text = prompt
	var pos := player.position
	var next := "aisle"
	if pos.z < -1.55:
		next = "critical_loads"
	elif pos.z < 2.3:
		next = "primary" if pos.x < -1.65 else "auxiliary" if pos.x > 1.65 else "transfer"
	if next != _zone:
		_zone = next
		model.record_approach(_zone, not _approached.has(_zone))
		_approached[_zone] = true

func operate(id: String) -> void:
	if id in ["primary", "auxiliary", "support", "continuity"]:
		model.inspect(id)
		return
	if completed:
		return
	var state := model.state()
	match id:
		"reference", "pilot", "handoff", "full_service":
			if not running and not startup_active:
				_run_test(id)
			return
		"start":
			if not startup_active and model.start_auxiliary():
				_startup()
			return
		"compatibility", "support_setting", "guard":
			var key: String = {"compatibility": "compatibility", "support_setting": "support", "guard": "continuity"}[id]
			model.set_control(key, not state.controls[key])
		"mode":
			model.set_control("mode", "isolated" if state.mode == "live" else "live")
		"load_set":
			var choices := [Model.LOADS, ["circulation"], ["diagnostics"]]
			model.set_control("loads", choices[(choices.find(state.controls.loads) + 1) % choices.size()])
		"isolate":
			if model.isolate_primary():
				_throw(id, -.65, false)
				_play("contact", fixtures[id].global_position)
			else:
				_throw(id, -.42)
				_play("interlock", fixtures[id].global_position)
		"reset":
			if model.reset_protection():
				_throw(id, .46)
				_play("contact", fixtures[id].global_position)
		"reverse":
			if model.reverse_transfer():
				_reverse_view()
				return
			_throw(id, -.36)
			_play("interlock", fixtures[id].global_position)
	_refresh()

func _startup() -> void:
	startup_active = true
	visible_step = "starting"
	_refresh()
	_throw("start", -.63)
	_play("startup", auxiliary_wheel.global_position)
	await get_tree().create_timer(.95).timeout
	startup_active = false
	visible_step = ""
	_refresh()

func _reverse_view() -> void:
	running = true
	visible_step = "reverse_guard"
	for load in Model.LOADS:
		if shown.owners[load] == "auxiliary":
			shown.owners[load] = "continuity"
	_paint_machines()
	await get_tree().create_timer(.48).timeout
	running = false
	visible_step = ""
	_refresh()

func _run_test(kind: String) -> void:
	var frozen := model.launch(kind)
	if frozen.is_empty():
		return
	running = true
	var result := Model.evaluate(frozen)
	shown = _begin_view(frozen)
	_refresh()
	_throw(kind, -.57)
	_play("contact", fixtures[kind].global_position)
	for index in range(result.sequence.size()):
		var step: String = result.sequence[index]
		visible_step = step
		_present(step, result)
		model.record_witness(frozen, step, index + 1, shown)
		await get_tree().create_timer(.58 if step in ["auxiliary_accepted_demand", "guard_path_retook_load",
			"reference_dropped_before_auxiliary_changed", "reference_witness_lost", "coupler_approached_interlock"] else .33).timeout
	model.resolve()
	completed = model.state().completion_eligible
	running = false
	visible_step = ""
	_refresh()
	if completed:
		_flush_trace()
		_play("confirmed", fixtures.full_service.global_position)

func _present(step: String, result: Dictionary) -> void:
	match step:
		"primary_reference_present_unloaded":
			shown.reference = "valid"
		"reference_dropped_before_auxiliary_changed", "reference_witness_lost", "selected_reference_unavailable":
			if result.mode == "live":
				shown.reference = "lost"
			else:
				shown.isolated_reference = false
			shown.coupler = "open"
			_play("reference", reference_flag.global_position)
		"guard_refused_before_contact_moved":
			shown.guard = "refused"
			_play("interlock", guard_flag.global_position)
		"coupler_approached_interlock":
			shown.coupler = "blocked"
			_play("interlock", coupler.global_position)
		"guard_path_active":
			for load in result.requested_loads:
				if shown.owners[load] != "auxiliary":
					shown.owners[load] = "continuity"
		"coupler_made":
			shown.coupler = "engaged"
			_play("contact", coupler.global_position)
		"pilot_demand_held":
			shown.pilot = true
			shown.output = "pilot"
			_play("startup", pilot_wheel.global_position)
		"auxiliary_accepted_demand":
			for load in result.requested_loads:
				shown.owners[load] = "auxiliary"
			shown.output = "accepting"
		"useful_support_insufficient":
			shown.support = "insufficient"
		"auxiliary_output_dropped":
			shown.output = "fallen"
			shown.protection = "latched"
			_guard_auxiliary_loads()
			_play("support_drop", output_flag.global_position)
		"guard_path_retook_load":
			_guard_auxiliary_loads()
		"rollback_restored":
			_read_owners(result.final_loads)
			shown.coupler = "open"
		"demand_held", "full_demand_held":
			shown.output = "full" if result.auxiliary_output == "full_demand_held" else "limited"
			shown.support = result.support_result
		"primary_isolation_verified":
			shown.reference = "isolated"
	_paint_machines()
	if step == "coupler_approached_interlock":
		coupler.rotation.z = -.95
		create_tween().tween_property(coupler, "rotation:z", -.42, .16)

func _guard_auxiliary_loads() -> void:
	for load in Model.LOADS:
		if shown.owners[load] == "auxiliary":
			shown.owners[load] = "continuity"

func _read_owners(loads: Dictionary) -> void:
	for load in Model.LOADS:
		shown.owners[load] = loads[load].source

func _begin_view(state: Dictionary) -> Dictionary:
	var owners := {}
	for load in Model.LOADS:
		owners[load] = state.loads[load].source
	var mode_capacity: int = state.continuity.ordinary_capacity if state.mode == "live" else state.continuity.isolated_capacity
	return {"owners": owners, "reference": "valid" if state.primary.reference_available else "isolated",
		"isolated_reference": state.mode == "isolated" and state.continuity.isolated_reference,
		"mode": state.mode, "capacity": mode_capacity,
		"guard": "disabled" if not state.continuity.enabled else "available" if mode_capacity == 2 else "limited",
		"auxiliary_running": state.auxiliary.state == "running" and not startup_active,
		"support": "ready" if state.support.ready else "insufficient",
		"compatibility": state.auxiliary.compatibility, "coupler": state.coupler,
		"primary_bus": state.primary.available, "pilot": false, "protection": state.auxiliary.protection,
		"output": "full" if state.auxiliary.full_load_stability else "unloaded" if state.auxiliary.state == "running" else "offline"}

func _refresh() -> void:
	var state := model.state()
	handles.mode.rotation.z = .58 if state.mode == "live" else -.58
	handles.compatibility.rotation.z = 0 if state.controls.compatibility else -.55
	handles.support_setting.rotation.z = .53 if state.controls.support else -.53
	handles.guard.rotation.z = .46 if state.controls.continuity else -.46
	handles.load_set.rotation.z = [-.5, 0.0, .5][[["circulation"], Model.LOADS, ["diagnostics"]].find(state.controls.loads)]
	labels.selected.text = _ui("REQUEST  /  ") + _load_set(state.controls.loads)
	labels.mode.text = _ui("SELECTED  /  ") + _mode_name(state.mode)
	labels.isolation.text = _ui("PRIMARY CONTACT  /  ") + (_ui("CLOSED") if state.primary.available else _ui("ISOLATED"))
	labels.capacity.text = _ui("LIVE GUARD  2 / 2     |     ISOLATED GUARD  %d / 2") % state.continuity.isolated_capacity
	labels.sector.text = _ui("AUXILIARY SERVICE VERIFIED") if completed else _ui("TRANSFER SECTOR")
	for kind in RECEIPTS:
		_show_receipt(kind, model.receipt(kind))
	if not running:
		shown = _begin_view(state)
		var recent := model.receipt()
		if not recent.is_empty() and not recent.previous:
			if recent.kind == "pilot":
				shown.pilot = recent.outcome == "pilot_accepted"
				if shown.pilot:
					shown.output = "pilot"
			if recent.outcome == "reference_lost" and recent.mode == "live":
				shown.reference = "lost"
			if recent.continuity_result == "capacity_refused":
				shown.guard = "refused"
			if recent.outcome == "support_insufficient":
				shown.output = "fallen"
		_paint_machines()

func _paint_machines() -> void:
	var guard_count: int = shown.owners.values().count("continuity")
	var primary_count: int = shown.owners.values().count("primary")
	var auxiliary_count: int = shown.owners.values().count("auxiliary")
	var primary_loads: Array = Model.LOADS.filter(func(load): return shown.owners[load] == "primary")
	labels.primary.text = _ui("PRIMARY LOADS  /  ") + (_load_set(primary_loads) if primary_count else _ui("NONE"))
	labels.reference.text = _ui("PRIMARY REFERENCE  /  ") + _word(shown.reference)
	labels.auxiliary.text = _ui("STARTING") if startup_active else _ui("RUNNING") if shown.auxiliary_running else _ui("STOPPED")
	labels.output.text = _ui("OUTPUT  /  ") + _word(shown.output)
	labels.support.text = _ui("USEFUL SUPPORT  /  ") + (_ui("READY") if shown.support == "ready" else _ui("LOW") if shown.support == "insufficient" else _ui("LIMITED DEMAND"))
	labels.compat.text = _ui("COMPATIBILITY  /  ") + (_ui("MATCHED") if shown.compatibility else _ui("MISMATCH"))
	labels.protection.text = _ui("PROTECTION  /  ") + _word(shown.protection)
	labels.guard.text = _ui("GUARD  /  ") + (_ui("%d LOADS") % guard_count if guard_count else
		_ui("READY - IDLE") if shown.guard == "available" else _word(shown.guard))
	labels.pilot.text = _ui("PILOT BRANCH  /  ") + (_ui("LIMITED LOAD HELD") if shown.pilot else _ui("IDLE"))
	labels.reference_path.text = ("%s  /  %s" % [_ui("LIVE") if shown.mode == "live" else _ui("ISOLATED"),
		_ui("INTERLOCK") if shown.coupler == "blocked" else _word(shown.coupler)])
	reference_flag.position.y = 1.79 if shown.reference == "valid" else 1.54
	reference_flag.material_override = materials.primary if shown.reference == "valid" else materials.warn
	primary_bus_flag.material_override = materials.primary if primary_count else materials.dark
	output_flag.position.y = 1.87 if shown.output in ["accepting", "full", "limited", "pilot"] else 1.63
	output_flag.material_override = materials.warn if shown.output == "fallen" else materials.auxiliary
	guard_flag.scale.y = [1.0, 1.65, 2.3][guard_count]
	guard_flag.position.y = 1.54 if shown.guard == "refused" else 1.69
	guard_flag.material_override = materials.warn if shown.guard == "refused" else materials.guard if guard_count else materials.metal
	matching_flag.rotation.z = 0.0 if shown.compatibility else -.52
	support_column.scale.y = .95 if shown.support == "ready" else .16
	support_column.position.y = 1.42 + .22 * support_column.scale.y
	coupler.rotation.z = 0.0 if shown.coupler == "engaged" else -.42 if shown.coupler == "blocked" else -.95
	_paint("primary", "primary" if primary_count else "dark")
	_paint("auxiliary", "auxiliary" if auxiliary_count or shown.pilot else "dark")
	_paint("reference", "primary" if shown.reference == "valid" else "dark")
	_paint("isolated", "guard" if shown.isolated_reference else "dark")
	_paint("guard", "guard" if guard_count else "dark")
	_paint("pilot", "auxiliary" if shown.pilot else "dark")
	_paint("support", "auxiliary" if shown.support == "ready" else "warn")
	for index in range(Model.LOADS.size()):
		var id: String = Model.LOADS[index]
		var owner: String = shown.owners[id]
		var view: Dictionary = load_views[id]
		view.source.text = _ui(SOURCES.get(owner, "NONE"))
		view.feed.material_override = materials.guard if owner == "continuity" else materials[owner] if materials.has(owner) else materials.dark
		view.flag.position.x = view.origin + {"primary": -.34, "auxiliary": .34, "continuity": 0.0}.get(owner, 0.0)
		view.guard.visible = owner == "continuity"

func _show_receipt(kind: String, result: Dictionary) -> void:
	if result.is_empty():
		receipt_views[kind].text = _ui("NO TEST RECORDED")
		return
	receipt_views[kind].text = _ui("%s  #%s  |  %s\n%s\nPRI REF %s  /  MATCH %s\nAUX %s  /  SUPPORT %s\nGUARD %s  /  %s\n1 %s  /  2 %s") % [
		_ui("PREVIOUS") if result.previous else _ui("CURRENT"), result.test_uuid.get_slice(":", 1), _mode_name(result.mode),
		_ui("LOAD ") + _load_set(result.requested_loads), _word(result.primary_reference), _word(result.compatibility_result),
		_word(result.auxiliary_output), _word(result.support_result), _word(result.continuity_result), _word(result.outcome),
		_ui(SOURCES[result.final_loads.circulation.source]), _ui(SOURCES[result.final_loads.diagnostics.source])]

func _word(value: String) -> String:
	return _ui(value.to_upper().replace("_", " "))

func _mode_name(mode: String) -> String:
	return _ui("LIVE REFERENCE") if mode == "live" else _ui("ISOLATED REFERENCE")

func _load_set(loads: Array) -> String:
	if loads.is_empty() or loads == ["pilot"]:
		return _ui("PILOT") if not loads.is_empty() else _ui("REFERENCE ONLY")
	return "1 + 2" if loads.size() == 2 else "1" if loads[0] == "circulation" else "2"

func _build_palette() -> void:
	for entry in [["floor", "263540"], ["wall", "394754"], ["case", "1c2b37"], ["trim", "4d6471"],
		["metal", "cfdee1"], ["lever", "d5a060"], ["dark", "132329"], ["primary", "5ab5f0"],
		["auxiliary", "5de3c1"], ["guard", "f3c26b"], ["warn", "f39156"]]:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(entry[1])
		material.roughness = .8
		if entry[0] in ["primary", "auxiliary", "guard", "warn"]:
			material.emission_enabled = true
			material.emission = material.albedo_color
			material.emission_energy_multiplier = .54
		materials[entry[0]] = material

func _build_room() -> void:
	_solid(Vector3(0, -.16, 0), Vector3(10.6, .32, 11.6), "floor")
	for side in [-1, 1]:
		_solid(Vector3(side * 5.22, 1.57, 0), Vector3(.19, 3.14, 11.6), "wall")
		_solid(Vector3(0, 1.57, side * 5.68), Vector3(10.6, 3.14, .20), "wall")
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("14232f")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("e7eff6")
	env.environment.ambient_light_energy = .78
	add_child(env)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-51, -21, 0)
	light.light_energy = .73
	add_child(light)
	labels.sector = _label("", Vector3(0, 2.98, -5.55), .007)
	for side in [-1, 1]:
		_box(Vector3(side * 1.84, .014, 1.62), Vector3(.06, .02, 6.72), "trim")

func _build_sources() -> void:
	_solid(Vector3(-3.69, 1.14, -.72), Vector3(2.88, 2.28, .58), "case")
	_solid(Vector3(3.69, 1.14, -.72), Vector3(2.88, 2.28, .58), "case")
	_label("PRIMARY SOURCE", Vector3(-3.40, 2.12, -.39), .0054)
	labels.auxiliary_title = _label("AUXILIARY + SUPPORT", Vector3(3.40, 2.12, -.39), .0054)
	labels.primary = _label("", Vector3(-2.78, 1.72, -.39), .0033)
	primary_bus_flag = _box(Vector3(-3.61, 1.71, -.32), Vector3(.28, .12, .10), "primary")
	labels.reference = _label("", Vector3(-3.42, 1.33, -.39), .0034)
	labels.isolation = _label("", Vector3(-3.42, 1.12, -.39), .003)
	_box(Vector3(-4.22, 1.66, -.39), Vector3(.48, .43, .10), "trim")
	reference_flag = _box(Vector3(-4.22, 1.79, -.30), Vector3(.22, .14, .09), "primary")
	_control("reference", "REFERENCE PROBE", Vector3(-4.43, .75, -.29))
	_control("isolate", "ISOLATE PRIMARY", Vector3(-2.28, .75, -.29))
	_fixture("primary", "Inspect Primary witnesses", Vector3(-3.42, 1.58, -.28), Vector3(2.9, .64, .20))
	auxiliary_wheel = _wheel(Vector3(2.64, 1.73, -.32), .47)
	labels.auxiliary = _label("", Vector3(2.65, 1.31, -.38), .0028)
	labels.output = _label("", Vector3(3.51, 1.75, -.38), .0030)
	output_flag = _box(Vector3(3.09, 1.50, -.31), Vector3(.14, .13, .10), "auxiliary")
	labels.compat = _label("", Vector3(3.54, 1.52, -.36), .00265)
	matching_flag = _box(Vector3(3.47, 1.95, -.29), Vector3(.31, .075, .09), "metal")
	labels.protection = _label("", Vector3(3.43, 1.30, -.38), .00265)
	_box(Vector3(4.73, 1.64, -.40), Vector3(.37, .48, .12), "trim")
	support_column = _box(Vector3(4.73, 1.63, -.30), Vector3(.18, .44, .07), "auxiliary")
	labels.support = _label("", Vector3(4.50, 1.11, -.38), .0026)
	_control("start", "START AUX", Vector3(2.39, .75, -.29))
	_control("compatibility", "MATCH", Vector3(2.97, .75, -.29))
	_control("support_setting", "SUPPORT", Vector3(3.83, .75, -.29))
	_control("reset", "RESET", Vector3(4.67, .75, -.29))
	_fixture("auxiliary", "Inspect Auxiliary", Vector3(2.70, 1.62, -.23), Vector3(1.65, .74, .21))
	_fixture("support", "Inspect support", Vector3(4.63, 1.58, -.23), Vector3(.77, .81, .21))
	routes.primary = [_box(Vector3(-2.22, .038, .07), Vector3(2.82, .075, .20), "dark"),
		_box(Vector3(-3.40, .04, -.29), Vector3(.20, .08, .82), "dark")]
	routes.auxiliary = [_box(Vector3(2.22, .036, .00), Vector3(2.82, .072, .063), "dark"),
		_box(Vector3(2.22, .036, .15), Vector3(2.82, .072, .063), "dark"),
		_box(Vector3(3.40, .04, -.29), Vector3(.19, .08, .82), "dark")]
	routes.reference = [_box(Vector3(-2.23, .14, .07), Vector3(2.82, .034, .047), "dark")]
	routes.support = [_box(Vector3(4.39, .37, -.35), Vector3(1.04, .085, .12), "dark")]
	_label("PRIMARY BUS", Vector3(-2.50, .28, .13), .0026)
	_label("AUXILIARY BUS", Vector3(2.50, .28, .13), .0026)

func _build_transfer() -> void:
	_solid(Vector3(0, .80, -.46), Vector3(2.86, 1.60, .62), "case")
	_label("TRANSFER CABINET", Vector3(0, 2.09, -.13), .0048)
	labels.guard = _label("", Vector3(.94, 1.91, -.12), .0029)
	labels.pilot = _label("", Vector3(-.97, 1.91, -.12), .00265)
	pilot_wheel = _wheel(Vector3(-.96, 1.69, -.07), .28)
	coupler = _box(Vector3(0, 1.73, -.09), Vector3(.62, .105, .10), "metal")
	guard_flag = _box(Vector3(.94, 1.69, -.08), Vector3(.16, .14, .10), "metal")
	labels.reference_path = _label("", Vector3(0, 1.91, -.12), .0026)
	labels.capacity = _label("", Vector3(0, 1.52, -.12), .0025)
	labels.mode = _label("", Vector3(0, 1.39, -.12), .0025)
	labels.selected = _label("", Vector3(0, .25, -.12), .0027)
	var upper := [["mode", "REFERENCE MODE"], ["guard", "GUARD PATH"], ["pilot", "PILOT LOAD"], ["handoff", "TRANSFER"]]
	var lower := [["load_set", "SELECT LOADS"], ["reverse", "RETURN TO PRI"], ["full_service", "COMMISSION"]]
	for index in range(upper.size()):
		_control(upper[index][0], upper[index][1], Vector3(-1.12 + .75 * index, 1.12, .03))
	for index in range(lower.size()):
		_control(lower[index][0], lower[index][1], Vector3(-1.08 + 1.08 * index, .61, .03))
	_fixture("continuity", "Inspect guard and mode capacity", Vector3(.95, 1.77, .02), Vector3(.60, .28, .17))
	routes.isolated = [_box(Vector3(.36, 1.64, -.11), Vector3(.31, .039, .10), "dark")]
	routes.pilot = [_box(Vector3(-.60, 1.62, -.12), Vector3(.41, .054, .06), "dark")]
	routes.guard = [_box(Vector3(1.63, .053, -1.79), Vector3(.115, .105, 4.26), "dark"),
		_box(Vector3(1.27, .052, .32), Vector3(.78, .10, .13), "dark"),
		_box(Vector3(.93, .16, .31), Vector3(.13, .32, .13), "dark"),
		_box(Vector3(0, .06, -3.91), Vector3(5.83, .115, .12), "dark")]
	_label("GUARDED CONTINUITY", Vector3(0, .28, -3.83), .0031)

func _build_loads() -> void:
	for index in range(Model.LOADS.size()):
		var id: String = Model.LOADS[index]
		var x := -2.90 if index == 0 else 2.90
		_solid(Vector3(x, 1.43, -4.80), Vector3(3.30, 2.86, .57), "case")
		_label("%d  %s" % [index + 1, LOAD_NAMES[id]], Vector3(x, 2.65, -4.48), .0045)
		var rotor := _wheel(Vector3(x - .68, 2.11, -4.44), .63 if index == 0 else .49)
		_box(Vector3(x + .52, 2.12, -4.47), Vector3(.96, .28, .12), "trim")
		var flag := _box(Vector3(x + .52, 2.12, -4.39), Vector3(.12, .16, .08), "metal")
		var guard := _box(Vector3(x + .52, 2.14, -4.37), Vector3(.22, .25, .10), "guard")
		var source := _label("", Vector3(x + .52, 1.83, -4.46), .004)
		_label("PRI       G       AUX", Vector3(x + .52, 2.33, -4.46), .0026)
		var feed := _box(Vector3(x, .05, -4.19), Vector3(.21, .10, .58), "dark")
		load_views[id] = {"rotor": rotor, "flag": flag, "guard": guard, "source": source, "feed": feed,
			"origin": x + .52, "speed": 9.0 if index == 0 else 5.0}
	for index in range(RECEIPTS.size()):
		var kind: String = RECEIPTS.keys()[index]
		var x := -2.52 + 2.52 * index
		_box(Vector3(x, .70, -4.44), Vector3(2.43, .93, .08), "trim")
		_label(RECEIPTS[kind] + " RECEIPT", Vector3(x, 1.08, -4.38), .0035)
		receipt_views[kind] = _label("", Vector3(x, .62, -4.38), .00245)

func _control(id: String, caption: String, at: Vector3) -> void:
	_box(at + Vector3(0, 0, -.084), Vector3(.35, .24, .095), "trim")
	handles[id] = _box(at, Vector3(.078, .20, .08), "lever")
	_label(caption, at + Vector3(0, -.173, -.028), .00245)
	_fixture(id, caption, at, Vector3(.56, .27, .19))

func _fixture(id: String, caption: String, at: Vector3, size: Vector3) -> void:
	var fixture := Fixture.new()
	fixture.gallery = self
	fixture.id = id
	fixture.caption = caption
	fixture.position = at
	fixture.collision_layer = 2
	fixture.collision_mask = 0
	var hit := CollisionShape3D.new()
	hit.shape = BoxShape3D.new()
	hit.shape.size = size
	fixture.add_child(hit)
	add_child(fixture)
	fixtures[id] = fixture

func _wheel(at: Vector3, diameter: float) -> Node3D:
	_box(at, Vector3(diameter * 1.16, diameter * 1.16, .11), "trim")
	var axle := Node3D.new()
	axle.position = at + Vector3(0, 0, .09)
	add_child(axle)
	for index in range(3):
		_box(Vector3.ZERO, Vector3(diameter, diameter * .14, .08), "metal", axle).rotation.z = index * PI / 3.0
	return axle

func _label(value: String, at: Vector3, pixel: float) -> Label3D:
	var result := Label3D.new()
	result.position = at
	result.text = _ui(value)
	result.set_meta("transfer_caption", value)
	result.font_size = 31
	result.pixel_size = pixel
	result.outline_size = 4
	add_child(result)
	return result

func _box(at: Vector3, size: Vector3, skin: String, parent: Node3D = self) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = BoxMesh.new()
	node.mesh.size = size
	node.material_override = materials[skin]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = at
	parent.add_child(node)
	return node

func _solid(at: Vector3, size: Vector3, skin: String) -> void:
	_box(at, size, skin)
	var body := StaticBody3D.new()
	body.position = at
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = size
	body.add_child(collision)
	add_child(body)

func _paint(route: String, skin: String) -> void:
	for node in routes[route]:
		node.material_override = materials[skin]

func _throw(id: String, angle: float, spring := true) -> void:
	var handle: MeshInstance3D = handles[id]
	var motion := create_tween()
	motion.tween_property(handle, "rotation:z", angle, .12)
	if spring:
		motion.tween_property(handle, "rotation:z", 0.0, .24)

func _build_input() -> void:
	for entry in [["move_forward", KEY_W], ["move_back", KEY_S], ["move_left", KEY_A],
		["move_right", KEY_D], ["release_mouse", KEY_ESCAPE], ["interact", KEY_F]]:
		if not InputMap.has_action(entry[0]):
			InputMap.add_action(entry[0])
			var key := InputEventKey.new()
			key.physical_keycode = entry[1]
			InputMap.action_add_event(entry[0], key)
	for empty_action in ["rotate_left", "rotate_right", "place"]:
		if not InputMap.has_action(empty_action):
			InputMap.add_action(empty_action)

func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	for index in range(2):
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER if index == 0 else VERTICAL_ALIGNMENT_BOTTOM
		label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 5)
		hud.add_child(label)
		if index == 0:
			label.text = "+"
		else:
			label.offset_bottom = -31
			prompt_label = label

func _build_audio() -> void:
	for entry in [["startup", 160.0, .38, 1.45], ["contact", 460.0, .10, .40],
		["interlock", 770.0, .14, .48], ["reference", 1050.0, .22, 1.5],
		["support_drop", 180.0, .38, .31], ["confirmed", 390.0, .42, 1.38]]:
		var stream := AudioStreamWAV.new()
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.mix_rate = 22050
		var count := int(stream.mix_rate * entry[2])
		var pcm := PackedByteArray()
		pcm.resize(count * 2)
		for index in range(count):
			var fraction := float(index) / count
			var phase: float = TAU * entry[1] * index / stream.mix_rate * lerpf(1.0, entry[3], fraction)
			var volume := minf(1.0, fraction * 45.0) * pow(1.0 - fraction, 2.0)
			pcm.encode_s16(index * 2, int(sin(phase) * volume * 11500.0))
		stream.data = pcm
		sounds[entry[0]] = stream

func _play(id: String, at: Vector3) -> void:
	var emitter := AudioStreamPlayer3D.new()
	emitter.stream = sounds[id]
	emitter.position = at
	emitter.unit_size = 5
	emitter.finished.connect(emitter.queue_free)
	add_child(emitter)
	emitter.play()

func export_trace(path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(model.events(), "\t"))
	return OK

func _flush_trace() -> void:
	if not _trace_path.is_empty() and export_trace(_trace_path) != OK:
		push_warning("Could not export the MB06 trace")
