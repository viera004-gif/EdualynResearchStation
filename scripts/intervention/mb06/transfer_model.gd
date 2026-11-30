extends RefCounted
## Discrete, fictional station rules. The model owns outcomes and has no clock or scene.

signal raw_event(entry: Dictionary)

const LOADS := ["circulation", "diagnostics"]
const MODES := ["live", "isolated"]
const TESTS := ["reference", "pilot", "handoff", "full_service"]
const TEST_EVENTS := {
	"reference": ["reference_test_started", "reference_test_result"],
	"pilot": ["pilot_test_started", "pilot_test_result"],
	"handoff": ["handoff_started", "handoff_result"],
	"full_service": ["full_service_test_started", "full_service_test_result"]}

var _family: String
var _run_id: String
var _controls: Dictionary
var _primary_available := true
var _auxiliary := "stopped"
var _protection := "clear"
var _sources := {"circulation": "primary", "diagnostics": "primary"}
var _qualified := {}
var _revision := 0
var _trial := 0
var _active := {}
var _receipts := {}
var _latest := ""
var _stage := "primary_service"
var _coupler := "open"
var _contactor := "primary"
var _continuity_state := "inactive"
var _pilot := "idle"
var _rollback := "none"
var _completed := false
var _events: Array[Dictionary] = []

func _init(family: String, run_id: String) -> void:
	assert(family in ["A", "B", "C"] and not run_id.is_empty())
	_family = family
	_run_id = run_id
	_controls = {"mode": "live", "compatibility": family != "A", "support": family == "A",
		"continuity": true, "loads": LOADS.duplicate(), "noncritical_connected": true}
	_record("mb06_run_started", {"state": state()})

func state() -> Dictionary:
	var snapshot := _snapshot()
	snapshot.merge({"test_active": not _active.is_empty(), "test_uuid": _active.get("test_uuid", ""),
		"latest_test_uuid": _latest, "completion_eligible": _eligible()})
	return snapshot

func events() -> Array[Dictionary]:
	return _events.duplicate(true)

func record_approach(zone: String, first: bool) -> void:
	_record("approach_zone", {"zone": zone, "first_approach": first})

func record_witness(test: Dictionary, step: String, step_index: int, shown: Dictionary) -> void:
	_record("ordered_consequence", {"test_uuid": test.test_uuid, "previous_test_uuid": test.previous_test_uuid,
		"frozen_revision": test.revision, "mode": test.mode, "step": step, "step_index": step_index,
		"witnesses": shown})

func receipt(kind := "") -> Dictionary:
	var result: Dictionary = {}
	if kind.is_empty():
		for stored in _receipts.values():
			if stored.test_uuid == _latest:
				result = stored
				break
	else:
		result = _receipts.get(kind, {})
	if result.is_empty():
		return {}
	return result.duplicate(true).merged({"previous": result.revision != _revision}, true)

func inspect(target: String) -> Dictionary:
	assert(target in ["primary", "auxiliary", "support", "continuity"])
	var observation: Dictionary = state()[target]
	_record("source_inspected", {"target": target, "observation": observation, "test_uuid": _latest})
	return observation

func start_auxiliary() -> bool:
	if not _active.is_empty() or _auxiliary != "stopped":
		return false
	_touch()
	_auxiliary = "starting"
	_set_stage("auxiliary_preparation")
	_auxiliary = "running"
	_record("auxiliary_started", {"sequence": ["stopped", "starting", "running"], "auxiliary": state().auxiliary})
	return true

func set_control(control: String, value: Variant) -> void:
	assert(_controls.has(control))
	if control == "mode":
		assert(value in MODES)
	elif control == "loads":
		assert(value in [["circulation"], ["diagnostics"], LOADS])
	else:
		assert(value is bool)
	var before: Variant = _controls[control]
	if not _primary_available and control in ["support", "continuity"] and value == false:
		_record("transfer_control_refused", {"control": control, "before": before, "requested": value,
			"reason": "sole_source_guard", "loads": _load_states()})
		return
	if before != value:
		_controls[control] = value.duplicate() if value is Array else value
		_touch()
	var kind: String = {"compatibility": "compatibility_changed", "support": "support_changed"}.get(control, "transfer_control_changed")
	_record(kind, {"control": control, "before": before, "after": _controls[control]})

