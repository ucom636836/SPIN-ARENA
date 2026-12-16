class_name DiagnosticCollector
extends RefCounted

# Collects one run: a CSV row per physics step, collision events,
# and the running metrics that PhysicsTestRunner checks.
# Extends the M0.3-A per-step logging.

const STEP_HEADER := (
    "test_id,run,step,time,rpm,rpm_signed,tilt_deg,"
    + "linear_speed,angular_speed,omega_axial,omega_transverse,"
    + "angular_momentum_x,angular_momentum_y,angular_momentum_z,"
    + "kinetic_energy,kinetic_linear_j,kinetic_rotational_j,"
    + "potential_j,total_mechanical_j,total_mechanical_corrected_j,"
    + "contact_count,tip_contacts,body_contacts,"
    + "tip_clearance_m,rim_clearance_m,vertical_velocity,"
    + "tensor_mismatch,attitude_residual_rad,bias_energy_step_j,abnormal")

const EVENT_HEADER := (
    "test_id,run,step,time,event,part,"
    + "contact_position,contact_normal,relative_velocity,"
    + "normal_speed,energy_before,energy_after")

var test: PhysicsTestCase
var run_index: int = 0

var step_lines: Array[String] = []
var event_lines: Array[String] = []
var rpm_series := PackedFloat64Array()

# Latest values, for stop conditions and display.
var last_time: float = 0.0
var last_rpm: float = 0.0
var last_tilt: float = 0.0
var anomaly: bool = false

# Run metrics.
# Energy checks use the penetration-corrected total (see record()); the
# raw rebound is kept for reference.
var raw_energy_rebound: float = 0.0
var _raw_e_min: float = INF

var first_rpm: float = -1.0
var e0: float = 0.0
var e_end: float = 0.0
var e_min: float = INF
var energy_rebound: float = 0.0
var energy_drift: float = 0.0
var l0 := Vector3.ZERO
var momentum_drift: float = 0.0
var max_tilt: float = 0.0
var max_penetration: float = 0.0
var max_tensor_mismatch: float = 0.0
var first_tip_contact: float = -1.0
var fall_time: float = -1.0
var collision_count: int = 0
# Contact position correction (see DiagnosticTop.attitude_residual_rad).
var max_attitude_residual: float = 0.0
var bias_energy_sum: float = 0.0

var _prev_e: float = NAN
var _prev_parts := {}   # part -> contact count in the previous step
var _rim_below: bool = false


func begin(case_data: PhysicsTestCase, run: int) -> void:
    test = case_data
    run_index = run
    step_lines = [STEP_HEADER]
    event_lines = [EVENT_HEADER]
    rpm_series = PackedFloat64Array()


