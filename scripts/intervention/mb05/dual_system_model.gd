extends RefCounted
signal raw_event(entry: Dictionary)
## Discrete station behavior for model verification. No scene, clock, or transport.

const RETURN_THRESHOLD := 70
const TEST_MODES := ["feeder_load", "pump_restart", "circulation", "linked_load"]
const FEEDER_ROUTES := ["MAIN", "AUXILIARY"]

var _family: String
var _run_id: String
var _controls: Dictionary
var _revision := 0
var _test_number := 0
var _active: Dictionary = {}
var _retained: Dictionary = {}
var _events: Array[Dictionary] = []
var _completion_recorded := false

func _init(family: String, run_id: String) -> void:
	assert(family in ["A", "B", "C"] and not run_id.is_empty())
	_family = family
	_run_id = run_id
	_controls = {"feeder_contact": "marginal" if family == "A" else "seated",
		"feeder_route": "MAIN", "normal_service_route": "AUXILIARY" if family == "C" else "MAIN",
		"auxiliary_rating": "pump_and_drive" if family == "C" else "pump_only",
		"main_outgoing_path_intact": family != "C",
		"pump_commanded": family == "B", "bypass": "service" if family == "A" else "divert",
		"drive_mode": "parked", "protection_rearmed": false}
	_record("mb05_run_started", {"controls": _controls, "state": state()})

func state() -> Dictionary:
	var observed := _observe(_controls, _controls.pump_commanded, false)
	var stable: bool = _retained.get("linked_pass", false) and _retained.revision == _revision
	observed.merge({"drive_mode": _controls.drive_mode, "revision": _revision,
		"test_active": not _active.is_empty(),
		"linked_test_active": _active.get("mode") == "linked_load",
		"current_test_revision": _active.get("revision", _retained.get("revision", -1)),
		"whole_system_stable": stable, "completion_eligible": stable and _active.is_empty()})
	if stable:
		observed.drive = _retained.drive.duplicate(true)
	return observed

func retained_evidence() -> Dictionary:
	var receipt := _retained.duplicate(true)
	if not receipt.is_empty():
		receipt["previous"] = receipt.revision != _revision
	return receipt

func events() -> Array[Dictionary]:
	return _events.duplicate(true)

func inspect(target: String) -> Dictionary:
	assert(target in ["feeder", "pump", "manifold", "protection"])
	var subsystem := "power" if target in ["feeder", "protection"] else "cooling"
	var observation: Dictionary = state()[subsystem if target != "protection" else target]
	_record("subsystem_inspected", {"subsystem": subsystem, "target": target,
		"observation": observation, "retained_test_uuid": _retained.get("test_uuid", "")})
	return observation

func set_feeder_contact(contact: String) -> void:
	assert(contact in ["seated", "marginal"])
	_change("feeder_action", "power", "feeder_contact", contact)

func set_feeder_route(route: String) -> void:
	assert(route in FEEDER_ROUTES)
	_change("feeder_action", "power", "feeder_route", route,
		{"route_before": _controls.feeder_route, "route_after": route})

func set_bypass(position: String) -> void:
	assert(position in ["service", "divert"])
	_change("cooling_control_changed", "cooling", "bypass", position)

func set_drive_mode(mode: String) -> void:
	assert(mode in ["parked", "isolated", "service"])
	_change("feeder_action", "power", "drive_mode", mode)

func reset_protection() -> void:
	var before := state()
	_change("protection_action", "power", "protection_rearmed", before.cooling.thermal_permit,
		{"mechanism_responded": true, "feeder_stable": before.power.feeder_stable,
			"pump_branch_supply": before.power.pump_branch_supply,
			"thermal_permit": before.cooling.thermal_permit})

func launch_test(mode: String) -> Dictionary:
	assert(mode in TEST_MODES)
	if not _active.is_empty():
		return {}
	if mode == "pump_restart":
		_change("pump_action", "cooling", "pump_commanded", true)
	var baseline := state()
	_test_number += 1
	_active = {"test_uuid": "%s:%d" % [_run_id, _test_number],
		"previous_test_uuid": _retained.get("test_uuid", ""), "revision": _revision,
		"family_id": _family, "mode": mode, "controls": _controls.duplicate(true),
		"baseline": {"power": baseline.power, "cooling": baseline.cooling,
			"protection": baseline.protection, "drive": baseline.drive}}
	_record("test_started", _active)
	return _active.duplicate(true)

func preview_test() -> Dictionary:
	if _active.is_empty():
		return {}
	var launch := _active
	var controls: Dictionary = launch.controls
	var demand: bool = launch.mode == "feeder_load" or controls.pump_commanded
	var linked: bool = launch.mode == "linked_load"
	var result := launch.duplicate(true)
	result.merge(_observe(controls, demand, linked))
	result["linked_pass"] = linked and result.drive.outcome == "load_accepted"
	return result

func resolve_test() -> Dictionary:
	var result := preview_test()
	if result.is_empty():
		return {}
	var before := state()
	var prior_id: String = _retained.get("test_uuid", "")
	_active = {}
	_retained = result
	_record("test_result", result)
	_record("retained_evidence_updated", {"test_uuid": result.test_uuid,
		"previous_test_uuid": prior_id, "test_revision": result.revision,
		"previous": result.revision != _revision})
	_record_state_changes(before, state())
	if state().completion_eligible and not _completion_recorded:
		_completion_recorded = true
		_record("linked_service_confirmed", result)
		_record("mission_completed", {"test_uuid": result.test_uuid})
	return retained_evidence()

