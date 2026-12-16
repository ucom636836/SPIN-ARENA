# SPIN ARENA M0.3-B Physics Tests

Automated physics test framework (milestone M0.3-B.0). It runs each test
case several times from an identical reset, records every physics step,
writes CSVs and marks each case PASS / FAIL against limits stored in the
case itself. B1–B3 test cases build on this.

## Run

Headless (quits when done; exit code 0 = all PASS, 1 = any FAIL/INVALID):

```
godot --headless --fixed-fps 60 --path m03b -- out=<results folder> cases=B0-01,B0-02
```

`--fixed-fps 60` runs the simulation as fast as the CPU allows instead of
in real time (about 20x faster here); the results are bit-identical to a
real-time run. Both arguments after `--` are optional: `cases` defaults to
every case, `out` to `user://results/<date_time>`. In the editor, press F5: the runner shows
progress and stays open when done.

## Modules

| Module | File | Role |
|---|---|---|
| PhysicsTestRunner | `scripts/tests/physics_test_runner.gd` | Loads cases, sequences runs, evaluates PASS/FAIL |
| PhysicsTestCase | `scripts/tests/physics_test_case.gd` | Resource: launch, world, material, run and pass-limit settings |
| PhysicsStateReset | `scripts/physics/physics_state_reset.gd` | Applies a case and freezes the top at the start pose; launches it |
| DiagnosticCollector | `scripts/diagnostics/diagnostic_collector.gd` | Per-step rows, contact events and run metrics (from M0.3-A) |
| CSVExporter | `scripts/diagnostics/csv_exporter.gd` | Writes all result files |
| DiagnosticTop | `scripts/physics/diagnostic_top.gd` | The spinning top rigid body (from M0.3-A) |

Test cases live in `resources/test_cases/*.tres`. To add one, copy a
`.tres` file, change `test_id` and the values, and run the suite.

## Output

```
<out>/run_info.csv                                Godot version, engine, solver settings
<out>/test_summary.csv                            one row per case, with PASS/FAIL and notes
<out>/runs_summary.csv                            one row per run
<out>/<test_id>/run_NN_physics_diagnostics.csv    one row per physics step
<out>/<test_id>/run_NN_collision_events.csv       contact begin/end with position, normal, velocity, energy
```

## Pass checks

A negative limit in a case means "not checked".

| Check | Field |
|---|---|
| Penetration-corrected total energy never rises above its earlier minimum (fraction of launch energy) | `max_energy_rebound_ratio` |
| Deepest tip or rim penetration | `max_penetration_m` |
| Largest RPM gap between repeats at the same step | `max_repeat_rpm_diff` |
| Angular momentum drift, torque-free cases only | `max_momentum_drift_ratio` |
| Energy drift, dissipation-free cases only | `max_energy_drift_ratio` |
| First-step RPM matches the launch RPM | `initial_rpm_tolerance_ratio` |
| Inertia tensor agrees with the engine's | `max_tensor_mismatch` |
| Mean max tilt agrees with another case (convergence) | `reference_test_id`, `max_tilt_diff_deg` |
| No abnormal state (non-finite values, runaway speed, falling through) | always |

Effective contact material follows the Godot Physics rule
(friction = min of both sides, bounce = sum clamped to 1); both sides and
the effective values are written to the summary.

## Cases

| ID | Purpose |
|---|---|
| B0-01 | Baseline with floor contact: 900 RPM, 4°, **480 Hz**, 5 runs; max tilt must match B0-C960 within 2° |
| B0-02 | Layer 1, free motion: no gravity, floor or drag; 900 RPM plus a 5 rad/s transverse kick |
| B0-03 | Layer 1, free motion at high spin: 9000 RPM plus a 50 rad/s transverse kick |
| B0-C120, B0-C240, B0-C960 | Convergence series: B0-01 at 120 / 240 / 960 Hz, one run each, energy rise recorded but not judged |

The contact baseline runs at 480 Hz, not the 120 Hz first proposed for
M0.3-B, because the contact run only converges around 480–960 Hz (below).

## Gyroscopic correction

GodotPhysics3D (4.3) updates angular velocity as `dω/dt = I⁻¹τ` and keeps
ω fixed while it rotates the body, which drops the gyroscopic term of
Euler's equations. With it off, B0-02 shows the angular momentum direction
drifting by 5.1%, exactly the value predicted by the L–ω angle.

