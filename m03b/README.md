# SPIN ARENA M0.3-B Physics Tests

Automated physics test framework (milestone M0.3-B.0). It runs each test
case several times from an identical reset, records every physics step,
writes CSVs and marks each case PASS / FAIL against limits stored in the
case itself. B1–B3 test cases build on this.

## Run

Headless (quits when done; exit code 0 = all PASS, 1 = any FAIL/INVALID):

```
godot --headless --path m03b -- out=<results folder> cases=B0-01,B0-02
```

Both arguments are optional: `cases` defaults to every case, `out` to
`user://results/<date_time>`. In the editor, press F5: the runner shows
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
| Total energy never rises above its earlier minimum (fraction of launch energy) | `max_energy_rebound_ratio` |
| Deepest tip or rim penetration | `max_penetration_m` |
| Largest RPM gap between repeats at the same step | `max_repeat_rpm_diff` |
| Angular momentum drift, torque-free cases only | `max_momentum_drift_ratio` |
| Energy drift, dissipation-free cases only | `max_energy_drift_ratio` |
| First-step RPM matches the launch RPM | `initial_rpm_tolerance_ratio` |
| Inertia tensor agrees with the engine's | `max_tensor_mismatch` |
| No abnormal state (non-finite values, runaway speed, falling through) | always |

Effective contact material follows the Godot Physics rule
(friction = min of both sides, bounce = sum clamped to 1); both sides and
the effective values are written to the summary.

## Cases

| ID | Purpose |
|---|---|
| B0-01 | Baseline with floor contact, M0.3-A conditions (900 RPM, 4°, 120 Hz) |
| B0-02 | Layer 1, free motion: no gravity, floor or drag; 900 RPM plus a 5 rad/s transverse kick |
