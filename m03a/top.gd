class_name DiagnosticTop
extends RigidBody3D

# M0.3-A physics diagnostics.
# SI units: kg, m, s, rad/s.

const MASS: float = 0.05
const RADIUS: float = 0.025
const HEIGHT: float = 0.008
const BODY_Y: float = 0.018
const TIP_RADIUS: float = 0.0025
const START_HEIGHT: float = 0.035

# Collision shapes are added in this order in _ready(),
# so the engine's local shape index tells which part
# of the top a contact belongs to.
const SHAPE_BODY: int = 0
const SHAPE_TIP: int = 1

# Largest accepted relative mismatch between our world
# inertia tensor and the engine's inverse tensor.
const TENSOR_TOLERANCE: float = 0.001

const HEADER := (
    "step,time_s,rpm_signed,rpm_abs,"
    + "omega_total,omega_axial,omega_transverse,"
    + "angular_momentum_x,"
    + "angular_momentum_y,"
    + "angular_momentum_z,"
    + "angular_momentum_magnitude,"
    + "kinetic_linear_j,"
    + "kinetic_rotational_j,"
    + "potential_j,"
    + "total_mechanical_j,"
    + "tilt_deg,"
    + "contact_count,"
    + "tip_contacts,"
    + "body_contacts,"
    + "tip_clearance_m,"
    + "rim_clearance_m,"
    + "linear_speed,"
    + "tensor_mismatch,"
    + "abnormal"
)

const EVENT_HEADER := "step,time_s,event,value"

enum Command {
    NONE,
    LAUNCH
}

var command: Command = Command.NONE

var launch_rpm: float = 900.0
var launch_tilt_deg: float = 4.0

var air_drag_coefficient: float = 0.000000000015
var residual_contact_torque_nm: float = 0.0

# Read from the project so potential energy matches
# the gravity the engine actually applies.
var gravity: float = 9.8

var active: bool = false

var step_index: int = 0
var time_s: float = 0.0

var lines: Array[String] = []
var event_lines: Array[String] = []

var last_rpm: float = 0.0
var last_tilt: float = 0.0
var last_contact: int = 0
var last_tip_contacts: int = 0
var last_body_contacts: int = 0
var last_rim_clearance: float = 0.0

var anomaly: bool = false
var inertia_valid: bool = false
var max_tensor_mismatch: float = 0.0

var _rim_was_touching: bool = false
var _tensor_warned: bool = false


# ========================================
# Initialization
# ========================================

func _ready() -> void:

    gravity = float(
        ProjectSettings.get_setting(
            "physics/3d/default_gravity",
            9.8
        )
    )

    mass = MASS

    # Uniform cylinder, principal moments about the
    # centre of mass in body axes (y = spin axis).
    inertia = Vector3(
        MASS * (
            3.0 * RADIUS * RADIUS
            + HEIGHT * HEIGHT
        ) / 12.0,

        MASS * RADIUS * RADIUS / 2.0,

        MASS * (
            3.0 * RADIUS * RADIUS
            + HEIGHT * HEIGHT
        ) / 12.0
    )

    inertia_valid = _check_inertia()

    center_of_mass_mode = (
        RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
    )

    center_of_mass = Vector3(
        0.0,
        BODY_Y,
        0.0
    )

    can_sleep = false
    continuous_cd = true

    contact_monitor = true
    max_contacts_reported = 8

    linear_damp_mode = (
        RigidBody3D.DAMP_MODE_REPLACE
    )

    angular_damp_mode = (
        RigidBody3D.DAMP_MODE_REPLACE
    )

    linear_damp = 0.0
    angular_damp = 0.0

    # Standby holds the top completely still.
    freeze_mode = RigidBody3D.FREEZE_MODE_STATIC

    var mat := PhysicsMaterial.new()

    mat.friction = 0.42
    mat.bounce = 0.0

    physics_material_override = mat

    # Order matters: see SHAPE_BODY / SHAPE_TIP.
    var body_shape := CylinderShape3D.new()
    body_shape.radius = RADIUS
    body_shape.height = HEIGHT
    _add_shape(body_shape, BODY_Y)

    var tip_shape := SphereShape3D.new()
    tip_shape.radius = TIP_RADIUS
    _add_shape(tip_shape, TIP_RADIUS)

    # Visual model
    var visual := MeshInstance3D.new()

    var mesh := CylinderMesh.new()

    mesh.top_radius = RADIUS
    mesh.bottom_radius = RADIUS
    mesh.height = HEIGHT

    visual.mesh = mesh
    visual.position.y = BODY_Y

    var material := StandardMaterial3D.new()

    material.albedo_color = Color(
        0.1,
        0.7,
        0.9
    )

    visual.material_override = material

    add_child(visual)

    request_reset()


