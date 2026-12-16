class_name RigidTop
extends RigidBody3D

# M0.2 SI units.
# Godot resolves gravity, collision,
# contact and rigid-body rotation.

@export_range(100.0, 1500.0, 10.0)
var launch_rpm: float = 900.0

@export_range(0.0, 15.0, 0.5)
var launch_tilt_deg: float = 4.0

@export var air_drag_coefficient: float = 0.000000000015
@export var residual_contact_torque_nm: float = 0.0
@export var stop_rpm: float = 60.0

# World-space height of the ground's top surface.
@export var ground_y: float = 0.0

const BODY_MASS: float = 0.05
const BODY_RADIUS: float = 0.025
const BODY_HEIGHT: float = 0.008
const TIP_RADIUS: float = 0.0025
const TOP_CENTER_Y: float = 0.018
const START_HEIGHT: float = 0.035

const MAX_LINEAR_SPEED: float = 20.0
const MAX_ANGULAR_SPEED: float = 2000.0

# Reset no longer goes through the physics step:
# it freezes the body directly (see request_reset).
enum Command {
    NONE,
    LAUNCH
}

var pending_command: Command = Command.NONE
var launched: bool = false

var elapsed: float = 0.0
var rpm: float = 0.0
var tilt_degrees: float = 0.0
var contact_count: int = 0

var linear_speed: float = 0.0
var angular_speed: float = 0.0
var kinetic_energy_j: float = 0.0

# Lowest point of each collision shape above the ground.
# Negative values are penetration depth.
var ground_clearance_m: float = 0.0
var rim_clearance_m: float = 0.0

var abnormal_state: bool = false
var last_error: String = ""


func _ready() -> void:
    mass = BODY_MASS

    # Solid-cylinder principal moments about the centre of mass,
    # in body axes (y = spin axis).
    inertia = Vector3(
        BODY_MASS * (
            3.0 * BODY_RADIUS * BODY_RADIUS
            + BODY_HEIGHT * BODY_HEIGHT
        ) / 12.0,

        BODY_MASS * BODY_RADIUS * BODY_RADIUS / 2.0,

        BODY_MASS * (
            3.0 * BODY_RADIUS * BODY_RADIUS
            + BODY_HEIGHT * BODY_HEIGHT
        ) / 12.0
    )

    # Body-local coordinates: same frame as the collision
    # shapes below, so the centre of mass sits at the
    # centre of the body cylinder.
    center_of_mass_mode = (
        RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
    )

    center_of_mass = Vector3(
        0,
        TOP_CENTER_Y,
        0
    )

    gravity_scale = 1.0

    linear_damp_mode = (
        RigidBody3D.DAMP_MODE_REPLACE
    )

    angular_damp_mode = (
        RigidBody3D.DAMP_MODE_REPLACE
    )

    linear_damp = 0.0
    angular_damp = 0.0

    can_sleep = false
    continuous_cd = true

    contact_monitor = true
    max_contacts_reported = 8

    collision_layer = 1
    collision_mask = 1

    # Standby holds the top completely still.
    freeze_mode = RigidBody3D.FREEZE_MODE_STATIC

    _create_geometry()
    request_reset()


func _create_geometry() -> void:
    var mat := PhysicsMaterial.new()

    mat.friction = 0.42
    mat.bounce = 0.0

    physics_material_override = mat

    # Main body collision
    var body_collision := CollisionShape3D.new()

    var body_shape := CylinderShape3D.new()

    body_shape.radius = BODY_RADIUS
    body_shape.height = BODY_HEIGHT

    body_collision.shape = body_shape
    body_collision.position.y = TOP_CENTER_Y

    add_child(body_collision)

    # Tip collision
    var tip_collision := CollisionShape3D.new()

    var tip_shape := SphereShape3D.new()

    tip_shape.radius = TIP_RADIUS

    tip_collision.shape = tip_shape
    tip_collision.position.y = TIP_RADIUS

    add_child(tip_collision)

    # Visual geometry
    _cylinder_mesh(
        BODY_RADIUS,
        BODY_HEIGHT,
        TOP_CENTER_Y,
        Color(0.1, 0.65, 0.9)
    )

    _cylinder_mesh(
        0.015,
        0.007,
        0.026,
        Color(0.9, 0.35, 0.25)
    )

    _cylinder_mesh(
        0.004,
        0.018,
        0.010,
        Color(0.75, 0.8, 0.85)
    )

    # Rotation marker
    var stripe := MeshInstance3D.new()

    var stripe_mesh := BoxMesh.new()

    stripe_mesh.size = Vector3(
        0.04,
        0.002,
        0.003
    )

    stripe.mesh = stripe_mesh
    stripe.position.y = 0.023

    var stripe_mat := StandardMaterial3D.new()

    stripe_mat.albedo_color = Color(
        1.0,
        0.85,
        0.15
    )

    stripe.material_override = stripe_mat

    add_child(stripe)


