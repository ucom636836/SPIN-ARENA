class_name DiagnosticTop
extends RigidBody3D

# Spinning top rigid body, carried over from M0.3-A.
# SI units: kg, m, s, rad/s.
#
# The top only simulates and measures. Initial conditions come from
# PhysicsStateReset; every physics step it hands one sample to
# `collector` (a DiagnosticCollector) if one is set.

const MASS: float = 0.05
const RADIUS: float = 0.025
const HEIGHT: float = 0.008
const BODY_Y: float = 0.018
const TIP_RADIUS: float = 0.0025

# Collision shapes are added in this order in _ready(), so the
# engine's local shape index tells which part a contact belongs to.
const SHAPE_BODY: int = 0
const SHAPE_TIP: int = 1

var air_drag_coefficient: float = 0.000000000015
var residual_contact_torque_nm: float = 0.0

# Project gravity; potential energy uses gravity * gravity_scale.
var gravity: float = 9.8

var collector: DiagnosticCollector = null

var active: bool = false
var inertia_valid: bool = false

var step_index: int = 0
var time_s: float = 0.0

var _pending_launch: bool = false
var _launch_transform: Transform3D = Transform3D.IDENTITY
var _launch_angular: Vector3 = Vector3.ZERO


func _ready() -> void:
    gravity = float(ProjectSettings.get_setting(
        "physics/3d/default_gravity", 9.8))

    mass = MASS

    # Uniform cylinder: principal moments about the centre of
    # mass in body axes (y = spin axis).
    inertia = Vector3(
        MASS * (3.0 * RADIUS * RADIUS + HEIGHT * HEIGHT) / 12.0,
        MASS * RADIUS * RADIUS / 2.0,
        MASS * (3.0 * RADIUS * RADIUS + HEIGHT * HEIGHT) / 12.0
    )
    inertia_valid = _check_inertia()

    center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
    center_of_mass = Vector3(0.0, BODY_Y, 0.0)

    can_sleep = false
    continuous_cd = true
    contact_monitor = true
    max_contacts_reported = 8

    linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
    angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
    linear_damp = 0.0
    angular_damp = 0.0

    freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
    freeze = true

    # Order matters: see SHAPE_BODY / SHAPE_TIP.
    var body_shape := CylinderShape3D.new()
    body_shape.radius = RADIUS
    body_shape.height = HEIGHT
    _add_shape(body_shape, BODY_Y)

    var tip_shape := SphereShape3D.new()
    tip_shape.radius = TIP_RADIUS
    _add_shape(tip_shape, TIP_RADIUS)

    var visual := MeshInstance3D.new()
    var mesh := CylinderMesh.new()
    mesh.top_radius = RADIUS
    mesh.bottom_radius = RADIUS
    mesh.height = HEIGHT
    visual.mesh = mesh
    visual.position.y = BODY_Y
    var material := StandardMaterial3D.new()
    material.albedo_color = Color(0.1, 0.7, 0.9)
    visual.material_override = material
    add_child(visual)


func _add_shape(shape: Shape3D, y: float) -> void:
    var node := CollisionShape3D.new()
    node.shape = shape
    node.position.y = y
    add_child(node)


# Principal moments must be positive, finite and satisfy the
# triangle inequality of a real mass distribution.
func _check_inertia() -> bool:
    var i := inertia
    if not (i.x > 0.0 and i.y > 0.0 and i.z > 0.0
            and is_finite(i.x) and is_finite(i.y) and is_finite(i.z)):
        return false
    return i.x + i.y >= i.z and i.y + i.z >= i.x and i.z + i.x >= i.y


# Freeze at a pose: nothing moves until launch().
func hold(xform: Transform3D) -> void:
    _pending_launch = false
    active = false
    freeze = true
    global_transform = xform
    linear_velocity = Vector3.ZERO
    angular_velocity = Vector3.ZERO