func record_approach(zone: String) -> void:
	_record("approach_zone", {"zone": zone})

func record_witness(test_result: Dictionary, step: String, index: int) -> void:
	_record("ordered_consequence", {"test_uuid": test_result.test_uuid,
		"previous_test_uuid": test_result.previous_test_uuid, "revision": test_result.revision,
		"mode": test_result.mode, "feeder_route": test_result.power.feeder_route,
		"step": step, "step_index": index})

func record_standalone_completion(test_result: Dictionary) -> void:
	_record("standalone_completed", {"test_uuid": test_result.test_uuid,
		"revision": test_result.revision, "feeder_route": test_result.power.feeder_route})

func _observe(controls: Dictionary, demand: bool, linked: bool) -> Dictionary:
	var on_main: bool = controls.feeder_route == "MAIN"
	var contact_holds: bool = not demand or not on_main or controls.feeder_contact == "seated"
	var supply_holds: bool = contact_holds and (
		not demand or not on_main or controls.main_outgoing_path_intact)
	var on_service_route: bool = controls.feeder_route == controls.normal_service_route
	var route_supports_drive: bool = on_main or controls.auxiliary_rating == "pump_and_drive"
	var sustained := demand and supply_holds
	var useful_start := (100 if controls.bypass == "service" else 30) if demand else 0
	var useful_return := useful_start if sustained else 0
	var permit := useful_return >= RETURN_THRESHOLD
	var armed: bool = controls.protection_rearmed and permit
	var drive_supply: bool = controls.drive_mode == "service" and armed and supply_holds and (
		on_service_route and route_supports_drive)
	var drive_outcome := "not_tested"
	if linked:
		if controls.drive_mode != "service":
			drive_outcome = controls.drive_mode
		elif not route_supports_drive:
			drive_outcome = "auxiliary_pump_only"
		elif not sustained or not permit:
			drive_outcome = "thermal_permit_unavailable"
		elif not armed:
			drive_outcome = "protection_not_rearmed"
		elif drive_supply:
			drive_outcome = "load_accepted"
		else:
			drive_outcome = "non_service_route"
	var sequence: Array[String] = []
	if demand:
		sequence.assign(["pump_supply_present", "pump_responded", "return_started"])
		if sustained:
			sequence.append("pump_supply_held")
		else:
			sequence.append_array(["main_outgoing_dropped" if contact_holds else "main_contact_released",
				"feeder_unstable", "pump_supply_dropped", "return_decayed"])
	return {"power": {"feeder_contact": controls.feeder_contact, "feeder_stable": supply_holds,
		"feeder_route": controls.feeder_route, "normal_service_route": controls.normal_service_route,
		"auxiliary_rating": controls.auxiliary_rating,
		"main_contact_under_demand": ("held" if contact_holds else "released") if demand and on_main else "not_tested",
		"pump_branch_supply": supply_holds, "drive_branch_supply": drive_supply,
		"load_test_state": ("held" if supply_holds else "dropped") if demand else "unloaded"},
		"cooling": {"pump_commanded": controls.pump_commanded, "pump_initial_response": demand,
			"pump_sustained": sustained, "bypass": controls.bypass,
			"initial_return": useful_start, "coolant_return": useful_return,
			"bypass_flow": 70 if sustained and controls.bypass == "divert" else 0,
			"useful_drive_cooling": permit, "thermal_permit": permit},
		"protection": {"rearmed": armed, "state": "rearmed" if armed else ("reset_required" if permit else "thermal_hold")},
		"drive": {"mode": controls.drive_mode, "outcome": drive_outcome},
		"sequence": sequence}

func _change(kind: String, subsystem: String, control: String, value: Variant, detail := {}) -> void:
	var before := state()
	var old: Variant = _controls[control]
	if old != value:
		_controls[control] = value
		# Reseating the feeder interrupts the pump command. Restart explicitly afterward.
		if control == "feeder_contact" and value == "seated" and _controls.feeder_route == "MAIN":
			_controls.pump_commanded = false
		_revision += 1
		if not state().cooling.thermal_permit:
			_controls.protection_rearmed = false
	var after := state()
	_record(kind, {"subsystem": subsystem, "control": control, "old": old, "new": value,
		"detail": detail, "before": before, "after": after})
	if old != value and _retained.get("revision") == before.revision:
		_record("retained_evidence_updated", {"test_uuid": _retained.test_uuid,
			"test_revision": _retained.revision, "previous": true})
	_record_state_changes(before, after)

func _record_state_changes(before: Dictionary, after: Dictionary) -> void:
	for key in ["power", "cooling", "protection", "drive"]:
		if before[key] != after[key]:
			_record("subsystem_state_changed", {"subsystem": key, "before": before[key], "after": after[key]})
	if before.power.load_test_state != "held" and after.power.load_test_state == "held":
		_record("subsystem_stabilized", {"subsystem": "power", "state": after.power})
	if not before.cooling.thermal_permit and after.cooling.thermal_permit:
		_record("subsystem_stabilized", {"subsystem": "cooling", "state": after.cooling})

func _record(kind: String, data: Dictionary) -> void:
	var entry := {"event_index": _events.size() + 1, "event_type": kind,
		"run_id": _run_id, "family_id": _family, "control_revision": _revision,
		"data": data.duplicate(true)}
	_events.append(entry)
	raw_event.emit(entry.duplicate(true))