func _cylinder_mesh(
    radius: float,
    height: float,
    y: float,
    color: Color
) -> void:

    var visual := MeshInstance3D.new()

    var cylinder := CylinderMesh.new()

    cylinder.top_radius = radius
    cylinder.bottom_radius = radius
    cylinder.height = height
    cylinder.radial_segments = 40

    visual.mesh = cylinder
    visual.position.y = y

    var material := StandardMaterial3D.new()

    material.albedo_color = color
    material.roughness = 0.38

    visual.material_override = material

    add_child(visual)


func _start_transform() -> Transform3D:
    return Transform3D(
        Basis(
            Vector3.RIGHT,
            deg_to_rad(launch_tilt_deg)
        ),
        Vector3(0, START_HEIGHT, 0)
    )


# Standby: freeze the top at the start pose so gravity
# cannot move it until the next launch.
func request_reset() -> void:
    pending_command = Command.NONE
    launched = false
    elapsed = 0.0
    last_error = ""

    freeze = true

    global_transform = _start_transform()
    linear_velocity = Vector3.ZERO
    angular_velocity = Vector3.ZERO

    _record_state(
        global_transform,
        Vector3.ZERO,
        Vector3.ZERO,
        0
    )


func request_launch() -> void:
    last_error = ""
    pending_command = Command.LAUNCH
    freeze = false


func _integrate_forces(
    state: PhysicsDirectBodyState3D
) -> void:

    if pending_command == Command.LAUNCH:

        pending_command = Command.NONE

        var start: Transform3D = _start_transform()

        state.transform = start
        state.linear_velocity = Vector3.ZERO
        state.angular_velocity = (
            start.basis.y.normalized()
            * (launch_rpm * TAU / 60.0)
        )

        elapsed = 0.0
        launched = true

        _record_state(
            state.transform,
            state.linear_velocity,
            state.angular_velocity,
            state.get_contact_count()
        )
        return

    if launched:

        elapsed += state.step

        var axis: Vector3 = (
            state.transform.basis.y.normalized()
        )

        var spin: float = (
            state.angular_velocity.dot(axis)
        )

        # The spin axis is a principal axis, so its moment
        # of inertia is inertia.y: no matrix inverse needed.
        var axis_inertia: float = inertia.y

        if absf(spin) > 0.001 and axis_inertia > 0.0:

            var torque_magnitude: float = (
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
            var torque_limit: float = (
                absf(spin)
                * axis_inertia
                / state.step
            )

            state.apply_torque(
                -signf(spin)
                * minf(
                    torque_magnitude,
                    torque_limit
                )
                * axis
            )

    _record_state(
        state.transform,
        state.linear_velocity,
        state.angular_velocity,
        state.get_contact_count()
    )


func _record_state(
    xform: Transform3D,
    lin_vel: Vector3,
    ang_vel: Vector3,
    contacts: int
) -> void:

    var body_basis: Basis = xform.basis.orthonormalized()
    var axis: Vector3 = body_basis.y

    var spin: float = ang_vel.dot(axis)

    rpm = (
        absf(spin)
        * 60.0
        / TAU
    )

    tilt_degrees = rad_to_deg(
        acos(
            clampf(
                axis.dot(Vector3.UP),
                -1.0,
                1.0
            )
        )
    )

    contact_count = contacts

    linear_speed = lin_vel.length()
    angular_speed = ang_vel.length()

    # Rotational kinetic energy in the body's principal
    # frame: 0.5 * (Ix wx^2 + Iy wy^2 + Iz wz^2).
    var w: Vector3 = body_basis.transposed() * ang_vel

    var rotational_energy: float = 0.5 * (
        inertia.x * w.x * w.x
        + inertia.y * w.y * w.y
        + inertia.z * w.z * w.z
    )

    kinetic_energy_j = (
        0.5
        * mass
        * lin_vel.length_squared()
        +
        rotational_energy
    )

    _update_clearance(xform.origin, axis)

    abnormal_state = not (
        is_finite(rpm)
        and is_finite(tilt_degrees)
        and is_finite(kinetic_energy_j)
        and is_finite(linear_speed)
        and is_finite(ground_clearance_m)
    )

    abnormal_state = (
        abnormal_state
        or linear_speed > MAX_LINEAR_SPEED
        or angular_speed > MAX_ANGULAR_SPEED
        or xform.origin.y < ground_y - 0.02
    )

    if abnormal_state and last_error.is_empty():

        last_error = (
            "Non-finite or implausible rigid-body state"
        )


# Exact clearance of each collision shape against the
# horizontal ground plane at ground_y.
func _update_clearance(
    origin: Vector3,
    axis: Vector3
) -> void:

    # Tip sphere: centre is TIP_RADIUS up the spin axis.
    var tip_center: Vector3 = origin + axis * TIP_RADIUS

    ground_clearance_m = (
        tip_center.y
        - TIP_RADIUS
        - ground_y
    )

    # Body cylinder: lowest point of its bottom rim.
    var body_center: Vector3 = (
        origin + axis * TOP_CENTER_Y
    )

    var up: float = clampf(absf(axis.y), 0.0, 1.0)

    var rim_low: float = (
        body_center.y
        - 0.5 * BODY_HEIGHT * up
        - BODY_RADIUS * sqrt(1.0 - up * up)
    )

    rim_clearance_m = rim_low - ground_y
