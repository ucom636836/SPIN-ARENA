class_name PhysicsStateReset
extends RefCounted

# Puts the world and the top into the exact initial state a
# PhysicsTestCase describes. Every run starts from here, so no
# state can leak from one run into the next.


# Godot Physics combines the two sides of a contact as
# friction = min(a, b) and bounce = clamp(a + b, 0, 1).
# Between runs the top waits here, far from every surface, so the
# broadphase drops all contact pairs and their cached impulses. A launch
# close to the floor would otherwise keep the last run's pair (it is
# inside contact_max_separation) and warm-start from its end state.
const PARK := Transform3D(Basis(), Vector3(0.0, 2.0, 0.0))


static func effective_friction(test: PhysicsTestCase) -> float:
    return minf(test.top_friction, test.floor_friction)


static func effective_bounce(test: PhysicsTestCase) -> float:
    return clampf(test.top_bounce + test.floor_bounce, 0.0, 1.0)


static func effective_wall_friction(test: PhysicsTestCase) -> float:
    return minf(test.top_friction, test.wall_friction)


static func effective_wall_bounce(test: PhysicsTestCase) -> float:
    return clampf(test.top_bounce + test.wall_bounce, 0.0, 1.0)


static func start_transform(test: PhysicsTestCase) -> Transform3D:
    return Transform3D(
        Basis(Vector3.RIGHT, deg_to_rad(test.launch_tilt_deg)),
        Vector3(0.0, test.start_height_m, 0.0))


static func initial_angular_velocity(test: PhysicsTestCase) -> Vector3:
    var basis := start_transform(test).basis
    return (basis.y.normalized() * (test.launch_rpm * TAU / 60.0)
        + basis.x.normalized() * test.launch_transverse_radps)


# World settings, materials and a frozen top at the start pose.
static func reset(
    test: PhysicsTestCase,
    top: DiagnosticTop,
    floor_body: StaticBody3D,
    floor_shape: CollisionShape3D,
    wall_body: StaticBody3D,
    wall_shape: CollisionShape3D
) -> void:
    Engine.physics_ticks_per_second = test.physics_hz
    Engine.max_physics_steps_per_frame = maxi(8, ceili(test.physics_hz / 15.0))

    top.air_drag_coefficient = test.air_drag_coefficient
    top.gyroscopic_correction = test.gyroscopic_correction
    top.center_of_mass = Vector3(0.0, test.com_height_m, 0.0)

    var bias: float = test.contact_bias
    if bias < 0.0:
        bias = float(ProjectSettings.get_setting(
            "physics/3d/solver/default_contact_bias", 0.8))
    PhysicsServer3D.space_set_param(top.get_world_3d().space,
        PhysicsServer3D.SPACE_PARAM_CONTACT_DEFAULT_BIAS, bias)
    top.gravity_scale = 1.0 if test.gravity_enabled else 0.0

    var top_mat := PhysicsMaterial.new()
    top_mat.friction = test.top_friction
    top_mat.bounce = test.top_bounce
    top.physics_material_override = top_mat

    var floor_mat := PhysicsMaterial.new()
    floor_mat.friction = test.floor_friction
    floor_mat.bounce = test.floor_bounce
    floor_body.physics_material_override = floor_mat
    floor_shape.disabled = not test.floor_enabled

    var wall_mat := PhysicsMaterial.new()
    wall_mat.friction = test.wall_friction
    wall_mat.bounce = test.wall_bounce
    wall_body.physics_material_override = wall_mat
    wall_shape.disabled = not test.wall_enabled
    # The wall box is 0.02 m thick; its face sits at x = wall_x_m.
    wall_body.position = Vector3(test.wall_x_m + 0.01, 0.0, 0.0)
    wall_body.visible = test.wall_enabled

    top.hold(PARK)


static func launch(test: PhysicsTestCase, top: DiagnosticTop) -> void:
    top.launch(start_transform(test), initial_angular_velocity(test),
        test.launch_linear_velocity)