# Unfreeze and set the exact initial state inside the next
# physics step, so the first sample is the launch state.
func launch(xform: Transform3D, initial_angular: Vector3) -> void:
    _launch_transform = xform
    _launch_angular = initial_angular
    _pending_launch = true
    freeze = false


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
    if _pending_launch:
        _pending_launch = false
        state.transform = _launch_transform
        state.linear_velocity = Vector3.ZERO
        state.angular_velocity = _launch_angular
        active = true
        step_index = 0
        time_s = 0.0
        _emit(state)
        return

    if not active:
        return

    step_index += 1
    time_s += state.step

    var axis: Vector3 = state.transform.basis.y.normalized()
    var spin: float = state.angular_velocity.dot(axis)

    # Axial drag. The spin axis is a principal axis, so its
    # moment of inertia is inertia.y.
    if absf(spin) > 0.001 and inertia_valid:
        var torque: float = (
            maxf(0.0, residual_contact_torque_nm)
            + maxf(0.0, air_drag_coefficient) * spin * spin)
        # Never brake past zero spin in one step.
        var limit: float = absf(spin) * inertia.y / state.step
        state.apply_torque(-signf(spin) * minf(torque, limit) * axis)

    _emit(state)


func rim_clearance(origin: Vector3, axis: Vector3) -> float:
    var up: float = clampf(absf(axis.y), 0.0, 1.0)
    return (origin.y + axis.y * BODY_Y
        - RADIUS * sqrt(1.0 - up * up)
        - HEIGHT * 0.5 * up)


func _emit(state: PhysicsDirectBodyState3D) -> void:
    if collector == null:
        return

    var rot: Basis = state.transform.basis.orthonormalized()
    var axis: Vector3 = rot.y
    var omega: Vector3 = state.angular_velocity
    var spin: float = omega.dot(axis)

    # World inertia tensor from the principal moments.
    var tensor: Basis = rot * Basis.from_scale(inertia) * rot.transposed()
    var momentum: Vector3 = tensor * omega

    var tensor_mismatch: float = 0.0
    if omega.length() > 0.000001:
        tensor_mismatch = (
            (state.inverse_inertia_tensor * momentum - omega).length()
            / omega.length())

    var com: Vector3 = state.transform.origin + rot * center_of_mass
    var lin_vel: Vector3 = state.linear_velocity

    var e_lin: float = 0.5 * MASS * lin_vel.length_squared()
    var e_rot: float = 0.5 * omega.dot(momentum)
    var e_pot: float = MASS * gravity * gravity_scale * com.y

    var contacts: Array[Dictionary] = []
    for i in state.get_contact_count():
        var shape: int = state.get_contact_local_shape(i)
        contacts.append({
            "part": "tip" if shape == SHAPE_TIP else "body",
            "position": state.get_contact_local_position(i),
            "normal": state.get_contact_local_normal(i),
            "velocity": state.get_contact_local_velocity_at_position(i),
        })

    collector.record({
        "step": step_index,
        "time": time_s,
        "rpm_signed": spin * 60.0 / TAU,
        "rpm": absf(spin) * 60.0 / TAU,
        "omega": omega,
        "omega_axial": spin,
        "omega_transverse": (omega - axis * spin).length(),
        "momentum": momentum,
        "e_lin": e_lin,
        "e_rot": e_rot,
        "e_pot": e_pot,
        "e_total": e_lin + e_rot + e_pot,
        "tilt": rad_to_deg(acos(clampf(axis.dot(Vector3.UP), -1.0, 1.0))),
        "contacts": contacts,
        "tip_clearance": state.transform.origin.y + axis.y * TIP_RADIUS - TIP_RADIUS,
        "rim_clearance": rim_clearance(state.transform.origin, axis),
        "com_y": com.y,
        "linear_velocity": lin_vel,
        "tensor_mismatch": tensor_mismatch,
        "origin_y": state.transform.origin.y,
    })