func _add_shape(
    shape: Shape3D,
    y: float
) -> void:

    var node := CollisionShape3D.new()

    node.shape = shape
    node.position.y = y

    add_child(node)


# The principal moments must be positive, finite and
# satisfy the triangle inequality of a real body.
func _check_inertia() -> bool:

    var i := inertia

    var positive := (
        i.x > 0.0 and i.y > 0.0 and i.z > 0.0
        and is_finite(i.x)
        and is_finite(i.y)
        and is_finite(i.z)
    )

    if not positive:
        return false

    return (
        i.x + i.y >= i.z
        and i.y + i.z >= i.x
        and i.z + i.x >= i.y
    )


func _start_transform() -> Transform3D:

    return Transform3D(
        Basis(
            Vector3.RIGHT,
            deg_to_rad(launch_tilt_deg)
        ),
        Vector3(0.0, START_HEIGHT, 0.0)
    )


# ========================================
# Commands
# ========================================

# Standby: freeze the top at the start pose so gravity
# cannot drop it before the next launch.
func request_reset() -> void:

    command = Command.NONE
    active = false

    freeze = true

    global_transform = _start_transform()
    linear_velocity = Vector3.ZERO
    angular_velocity = Vector3.ZERO

    _clear_logs()

    var axis := global_transform.basis.y.normalized()

    last_rpm = 0.0
    last_tilt = launch_tilt_deg
    last_rim_clearance = _rim_clearance(
        global_transform.origin,
        axis
    )


func request_launch() -> void:

    command = Command.LAUNCH
    freeze = false


func _clear_logs() -> void:

    step_index = 0
    time_s = 0.0

    lines = [HEADER]
    event_lines = [EVENT_HEADER]

    last_contact = 0
    last_tip_contacts = 0
    last_body_contacts = 0

    _rim_was_touching = false
    _tensor_warned = false

    anomaly = false
    max_tensor_mismatch = 0.0

    if not inertia_valid:
        event_lines.append("0,0.000000,inertia_invalid,1")


# ========================================
# Physics Integration
# ========================================

func _integrate_forces(
    state: PhysicsDirectBodyState3D
) -> void:

    if command == Command.LAUNCH:

        command = Command.NONE

        var start: Transform3D = _start_transform()

        state.transform = start
        state.linear_velocity = Vector3.ZERO
        state.angular_velocity = (
            start.basis.y.normalized()
            * (launch_rpm * TAU / 60.0)
        )

        _clear_logs()

        active = true

        _record(state)

        return

    if not active:
        return

    step_index += 1
    time_s += state.step

    var axis: Vector3 = (
        state.transform.basis.y.normalized()
    )

    var spin: float = (
        state.angular_velocity.dot(axis)
    )

    # The spin axis is a principal axis: its moment of
    # inertia is inertia.y, no matrix inverse needed.
    var axis_inertia: float = inertia.y

    if absf(spin) > 0.001 and inertia_valid:

        var torque: float = (
            maxf(
                0.0,
                residual_contact_torque_nm
            )
            +
            maxf(
                0.0,
                air_drag_coefficient
            ) * spin * spin
        )

        # Never brake past zero spin in one step.
        var limit: float = (
            absf(spin)
            * axis_inertia
            / state.step
        )

        state.apply_torque(
            -signf(spin)
            * minf(torque, limit)
            * axis
        )

    _record(state)


# ========================================
# Physics Diagnostics
# ========================================

func _rim_clearance(
    origin: Vector3,
    axis: Vector3
) -> float:

    var rim_center: Vector3 = origin + axis * BODY_Y

    var up: float = clampf(absf(axis.y), 0.0, 1.0)

    return (
        rim_center.y
        - RADIUS * sqrt(1.0 - up * up)
        - HEIGHT * 0.5 * up
    )