func reset_protection() -> bool:
	if not _active.is_empty():
		return false
	var old := _protection
	if old != "clear":
		_protection = "clear"
		_touch()
	_record("protection_reset", {"before": old, "after": _protection})
	return true

func isolate_primary() -> bool:
	var allowed := _active.is_empty() and _can_isolate()
	_record("primary_isolation_attempted", {"allowed": allowed, "loads": _load_states(),
		"primary_available": _primary_available, "protection": _protection})
	if not allowed:
		return false
	_primary_available = false
	_touch()
	_set_stage("primary_isolation")
	_record("primary_isolated", {"loads": _load_states(), "primary": state().primary})
	return true

func reverse_transfer() -> bool:
	var allowed: bool = (_active.is_empty() and _primary_available and _controls.continuity
		and _sources.values().has("auxiliary"))
	_record("transfer_reversal_attempted", {"allowed": allowed, "primary_available": _primary_available,
		"guard_enabled": _controls.continuity, "loads": _load_states()})
	if not allowed:
		return false
	_touch()
	_do_rollback("deliberate_reversal", "")
	_set_stage("auxiliary_preparation")
	return true

func launch(kind: String) -> Dictionary:
	assert(kind in TESTS)
	if not _active.is_empty():
		return {}
	_trial += 1
	_active = _snapshot()
	var requested: Array = _controls.loads if kind == "handoff" else LOADS if kind == "full_service" else ["pilot"] if kind == "pilot" else []
	_active.merge({"kind": kind, "requested_loads": requested.duplicate(),
		"test_uuid": "%s:%d" % [_run_id, _trial], "previous_test_uuid": _latest, "outcome": "pending"})
	_record(TEST_EVENTS[kind][0], _active)
	return _active.duplicate(true)

func resolve() -> Dictionary:
	if _active.is_empty():
		return {}
	var frozen := _active
	_active = {}
	var result := evaluate(frozen)
	var kind: String = frozen.kind
	if kind == "pilot":
		_pilot = "accepted" if result.outcome == "pilot_accepted" else "refused"
		if _primary_available and not _sources.values().has("auxiliary"):
			_set_stage("pilot_trial")
	elif kind == "handoff":
		_apply_handoff(frozen, result)
	elif kind == "full_service" and result.outcome == "full_service_confirmed" and frozen.revision == _revision:
		_set_stage("full_service_confirmation")
	result["final_loads"] = _load_states()
	result["primary_isolated"] = not _primary_available
	result["previous"] = frozen.revision != _revision
	_latest = frozen.test_uuid
	_receipts[kind] = result
	_record(TEST_EVENTS[kind][1], frozen.merged(result, true))
	_record("retained_receipt_updated", {"test_uuid": _latest, "previous_test_uuid": frozen.previous_test_uuid,
		"kind": kind, "test_revision": frozen.revision, "previous": result.previous})
	if _eligible() and not _completed:
		_completed = true
		_record("mission_completed", {"test_uuid": _latest, "loads": _load_states()})
	return receipt(kind)

