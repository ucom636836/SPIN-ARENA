class_name PhysicsTestRunner
extends Node3D

# Loads PhysicsTestCase resources, runs each one `repeats` times from
# an identical reset, collects every physics step, writes CSVs and
# marks each case PASS / FAIL against its own limits.
#
# Command line (after "--"):
#   cases=B0-01,B0-02   run only these test ids (default: all)
#   out=<folder>        results folder (default: user://results/<time>)
#   autoquit            quit when done (always on in --headless);
#                       exit code 0 = all PASS, 1 = any FAIL/INVALID

const CASE_DIR := "res://resources/test_cases"
const HOLD_STEPS := 3

const SUMMARY_HEADER := (
    "test_id,status,max_tilt,fall_time,energy_change,"
    + "runs,stable_spin_duration,energy_rebound_j,energy_rebound_ratio,"
    + "max_penetration_mm,momentum_drift,energy_drift,repeat_rpm_diff,"
    + "initial_rpm,launch_rpm,top_friction,top_bounce,floor_friction,floor_bounce,"
    + "effective_friction,effective_bounce,physics_hz,gyroscopic_correction,notes")

const RUN_HEADER := (
    "test_id,run,end_reason,end_time,steps,first_rpm,final_rpm,"
    + "max_tilt,fall_time,stable_spin_duration,energy_start,energy_end,"
    + "energy_rebound_j,max_penetration_mm,momentum_drift,energy_drift,"
    + "collisions,max_tensor_mismatch,max_attitude_residual_rad,bias_energy_sum_j,"
    + "raw_energy_rebound_j")

var cases: Array[PhysicsTestCase] = []
var case_index: int = 0
var run: int = 0
var phase: String = "idle"
var hold_steps: int = 0
var auto_quit: bool = false

var top: DiagnosticTop
var floor_body: StaticBody3D
var floor_shape: CollisionShape3D
var status_label: Label

var exporter: CSVExporter
var collector: DiagnosticCollector
var case_runs: Array[DiagnosticCollector] = []

var summary_lines: Array[String] = []
# One entry per case, turned into summary_lines at the end so that
# cross-case (convergence) checks can see every case first.
var case_results: Array[Dictionary] = []
var run_lines: Array[String] = []
var failed_cases: int = 0


func _ready() -> void:
    _build_world()

    var args := _parse_args()
    auto_quit = DisplayServer.get_name() == "headless" or args.has("autoquit")

    var stamp := Time.get_datetime_string_from_system().replace("-", "") \
        .replace(":", "").replace("T", "_")
    exporter = CSVExporter.new(args.get("out", "user://results/" + stamp))

    cases = _load_cases(str(args.get("cases", "")))
    summary_lines = [SUMMARY_HEADER]
    run_lines = [RUN_HEADER]
    _write_run_info()

    if cases.is_empty():
        push_error("No test cases found in " + CASE_DIR)
        failed_cases += 1
        _finish()
        return

    _start_case()


# ========================================
# World
# ========================================

func _build_world() -> void:
    var env_node := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color(0.06, 0.08, 0.12)
    env_node.environment = env
    add_child(env_node)

    var camera := Camera3D.new()
    camera.position = Vector3(0.13, 0.12, 0.17)
    add_child(camera)
    camera.look_at(Vector3(0.0, 0.016, 0.0))
    camera.current = true

    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-45.0, -30.0, 0.0)
    add_child(light)

    # 0.2 m slab with its top at y = 0 (validated in M0.2).
    floor_body = StaticBody3D.new()
    floor_body.name = "Floor"
    add_child(floor_body)

    floor_shape = CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(0.7, 0.2, 0.7)
    floor_shape.shape = box
    floor_shape.position.y = -0.1
    floor_body.add_child(floor_shape)

    var floor_mesh := MeshInstance3D.new()
    var visual_box := BoxMesh.new()
    visual_box.size = box.size
    floor_mesh.mesh = visual_box
    floor_mesh.position.y = -0.1
    floor_body.add_child(floor_mesh)

    top = DiagnosticTop.new()
    top.name = "DiagnosticTop"
    add_child(top)

    var ui := CanvasLayer.new()
    add_child(ui)
    var panel := PanelContainer.new()
    panel.position = Vector2(20, 20)
    panel.custom_minimum_size = Vector2(380, 0)
    ui.add_child(panel)
    status_label = Label.new()
    panel.add_child(status_label)