func _record(
    state: PhysicsDirectBodyState3D
) -> void:

    var rot: Basis = (
        state.transform.basis.orthonormalized()
    )

    var axis: Vector3 = rot.y

    var omega: Vector3 = state.angular_velocity

    var spin: float = omega.dot(axis)

    var transverse: float = (
        omega - axis * spin
    ).length()

    # World inertia tensor built from the body's principal
    # moments: I_world = R * diag(I) * R^T. No inverse of
    # the engine's tensor is needed.
    var tensor: Basis = (
        rot
        * Basis.from_scale(inertia)
        * rot.transposed()
    )

    var angular_momentum: Vector3 = tensor * omega

    # Validity check: the engine's inverse tensor applied
    # to L must give back omega.
    var tensor_mismatch: float = 0.0

    if omega.length() > 0.000001:

        tensor_mismatch = (
            (
                state.inverse_inertia_tensor
                * angular_momentum
                - omega
            ).length()
            / omega.length()
        )

    max_tensor_mismatch = maxf(
        max_tensor_mismatch,
        tensor_mismatch
    )

    var rot_energy: float = (
        0.5
        * omega.dot(angular_momentum)
    )

    var linear_energy: float = (
        0.5
        * MASS
        * state.linear_velocity.length_squared()
    )

    var com_position: Vector3 = (
        state.transform.origin
        + rot * center_of_mass
    )

    var potential: float = (
        MASS
        * gravity
        * com_position.y
    )

    var tilt: float = rad_to_deg(
        acos(
            clampf(
                axis.dot(Vector3.UP),
                -1.0,
                1.0
            )
        )
    )

    # Classify engine-reported contacts by shape.
    var contacts: int = state.get_contact_count()

    var tip_contacts: int = 0
    var body_contacts: int = 0

    for i in contacts:
        if state.get_contact_local_shape(i) == SHAPE_TIP:
            tip_contacts += 1
        else:
            body_contacts += 1

    var rim_clearance: float = _rim_clearance(
        state.transform.origin,
        axis
    )

    # Exact lowest point of the tip sphere.
    var tip_clearance: float = (
        state.transform.origin.y
        + axis.y * TIP_RADIUS
        - TIP_RADIUS
    )

    # ====================================
    # Abnormal State Detection
    # ====================================

    var finite: bool = (
        is_finite(spin)
        and is_finite(rot_energy)
        and is_finite(potential)
        and is_finite(tilt)
        and is_finite(
            angular_momentum.length()
        )
    )

    anomaly = (
        not finite
        or state.linear_velocity.length() > 20.0
        or omega.length() > 2000.0
        or state.transform.origin.y < -0.02
    )

    # ====================================
    # Display Values
    # ====================================

    last_rpm = (
        absf(spin)
        * 60.0
        / TAU
    )

    last_tilt = tilt
    last_rim_clearance = rim_clearance

    # ====================================
    # Events
    # ====================================

    _contact_event(
        "contact", last_contact, contacts
    )
    _contact_event(
        "tip_contact", last_tip_contacts, tip_contacts
    )
    _contact_event(
        "body_contact", last_body_contacts, body_contacts
    )

    if rim_clearance <= 0.0 and not _rim_was_touching:

        event_lines.append(
            "%d,%.6f,rim_geometry_ground_crossing,%.6f"
            % [
                step_index,
                time_s,
                rim_clearance
            ]
        )

    _rim_was_touching = rim_clearance <= 0.0

    last_contact = contacts
    last_tip_contacts = tip_contacts
    last_body_contacts = body_contacts

    if (
        tensor_mismatch > TENSOR_TOLERANCE
        and not _tensor_warned
    ):

        _tensor_warned = true

        event_lines.append(
            "%d,%.6f,inertia_tensor_mismatch,%.6f"
            % [
                step_index,
                time_s,
                tensor_mismatch
            ]
        )

    if anomaly:

        event_lines.append(
            "%d,%.6f,abnormal,1"
            % [
                step_index,
                time_s
            ]
        )

    # ====================================
    # CSV Recording
    # ====================================

    lines.append(
        (
            "%d,%.6f,%.6f,%.6f,"
            + "%.6f,%.6f,%.6f,"
            + "%.9f,%.9f,%.9f,%.9f,"
            + "%.9f,%.9f,%.9f,%.9f,"
            + "%.6f,%d,%d,%d,%.7f,%.7f,"
            + "%.6f,%.6f,%d"
        ) % [
            step_index,
            time_s,

            spin * 60.0 / TAU,
            last_rpm,

            omega.length(),
            spin,
            transverse,

            angular_momentum.x,
            angular_momentum.y,
            angular_momentum.z,
            angular_momentum.length(),

            linear_energy,
            rot_energy,
            potential,
            linear_energy + rot_energy + potential,

            tilt,
            contacts,
            tip_contacts,
            body_contacts,

            tip_clearance,
            rim_clearance,

            state.linear_velocity.length(),
            tensor_mismatch,
            int(anomaly)
        ]
    )


func _contact_event(
    kind: String,
    before: int,
    now: int
) -> void:

    if now > 0 and before == 0:

        event_lines.append(
            "%d,%.6f,%s_begin,%d"
            % [step_index, time_s, kind, now]
        )

    elif now == 0 and before > 0:

        event_lines.append(
            "%d,%.6f,%s_end,0"
            % [step_index, time_s, kind]
        )


# ========================================
# CSV Export
# ========================================

func save_logs() -> String:

    var csv_path := "user://m03a_steps.csv"
    var events_path := "user://m03a_events.csv"

    for pair in [
        [csv_path, lines],
        [events_path, event_lines]
    ]:

        var file := FileAccess.open(
            pair[0],
            FileAccess.WRITE
        )

        if file == null:

            return (
                "Write failed: "
                + str(pair[0])
            )

        for row in pair[1]:
            file.store_line(row)

        file.close()

    return ProjectSettings.globalize_path(
        csv_path
    )