static func evaluate(snapshot: Dictionary) -> Dictionary:
	var kind: String = snapshot.kind
	var mode: String = snapshot.mode
	var reference_valid: bool = snapshot.primary.reference_under_demand if mode == "live" else snapshot.continuity.isolated_reference
	var support_ready: bool = snapshot.support.ready
	var compatible: bool = snapshot.auxiliary.compatibility
	var ready: bool = snapshot.auxiliary.state == "running"
	var selected: Array = snapshot.requested_loads
	var ordinary: bool = snapshot.continuity.ordinary_capacity >= LOADS.size()
	var capacity_ok: bool = snapshot.continuity.enabled and (ordinary if mode == "live" else
		snapshot.continuity.isolated_capacity >= LOADS.size())
	var evidence := {"test_uuid": snapshot.test_uuid, "previous_test_uuid": snapshot.previous_test_uuid,
		"family": snapshot.family, "revision": snapshot.revision, "mode": mode, "kind": kind,
		"requested_loads": selected.duplicate(),
		"primary_reference_initial": "present" if snapshot.primary.reference_available else "absent",
		"primary_reference": "valid" if snapshot.primary.reference_under_demand else "lost",
		"handoff_reference": "valid" if reference_valid else "lost",
		"compatibility_result": "matched" if compatible else "mismatch", "coupler_result": "open",
		"auxiliary_output": "unloaded_stable" if ready else "offline", "support_result": "not_loaded",
		"continuity_result": "inactive", "rollback_result": "none", "primary_isolated": not snapshot.primary.available,
		"sequence": [], "outcome": "", "initial_loads": snapshot.loads.duplicate(true),
		"final_loads": snapshot.loads.duplicate(true)}
	if kind == "reference":
		evidence.outcome = "reference_valid" if reference_valid else "reference_lost"
		evidence.sequence = ["reference_witness_" + evidence.handoff_reference, "auxiliary_output_unchanged"]
		if mode == "live" and not reference_valid and snapshot.primary.reference_available:
			evidence.sequence.push_front("primary_reference_present_unloaded")
		return evidence
	if kind == "full_service":
		return _confirm(snapshot, evidence)
	if not ready:
		return _refuse(evidence, "auxiliary_offline", "startup_witness_idle")
	if not reference_valid:
		if mode == "live" and snapshot.primary.reference_available:
			evidence.sequence.append("primary_reference_present_unloaded")
			return _refuse(evidence, "reference_lost", "reference_dropped_before_auxiliary_changed")
		return _refuse(evidence, "reference_lost", "selected_reference_unavailable")
	if not capacity_ok:
		evidence.continuity_result = "capacity_refused"
		return _refuse(evidence, "continuity_capacity", "guard_refused_before_contact_moved")
	if not compatible:
		evidence.coupler_result = "interlock_refused"
		return _refuse(evidence, "compatibility_mismatch", "coupler_approached_interlock")
	if kind == "pilot":
		evidence.merge({"coupler_result": "pilot_connected", "auxiliary_output": "pilot_held",
			"outcome": "pilot_accepted", "sequence": ["coupler_made", "pilot_demand_held"]}, true)
		return evidence
	if not snapshot.primary.available:
		return _refuse(evidence, "primary_isolated", "handoff_unavailable_after_isolation")
	if snapshot.auxiliary.protection != "clear":
		return _refuse(evidence, "protection_latched", "protection_interlock_held")
	if selected.all(func(load): return snapshot.loads[load].source == "auxiliary"):
		return _refuse(evidence, "already_on_auxiliary", "selected_loads_already_transferred")
	var full_demand := true
	for load in LOADS:
		full_demand = full_demand and (load in selected or snapshot.loads[load].source == "auxiliary")
	evidence.merge({"coupler_result": "engaged", "continuity_result": "held",
		"support_result": ("ready" if support_ready else "insufficient") if full_demand else "limited_demand",
		"sequence": ["guard_path_active", "coupler_made", "auxiliary_accepted_demand"]}, true)
	if full_demand and not support_ready:
		evidence.merge({"auxiliary_output": "fell_under_demand", "outcome": "support_insufficient",
			"rollback_result": "restored"}, true)
		evidence.sequence.append_array(["useful_support_insufficient", "auxiliary_output_dropped",
			"guard_path_retook_load", "rollback_restored"])
		for load in LOADS:
			evidence.final_loads[load] = _load("primary")
	else:
		evidence.merge({"auxiliary_output": "full_demand_held" if full_demand else "limited_demand_held",
			"outcome": "handoff_accepted"}, true)
		evidence.sequence.append("demand_held")
		for load in selected:
			evidence.final_loads[load] = _load("auxiliary")
	return evidence