`DiagnosticTop.gyroscopic_correction` (per case: `gyroscopic_correction`,
default on) integrates the torque-free rotation exactly instead: the top
is axisymmetric, so it precesses about L at `|L|/I_x` while rolling about
its axis at `(1/I_y − 1/I_x)(L·a)`. Each step the top hands the engine the
single angular velocity whose rotation equals those two composed, keeps
the true angular momentum itself, and folds back the gravity and contact
impulses the engine applied. It adds no torque and no damping. Two
simpler attempts were rejected: an implicit body-frame step damped the
nutation away, and carrying L across the engine's attitude update gained
93% energy.

With the correction, B0-02 and B0-03 conserve angular momentum and energy
to about 1e-6.

### Contact runs depend on the physics rate

Same contact setup, 30 s:

| Rate | Case | Energy rise / launch energy | Max tilt | Body touches floor |
|---|---|---|---|---|
| 120 Hz | B0-C120 | 1.7e-3 | 31.1° | 26.8 s |
| 240 Hz | B0-C240 | 5.5e-6 | 14.1° | no |
| 480 Hz | B0-01 | 1.7e-5 | 7.2° | no |
| 960 Hz | B0-C960 | 1.9e-4 | 5.8° | no |

The tilt growth at 120 Hz is mostly a step-size error and converges only
around 480–960 Hz.

### Where the energy rise comes from

Splitting the largest rise into its parts (run 1 of each case):

| Rate | Rise | Δ rotational | Δ potential | Tip height change |
|---|---|---|---|---|
| 120 Hz | 1.6e-4 J | **+4.7e-4** | −3.7e-4 | down |
| 240 Hz | 5.3e-7 J | −5.9e-8 | **+5.7e-7** | up 1.2 µm |
| 480 Hz | 1.6e-6 J | −7.4e-7 | **+2.4e-6** | up 5.2 µm |
| 960 Hz | 1.9e-5 J | −1.5e-5 | **+3.4e-5** | up 71 µm |

- At 240 Hz and above the kinetic energy only falls (friction); the rise is
  potential energy: the tip's penetration into the floor gets shallower
  inside the solver's allowed band (0.2 mm), lifting the centre of mass.
  At 960 Hz, m·g·71 µm = 3.5e-5 J, matching the measured 3.4e-5 J. This is
  a position-level contact error, bounded by about m·g·0.2 mm ≈ 1e-4 J; it
  does not keep growing.
- At 120 Hz the rise is rotational energy: a real step-size error.
- The first suspect, contact position correction rotating the body, is
  ruled out: `attitude_residual_rad` (rotation not explained by the angular
  velocity) stays below 1e-9 rad in B0-01 and B0-C240, and setting
  `contact_bias` to 0 left the 960 Hz run unchanged.

So the energy checks now use a **penetration-corrected total**
(`total_mechanical_corrected_j`): for each part the engine reports in
contact with the floor, potential energy is counted as if that part sat on
the floor. A part that merely overshot into the floor during a fall, before
any contact exists, is not corrected, because its kinetic energy still
holds the whole fall (correcting it flagged the 960 Hz landing step). The
raw total stays in the CSV and the raw rebound in `runs_summary.csv`.

| Rate | Raw rebound | Corrected rebound |
|---|---|---|
| 120 Hz | 1.6e-4 J | 1.7e-4 J (real step-size error) |
| 240 Hz | 5.3e-7 J | 4.8e-7 J |
| 480 Hz | 1.6e-6 J | 6.7e-8 J |
| 960 Hz | 1.9e-5 J | 6.3e-8 J |

Diagnostics added for this, per step: `attitude_residual_rad` and
`bias_energy_step_j` (energy change that unexplained rotation causes at
constant angular momentum); per run: `max_attitude_residual_rad` and
`bias_energy_sum_j`. `contact_bias` sets the space's contact bias per case.

The step length used by the gyroscopic integration is
`1 / Engine.physics_ticks_per_second`, not `state.step`: right after the
runner changes the rate, `state.step` can still hold the old one, which
broke B0-02 when it ran after a 480 Hz case.