func _parse_args() -> Dictionary:
    var args := {}
    for a in OS.get_cmdline_user_args():
        var eq := a.find("=")
        if eq > 0:
            args[a.substr(0, eq)] = a.substr(eq + 1)
        else:
            args[a] = true
    return args


func _load_cases(filter: String) -> Array[PhysicsTestCase]:
    var wanted := filter.split(",", false)
    var found: Array[PhysicsTestCase] = []
    for file in DirAccess.get_files_at(CASE_DIR):
        var file_name := file.trim_suffix(".remap")
        if not file_name.ends_with(".tres"):
            continue
        var res := load(CASE_DIR.path_join(file_name))
        if res is PhysicsTestCase:
            if wanted.is_empty() or wanted.has(res.test_id):
                found.append(res)
    found.sort_custom(func(a, b): return a.test_id < b.test_id)
    return found


func _write_run_info() -> void:
    var info := Engine.get_version_info()
    var lines: Array[String] = ["key,value"]
    lines.append("godot_version,%s" % info.string)
    for key in [
        "physics/3d/physics_engine",
        "physics/3d/default_gravity",
        "physics/3d/solver/contact_max_allowed_penetration",
        "physics/3d/solver/contact_recycle_radius",
        "physics/3d/solver/contact_max_separation",
        "physics/3d/solver/solver_iterations",
        "physics/3d/solver/default_contact_bias",
    ]:
        lines.append("%s,%s" % [key, str(ProjectSettings.get_setting(key, "<missing>"))])
    lines.append("started_at,%s" % Time.get_datetime_string_from_system())
    lines.append("cases,%s" % ";".join(cases.map(func(c): return c.test_id)))
    exporter.write_lines("run_info.csv", lines)


# ========================================
# Case and run sequencing
# ========================================

func _current() -> PhysicsTestCase:
    return cases[case_index]


func _start_case() -> void:
    var test := _current()
    var problems := test.validate()
    if not problems.is_empty():
        case_results.append({"test": test, "invalid": problems})
        _next_case()
        return
    run = 0
    case_runs = []
    _start_run()


func _start_run() -> void:
    collector = DiagnosticCollector.new()
    collector.begin(_current(), run + 1)
    top.collector = collector
    PhysicsStateReset.reset(_current(), top, floor_body, floor_shape)
    hold_steps = 0
    phase = "hold"


func _physics_process(_delta: float) -> void:
    match phase:
        "hold":
            # A few frozen steps so contacts from the last run clear.
            hold_steps += 1
            if hold_steps >= HOLD_STEPS:
                PhysicsStateReset.launch(_current(), top)
                phase = "run"
        "run":
            if top.active:
                var reason := _end_reason()
                if not reason.is_empty():
                    _end_run(reason)
    _update_status()


func _end_reason() -> String:
    var test := _current()
    if collector.anomaly:
        return "abnormal"
    if collector.last_time >= test.max_duration_s:
        return "max_duration"
    if (test.stop_rpm > 0.0 and collector.last_time > 1.0
            and collector.last_rpm < test.stop_rpm):
        return "stopped"
    return ""


func _end_run(reason: String) -> void:
    top.collector = null
    top.hold(PhysicsStateReset.start_transform(_current()))
    exporter.write_run(collector)
    run_lines.append(_run_line(collector, reason))
    case_runs.append(collector)
    run += 1
    if run < _current().repeats:
        _start_run()
    else:
        case_results.append(_evaluate_case())
        _next_case()


func _next_case() -> void:
    case_index += 1
    if case_index < cases.size():
        _start_case()
    else:
        _finish()


func _finish() -> void:
    phase = "done"
    _check_references()
    for r in case_results:
        summary_lines.append(_summary_line(r))
    exporter.write_lines("test_summary.csv", summary_lines)
    exporter.write_lines("runs_summary.csv", run_lines)
    for line in summary_lines:
        print(line)
    print("Results: ", exporter.absolute_root())
    for e in exporter.errors:
        push_error("CSV export failed: " + e)
    status_label.text = "Done: %d case(s), %d not passed\n%s" % [
        cases.size(), failed_cases, exporter.absolute_root()]
    if auto_quit:
        get_tree().quit(1 if failed_cases > 0 or not exporter.errors.is_empty() else 0)