static func _confirm(snapshot: Dictionary, evidence: Dictionary) -> Dictionary:
	# Once isolated, the accepted handoff reference is historical. Confirmation
	# verifies Auxiliary and the retained per-load continuity in the selected mode.
	evidence.primary_reference = "primary_isolated" if not snapshot.primary.available else evidence.primary_reference
	for load in LOADS:
		if snapshot.loads[load].source != "auxiliary" or snapshot.qualified.get(load, "") != snapshot.mode:
			return _refuse(evidence, "critical_transfer_unproven", "critical_source_or_continuity_missing")
	if snapshot.primary.available:
		return _refuse(evidence, "primary_not_isolated", "primary_contact_still_closed")
	if snapshot.auxiliary.protection != "clear" or snapshot.auxiliary.state != "running":
		return _refuse(evidence, "auxiliary_not_ready", "auxiliary_or_protection_not_ready")
	if not snapshot.continuity.enabled:
		return _refuse(evidence, "continuity_disabled", "guard_path_unavailable")
	if not snapshot.support.ready:
		evidence.support_result = "insufficient"
		return _refuse(evidence, "support_insufficient", "useful_support_insufficient")
	evidence.merge({"outcome": "full_service_confirmed", "coupler_result": "service_latched",
		"continuity_result": "previous_handoff_witnessed", "support_result": "ready",
		"auxiliary_output": "full_demand_held", "sequence": ["two_auxiliary_loads_verified",
			"full_demand_held", "primary_isolation_verified"]}, true)
	return evidence

static func _refuse(evidence: Dictionary, reason: String, witness: String) -> Dictionary:
	evidence.outcome = reason
	evidence.sequence.append(witness)
	return evidence

func _apply_handoff(frozen: Dictionary, result: Dictionary) -> void:
	_coupler = result.coupler_result
	_rollback = "none"
	if result.outcome not in ["support_insufficient", "handoff_accepted"]:
		_continuity_state = "refused" if result.continuity_result == "capacity_refused" else "inactive"
		_record("continuity_state_changed", {"state": _continuity_state, "test_uuid": result.test_uuid})
		return
	var load_set: Array = frozen.requested_loads.filter(func(load): return frozen.loads[load].source != "auxiliary")
	_set_stage("guarded_handoff")
	_contactor = "transition"
	_set_continuity("active", result.test_uuid)
	for load in load_set:
		_assign_source(load, "continuity", result.test_uuid)
	for load in load_set:
		_assign_source(load, "auxiliary", result.test_uuid)
	if result.rollback_result == "restored":
		_protection = "latched"
		# A full-demand loss also affects loads transferred on a prior trial.
		# The qualified guard covers both loads and returns them to Primary.
		_do_rollback("support_insufficient", result.test_uuid)
		result.final_loads = _load_states()
		_set_stage("auxiliary_preparation")
	else:
		for load in load_set:
			_qualified[load] = frozen.mode
		_contactor = "auxiliary" if _all_auxiliary() else "split"
		_set_continuity("inactive", result.test_uuid)
		_set_stage("auxiliary_critical_service" if _all_auxiliary() else "guarded_handoff")

func _do_rollback(reason: String, test_uuid: String) -> void:
	_rollback = "active"
	_record("rollback_started", {"reason": reason, "test_uuid": test_uuid, "loads": _load_states()})
	_set_continuity("active", test_uuid)
	var affected := LOADS.filter(func(load): return _sources[load] != "primary")
	for load in affected:
		_assign_source(load, "continuity", test_uuid)
	for load in affected:
		_assign_source(load, "primary", test_uuid)
	_qualified.clear()
	_coupler = "open"
	_contactor = "primary"
	_set_continuity("inactive", test_uuid)
	_rollback = "restored"
	_record("rollback_completed", {"reason": reason, "test_uuid": test_uuid, "loads": _load_states()})