func record(s: Dictionary) -> void:
    var t: float = s.time
    var e_raw: float = s.e_total
    # The contact solver lets a resting contact sink up to its allowed
    # penetration and the depth wanders inside that band, which moves
    # potential energy without any work being done. For parts the engine
    # reports in contact, count potential energy as if that part sat on
    # the floor. A part that only overshot into the floor during a fall,
    # before any contact exists, is not corrected: its kinetic energy
    # still holds the whole fall.
    var lift: float = 0.0
    if test.floor_enabled:
        for c in s.contacts:
            var depth: float = -(s.tip_clearance if c.part == "tip" else s.rim_clearance)
            lift = maxf(lift, depth)
    var e: float = e_raw + s.weight * lift
    _raw_e_min = minf(_raw_e_min, e_raw)
    raw_energy_rebound = maxf(raw_energy_rebound, e_raw - _raw_e_min)
    var omega: Vector3 = s.omega
    var momentum: Vector3 = s.momentum
    var lin_vel: Vector3 = s.linear_velocity

    if first_rpm < 0.0:
        first_rpm = s.rpm
        e0 = e
        l0 = momentum

    # Energy: any rise above the lowest earlier value is unphysical
    # without external work.
    e_min = minf(e_min, e)
    energy_rebound = maxf(energy_rebound, e - e_min)
    if absf(e0) > 0.0:
        energy_drift = maxf(energy_drift, absf(e - e0) / absf(e0))
    if l0.length() > 0.0:
        momentum_drift = maxf(momentum_drift,
            (momentum - l0).length() / l0.length())
    e_end = e

    max_tilt = maxf(max_tilt, s.tilt)
    max_tensor_mismatch = maxf(max_tensor_mismatch, s.tensor_mismatch)
    max_attitude_residual = maxf(max_attitude_residual, s.attitude_residual)
    bias_energy_sum += s.bias_energy
    if test.floor_enabled:
        max_penetration = maxf(max_penetration,
            -minf(minf(s.tip_clearance, s.rim_clearance), 0.0))

    # Contacts per part, and begin/end events with geometry.
    var parts := {"tip": 0, "body": 0}
    var first_of := {}
    for c in s.contacts:
        parts[c.part] += 1
        if not first_of.has(c.part):
            first_of[c.part] = c

    for part in ["tip", "body"]:
        var before: int = _prev_parts.get(part, 0)
        var now: int = parts[part]
        if now > 0 and before == 0:
            collision_count += 1
            var c: Dictionary = first_of[part]
            var n: Vector3 = c.normal
            var v: Vector3 = c.velocity
            _event(s, part + "_contact_begin", part,
                _vec(c.position), _vec(n), _vec(v),
                "%.6f" % v.dot(n), e)
            if part == "tip" and first_tip_contact < 0.0:
                first_tip_contact = t
            if part == "body" and fall_time < 0.0:
                fall_time = t
        elif now == 0 and before > 0:
            _event(s, part + "_contact_end", part, "", "", "", "", e)
    _prev_parts = parts

    if test.floor_enabled:
        var below: bool = s.rim_clearance <= 0.0
        if below and not _rim_below:
            _event(s, "rim_geometry_ground_crossing", "body",
                "", "", "", "%.7f" % s.rim_clearance, e)
        _rim_below = below

    var finite: bool = (is_finite(e) and is_finite(s.tilt)
        and is_finite(momentum.length()))
    anomaly = (not finite
        or lin_vel.length() > 20.0
        or omega.length() > 2000.0
        or (test.floor_enabled and s.origin_y < -0.02))
    if anomaly:
        _event(s, "abnormal", "", "", "", "", "", e)

    last_time = t
    last_rpm = s.rpm
    last_tilt = s.tilt
    rpm_series.append(s.rpm)
    _prev_e = e

    step_lines.append(
        ("%s,%d,%d,%.6f,%.6f,%.6f,%.6f,"
        + "%.6f,%.6f,%.6f,%.6f,"
        + "%.9f,%.9f,%.9f,"
        + "%.9f,%.9f,%.9f,"
        + "%.9f,%.9f,%.9f,"
        + "%d,%d,%d,"
        + "%.7f,%.7f,%.6f,"
        + "%.6f,%.9f,%.12f,%d") % [
            test.test_id, run_index, s.step, t, s.rpm, s.rpm_signed, s.tilt,
            lin_vel.length(), omega.length(), s.omega_axial, s.omega_transverse,
            momentum.x, momentum.y, momentum.z,
            s.e_lin + s.e_rot, s.e_lin, s.e_rot,
            s.e_pot, e_raw, e,
            s.contacts.size(), parts.tip, parts.body,
            s.tip_clearance, s.rim_clearance, lin_vel.y,
            s.tensor_mismatch, s.attitude_residual, s.bias_energy, int(anomaly)])


# energy_before is the previous step's total energy.
func _event(s: Dictionary, kind: String, part: String,
        pos: String, normal: String, vel: String,
        value: String, e_after: float) -> void:
    var e_before: float = e_after if is_nan(_prev_e) else _prev_e
    event_lines.append("%s,%d,%d,%.6f,%s,%s,%s,%s,%s,%s,%.9f,%.9f" % [
        test.test_id, run_index, s.step, s.time, kind, part,
        pos, normal, vel, value, e_before, e_after])


# Vectors are written as x;y;z so they stay in one CSV column.
static func _vec(v: Vector3) -> String:
    return "%.6f;%.6f;%.6f" % [v.x, v.y, v.z]


# Time spinning on the tip before the body first touches the floor.
func stable_spin_duration() -> float:
    if first_tip_contact < 0.0:
        return 0.0
    var end_t: float = fall_time if fall_time >= 0.0 else last_time
    return maxf(0.0, end_t - first_tip_contact)