# ========================================
# Evaluation
# ========================================

func _run_line(c: DiagnosticCollector, reason: String) -> String:
    return "%s,%d,%s,%.6f,%d,%.4f,%.4f,%.4f,%.6f,%.6f,%.9f,%.9f,%.9f,%.4f,%.9f,%.9f,%d,%.9f,%.9f,%.12f,%.9f" % [
        c.test.test_id, c.run_index, reason, c.last_time, c.rpm_series.size(),
        c.first_rpm, c.last_rpm, c.max_tilt, c.fall_time, c.stable_spin_duration(),
        c.e0, c.e_end, c.energy_rebound, c.max_penetration * 1000.0,
        c.momentum_drift, c.energy_drift, c.collision_count, c.max_tensor_mismatch,
        c.max_attitude_residual, c.bias_energy_sum, c.raw_energy_rebound]


func _evaluate_case() -> Dictionary:
    var test := _current()
    var runs := case_runs
    var notes := PackedStringArray()   # failed checks
    var info := PackedStringArray()    # remarks that do not fail the case

    var rebound := 0.0
    var rebound_ratio := 0.0
    var penetration := 0.0
    var m_drift := 0.0
    var e_drift := 0.0
    var tensor := 0.0
    var rpm_error := 0.0
    var tilt_sum := 0.0
    var change_sum := 0.0
    var spin_sum := 0.0
    var fall_sum := 0.0
    var fall_runs := 0

    for c in runs:
        rebound = maxf(rebound, c.energy_rebound)
        if absf(c.e0) > 0.0:
            rebound_ratio = maxf(rebound_ratio, c.energy_rebound / absf(c.e0))
        penetration = maxf(penetration, c.max_penetration)
        m_drift = maxf(m_drift, c.momentum_drift)
        e_drift = maxf(e_drift, c.energy_drift)
        tensor = maxf(tensor, c.max_tensor_mismatch)
        if test.launch_rpm > 0.0:
            rpm_error = maxf(rpm_error, absf(c.first_rpm - test.launch_rpm) / test.launch_rpm)
        tilt_sum += c.max_tilt
        change_sum += c.e_end - c.e0
        spin_sum += c.stable_spin_duration()
        if c.fall_time >= 0.0:
            fall_sum += c.fall_time
            fall_runs += 1
        if c.anomaly:
            notes.append("run %d abnormal state at %.3f s" % [c.run_index, c.last_time])

    # Repeatability: largest RPM gap to run 1 at the same step.
    var repeat_diff := 0.0
    var base := runs[0].rpm_series
    for k in range(1, runs.size()):
        var other := runs[k].rpm_series
        if other.size() != base.size():
            notes.append("run %d has %d steps, run 1 has %d" % [
                runs[k].run_index, other.size(), base.size()])
        for i in mini(base.size(), other.size()):
            repeat_diff = maxf(repeat_diff, absf(other[i] - base[i]))

    if not top.inertia_valid:
        notes.append("inertia tensor invalid")
    if test.max_energy_rebound_ratio >= 0.0 and rebound_ratio > test.max_energy_rebound_ratio:
        notes.append("energy rose %s of launch energy (limit %s)" % [
            _sci(rebound_ratio), _sci(test.max_energy_rebound_ratio)])
    if test.floor_enabled and test.max_penetration_m >= 0.0 and penetration > test.max_penetration_m:
        notes.append("penetration %.3f mm (limit %.3f mm)" % [
            penetration * 1000.0, test.max_penetration_m * 1000.0])
    if runs.size() > 1 and test.max_repeat_rpm_diff >= 0.0 and repeat_diff > test.max_repeat_rpm_diff:
        notes.append("repeat RPM diff %.4f (limit %.4f)" % [repeat_diff, test.max_repeat_rpm_diff])
    if test.max_momentum_drift_ratio >= 0.0 and m_drift > test.max_momentum_drift_ratio:
        notes.append("angular momentum drift %s (limit %s)" % [_sci(m_drift), _sci(test.max_momentum_drift_ratio)])
    if test.max_energy_drift_ratio >= 0.0 and e_drift > test.max_energy_drift_ratio:
        notes.append("energy drift %s (limit %s)" % [_sci(e_drift), _sci(test.max_energy_drift_ratio)])
    if test.initial_rpm_tolerance_ratio >= 0.0 and rpm_error > test.initial_rpm_tolerance_ratio:
        notes.append("initial RPM off by %s" % _sci(rpm_error))
    if test.max_tensor_mismatch >= 0.0 and tensor > test.max_tensor_mismatch:
        notes.append("inertia tensor mismatch %s" % _sci(tensor))

    if test.contact_bias >= 0.0:
        info.append("contact_bias %.3f" % test.contact_bias)
    if fall_runs < runs.size() and test.floor_enabled:
        info.append("no body contact in %d of %d runs" % [runs.size() - fall_runs, runs.size()])

    var n := float(runs.size())
    return {
        "test": test,
        "failures": notes,
        "info": info,
        "mean_max_tilt": tilt_sum / n,
        # Summary columns between status and notes, in header order.
        "values": [
            tilt_sum / n,
            fall_sum / fall_runs if fall_runs > 0 else -1.0,
            change_sum / n, runs.size(), spin_sum / n,
            rebound, _sci(rebound_ratio), penetration * 1000.0,
            _sci(m_drift), _sci(e_drift), repeat_diff,
            runs[0].first_rpm, test.launch_rpm,
            test.top_friction, test.top_bounce, test.floor_friction, test.floor_bounce,
            PhysicsStateReset.effective_friction(test),
            PhysicsStateReset.effective_bounce(test),
            test.physics_hz, str(test.gyroscopic_correction)],
    }