func _snapshot() -> Dictionary:
	var isolated_capacity := 2 if _family == "C" else 1
	return {"family": _family, "mode": _controls.mode, "revision": _revision,
		"controls": _controls.duplicate(true), "stage": _stage, "loads": _load_states(),
		"qualified": _qualified.duplicate(), "coupler": _coupler, "contactor": _contactor, "pilot": _pilot,
		"noncritical": {"connected": _controls.noncritical_connected, "counts_toward_required_load": false},
		"rollback": _rollback, "primary": {"running": _primary_available, "available": _primary_available,
			"unloaded_stability": _primary_available, "loaded_stability": _primary_available,
			"reference_quality": "isolated" if not _primary_available else "drops_under_probe" if _family == "C" else "usable",
			"reference_available": _primary_available,
			"reference_under_demand": _primary_available and _family != "C",
			"carrying_circulation": _sources.circulation == "primary", "carrying_diagnostics": _sources.diagnostics == "primary",
			"safely_isolatable": _can_isolate()},
		"auxiliary": {"state": _auxiliary, "unloaded_stability": _auxiliary == "running",
			"compatibility": _controls.compatibility, "protection": _protection,
			"pilot_acceptance": _pilot == "accepted", "full_load_stability": _all_auxiliary() and _controls.support and _protection == "clear"},
		"support": {"running": _auxiliary == "running", "ready": _controls.support and _auxiliary == "running",
			"setting": "service" if _controls.support else "diverted"},
		"continuity": {"state": _continuity_state, "enabled": _controls.continuity, "ordinary_capacity": 2,
			"isolated_capacity": isolated_capacity, "isolated_reference": true,
			"eligible_loads": LOADS.duplicate() if _controls.mode == "live" or isolated_capacity >= 2 else ["circulation"]}}

func _all_auxiliary() -> bool:
	return _sources.circulation == "auxiliary" and _sources.diagnostics == "auxiliary"

func _can_isolate() -> bool:
	return (_primary_available and _all_auxiliary() and _protection == "clear" and _controls.support
		and _controls.continuity and _qualified.get("circulation") == _controls.mode
		and _qualified.get("diagnostics") == _controls.mode)

func _eligible() -> bool:
	var full: Dictionary = _receipts.get("full_service", {})
	return _active.is_empty() and full.get("test_uuid", "") == _latest and full.get("revision", -1) == _revision and full.get("outcome") == "full_service_confirmed"

func _touch() -> void:
	_revision += 1
	for stored in _receipts.values():
		if stored.revision == _revision - 1:
			_record("retained_receipt_updated", {"test_uuid": stored.test_uuid, "kind": stored.kind,
				"test_revision": stored.revision, "previous": true})

static func _load(source: String) -> Dictionary:
	return {"source": source, "supplied": source != "none", "continuity_path": source == "continuity",
		"operational": source != "none"}

func _load_states() -> Dictionary:
	var loads := {}
	for load in LOADS:
		loads[load] = _load(_sources[load])
	return loads

func _assign_source(load: String, source: String, test_uuid: String) -> void:
	var prior: String = _sources[load]
	_sources[load] = source
	_record("critical_load_source_changed", {"load": load, "before": _load(prior), "after": _load(source),
		"test_uuid": test_uuid})

func _set_continuity(value: String, test_uuid: String) -> void:
	var prior := _continuity_state
	_continuity_state = value
	_record("continuity_state_changed", {"before": prior, "state": value, "test_uuid": test_uuid})

func _set_stage(value: String) -> void:
	if value != _stage:
		var prior := _stage
		_stage = value
		_record("transfer_stage_changed", {"before": prior, "after": value})

func _record(kind: String, data: Dictionary) -> void:
	_events.append({"event_index": _events.size() + 1, "event_type": kind, "run_id": _run_id,
		"family": _family, "revision": _revision, "data": data.duplicate(true)})
	raw_event.emit(_events.back().duplicate(true))
