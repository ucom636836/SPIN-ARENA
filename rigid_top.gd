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

const BODY_MASS: float = 0.05
const BODY_RADIUS: float = 0.025
const BODY_HEIGHT: float = 0.008
const TIP_RADIUS: float = 0.0025
const TOP_CENTER_Y: float = 0.018

const MAX_LINEAR_SPEED: float = 20.0
const MAX_ANGULAR_SPEED: float = 2000.0

enum Command {
    NONE,
    RESET,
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
var ground_clearance_m: float = 0.0

var abnormal_state: bool = false
var last_error: String = ""


func _ready() -> void:
    mass = BODY_MASS

    # Cylinder inertia approximation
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


func request_reset() -> void:
    pending_command = Command.RESET


func request_launch() -> void:
    pending_command = Command.LAUNCH


func _integrate_forces(
    state: PhysicsDirectBodyState3D
) -> void:

    if pending_command != Command.NONE:

        var command: Command = pending_command

        pending_command = Command.NONE

        var initial_basis := Basis(
            Vector3.RIGHT,
            deg_to_rad(launch_tilt_deg)
        )

        state.transform = Transform3D(
            initial_basis,
            Vector3(0, 0.035, 0)
        )

        state.linear_velocity = Vector3.ZERO
        state.angular_velocity = Vector3.ZERO

        elapsed = 0.0

        launched = command == Command.LAUNCH

        if launched:
            state.angular_velocity = (
                initial_basis.y.normalized()
                * (launch_rpm * TAU / 60.0)
            )

        _record_state(state)
        return

    if launched:

        elapsed += state.step

        var axis: Vector3 = (
            state.transform.basis.y.normalized()
        )

        var spin: float = (
            state.angular_velocity.dot(axis)
        )

        if absf(spin) > 0.001:

            var inverse_axis_inertia: float = (
                axis.dot(
                    state.inverse_inertia_tensor * axis
                )
            )

            if inverse_axis_inertia > 0.000000001:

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

                var torque_limit: float = (
                    absf(spin)
                    /
                    (
                        inverse_axis_inertia
                        * state.step
                    )
                )

                state.apply_torque(
                    -signf(spin)
                    * minf(
                        torque_magnitude,
                        torque_limit
                    )
                    * axis
                )

    _record_state(state)


func _record_state(
    state: PhysicsDirectBodyState3D
) -> void:

    var axis: Vector3 = (
        state.transform.basis.y.normalized()
    )

    var spin: float = (
        state.angular_velocity.dot(axis)
    )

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

    contact_count = state.get_contact_count()

    linear_speed = (
        state.linear_velocity.length()
    )

    angular_speed = (
        state.angular_velocity.length()
    )

    # Rotational kinetic energy
    var inv_inertia: Basis = (
        state.inverse_inertia_tensor
    )

    var determinant: float = (
        inv_inertia.determinant()
    )

    var rotational_energy: float = 0.0

    if absf(determinant) > 0.000000000001:

        rotational_energy = (
            0.5
            * state.angular_velocity.dot(
                inv_inertia.inverse()
                * state.angular_velocity
            )
        )

    kinetic_energy_j = (
        0.5
        * mass
        * state.linear_velocity.length_squared()
        +
        rotational_energy
    )

    # Approximate clearance
    ground_clearance_m = (
        state.transform.origin.y
        - TIP_RADIUS
    )

    abnormal_state = not (
        is_finite(rpm)
        and is_finite(tilt_degrees)
        and is_finite(kinetic_energy_j)
        and is_finite(linear_speed)
    )

    abnormal_state = (
        abnormal_state
        or linear_speed > MAX_LINEAR_SPEED
        or angular_speed > MAX_ANGULAR_SPEED
        or state.transform.origin.y < -0.02
    )

    if abnormal_state and last_error.is_empty():

        last_error = (
            "Non-finite or implausible rigid-body state"
        )