# Convergence: a case with reference_test_id must match that case's
# mean max tilt within max_tilt_diff_deg.
func _check_references() -> void:
    var by_id := {}
    for r in case_results:
        by_id[r.test.test_id] = r
    for r in case_results:
        var test: PhysicsTestCase = r.test
        if r.has("invalid") or test.reference_test_id.is_empty():
            continue
        # Packed arrays are values in a Dictionary: edit a copy, store it back.
        var failures: PackedStringArray = r.failures
        var info: PackedStringArray = r.info
        var ref: Dictionary = by_id.get(test.reference_test_id, {})
        if ref.is_empty() or ref.has("invalid"):
            failures.append("reference %s was not run" % test.reference_test_id)
        else:
            var diff: float = absf(r.mean_max_tilt - ref.mean_max_tilt)
            var text := "max tilt %.3f deg vs %.3f deg in %s (diff %.3f)" % [
                r.mean_max_tilt, ref.mean_max_tilt, test.reference_test_id, diff]
            if test.max_tilt_diff_deg >= 0.0 and diff > test.max_tilt_diff_deg:
                failures.append(text + ", limit %.3f" % test.max_tilt_diff_deg)
            else:
                info.append(text)
        r.failures = failures
        r.info = info


func _summary_line(r: Dictionary) -> String:
    var test: PhysicsTestCase = r.test
    if r.has("invalid"):
        failed_cases += 1
        return "%s,INVALID%s,%s" % [
            test.test_id, ",".repeat(SUMMARY_HEADER.count(",") - 2),
            CSVExporter.quote("; ".join(r.invalid))]
    var failures: PackedStringArray = r.failures
    var status := "PASS" if failures.is_empty() else "FAIL"
    if status == "FAIL":
        failed_cases += 1
    var notes := failures.duplicate()
    notes.append_array(r.info)
    return ("%s,%s,%.4f,%.6f,%.9f,%d,%.6f,%.9f,%s,%.4f,%s,%s,%.6f,"
        + "%.4f,%.1f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%d,%s,%s") % (
        [test.test_id, status] + r.values + [CSVExporter.quote("; ".join(notes))])


# Short scientific notation (GDScript % has no %e).
static func _sci(x: float) -> String:
    if x == 0.0:
        return "0"
    var exponent := floori(log(absf(x)) / log(10.0))
    return "%.3fe%d" % [x / pow(10.0, exponent), exponent]


func _update_status() -> void:
    if status_label == null or phase == "done" or cases.is_empty():
        return
    var test := _current()
    status_label.text = "%s  run %d/%d\n%s\nt %.2f s | RPM %.1f | tilt %.2f deg" % [
        test.test_id, run + 1, test.repeats, test.description,
        collector.last_time if collector else 0.0,
        collector.last_rpm if collector else 0.0,
        collector.last_tilt if collector else 0.0]
