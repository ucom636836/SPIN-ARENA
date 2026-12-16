class_name PhysicsTestCase
extends Resource

# One physics test: initial conditions, world settings, run
# length and PASS/FAIL limits. Saved as .tres files under
# res://resources/test_cases/ and loaded by PhysicsTestRunner.
#
# A negative limit means "not checked".

@export var test_id: String = ""
@export_multiline var description: String = ""

@export_group("Launch")
@export var launch_rpm: float = 900.0
@export var launch_tilt_deg: float = 4.0
# Initial angular velocity across the spin axis (wobble kick).
@export var launch_transverse_radps: float = 0.0
# Height of the body origin (bottom of the tip) at launch.
@export var start_height_m: float = 0.035
# Centre-of-mass velocity at launch.
@export var launch_linear_velocity: Vector3 = Vector3.ZERO

@export_group("Arena")
# A straight wall whose face is the plane x = wall_x_m, normal -x.
@export var wall_enabled: bool = false
@export var wall_x_m: float = 0.08
@export var wall_friction: float = 1.0
@export var wall_bounce: float = 0.0

@export_group("World")
@export var physics_hz: int = 120
@export var gravity_enabled: bool = true
@export var floor_enabled: bool = true
@export var air_drag_coefficient: float = 0.000000000015
# Integrate the gyroscopic term GodotPhysics3D leaves out.
# Height of the centre of mass above the tip bottom, along the spin axis.
# Moves only the mass centre (as with ballast): the collision shapes and
# the principal moments about the centre of mass stay the same.
@export var com_height_m: float = 0.018
@export var gyroscopic_correction: bool = true
# Contact position-correction strength for this case (space parameter
# contact_default_bias); negative = use the project setting.
@export var contact_bias: float = -1.0

@export_group("Materials")
@export var top_friction: float = 0.42
@export var top_bounce: float = 0.0
@export var floor_friction: float = 0.45
@export var floor_bounce: float = 0.0

@export_group("Run")
@export var repeats: int = 5
@export var max_duration_s: float = 30.0
# Stop once RPM drops below this after the first second (0 = off).
@export var stop_rpm: float = 60.0

@export_group("Pass criteria")
# Largest rise of total mechanical energy above its lowest earlier
# value, as a fraction of the launch energy. Without external work
# energy can only fall. Uses the penetration-corrected total: potential
# energy counted as if the lowest point sat on the floor. One free-fall
# step of integration error, 1/2 m (g h)^2, is allowed on top: a step
# that loses contact dips the total that much and it comes back.
@export var max_energy_rebound_ratio: float = 0.0001
# Deepest penetration into the floor or wall, on top of one step of travel
# at the fastest impact speed: collision is checked once per step, so a
# part arriving at speed v can sink about v * step before any contact
# exists. Limit = max_penetration_m + v_impact / physics_hz.
@export var max_penetration_m: float = 0.001
# Largest RPM difference between repeats at the same step.
@export var max_repeat_rpm_diff: float = 1.0
# |L(t) - L(0)| / |L(0)|: only meaningful without external torque.
@export var max_momentum_drift_ratio: float = -1.0
# |E(t) - E(0)| / E(0): only meaningful without dissipation.
@export var max_energy_drift_ratio: float = -1.0
# First sample RPM must match launch_rpm within this fraction.
@export var initial_rpm_tolerance_ratio: float = 0.001
@export var max_tensor_mismatch: float = 0.001
# Wall restitution measured from the centre-of-mass normal velocity may
# not exceed the effective wall bounce by more than this.
@export var max_restitution_excess: float = 0.05
# Only impacts arriving at least this fast are judged. In slow, long
# contacts the floor friction at the tip changes the centre-of-mass
# velocity more than the wall does, so the ratio means nothing there.
@export var min_restitution_speed_mps: float = 0.1
# Every contact normal must line up with the surface normal (floor +y,
# wall -x) at least this well (|cos|).
@export var min_normal_alignment: float = 0.99
# Steady precession rate (azimuth of the horizontal angular momentum,
# measured from precession_from_s to the end) against the exact slow
# root for a top whose centre of mass stays put (frictionless floor):
#   I_x cos(theta) W^2 - I_y w W + m g l = 0,
# l = centre of mass to the centre of the round tip. Negative = off.
@export var max_precession_error_ratio: float = -1.0
@export var precession_from_s: float = 2.0

@export_group("Convergence")
# Compare with another case in the same suite (usually the same setup
# at a finer physics rate): the mean max tilt must agree within
# max_tilt_diff_deg.
@export var reference_test_id: String = ""
@export var max_tilt_diff_deg: float = -1.0


# Problems that make the case unusable, empty if valid.
func validate() -> PackedStringArray:
    var problems := PackedStringArray()
    if test_id.is_empty():
        problems.append("test_id is empty")
    if repeats < 1:
        problems.append("repeats must be >= 1")
    if max_duration_s <= 0.0 or max_duration_s > 30.0:
        problems.append("max_duration_s must be in (0, 30]")
    if physics_hz < 30 or physics_hz > 1000:
        problems.append("physics_hz must be in [30, 1000]")
    if launch_rpm < 0.0:
        problems.append("launch_rpm must be >= 0")
    if com_height_m <= DiagnosticTop.TIP_RADIUS or com_height_m > 0.05:
        problems.append("com_height_m must be in (tip radius, 0.05]")
    for v in [top_friction, top_bounce, floor_friction, floor_bounce,
            wall_friction, wall_bounce]:
        if v < 0.0:
            problems.append("material values must be >= 0")
            break
    return problems
