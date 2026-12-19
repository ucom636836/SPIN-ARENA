## M2.0–M2.4 (playable prototype)

Plan and progress: `../docs/M2_PLAN.md`.

- `scenes/game/battle.tscn`: one battle, the player's top (blue) against a
  CPU top (red), on the A5-02 world through `PhysicsStateReset`. Only the
  launch is chosen; nothing but the physics acts during the battle.
  `BattleJudge` decides it (30 s limit).
- Controls: Left/Right (A/D) direction, Up/Down (W/S) spin 600 to 3000
  RPM, hold Space to charge the speed (0.3 to 2.0 m/s) and release to
  launch, R next battle (next CPU seed), Esc quit.
- To play: open this folder in Godot (4.4 or later with Jolt: copy
  `jolt_override.cfg` to `override.cfg`) and run the scene, or
  `godot --path m03b res://scenes/game/battle.tscn`.
- `-- autoplay battles=6 seed=1` picks the player's launch like the CPU's
  and prints every result (works with `--headless`).
- `aim=<s>` (with autoplay) holds the aim this long before launching, as a
  player would; the launch is then not on the frame that builds the arena.
- `shots=<dir>` (with autoplay, in a window) holds the aim for 1 s, saves
  screenshots at the aim, 0.3, 1 and 3 s and the result, and prints the
  battle's frame times.
- `player=<deg>,<m/s>,<rpm>` and `cpu=<deg>,<m/s>,<rpm>` (with autoplay)
  fix a launch, clamped to the player's ranges; the seed still picks the
  rest, so the random sequence is unchanged.
- After each battle a `check` line gives the deepest arena and top-to-top
  overlap (mm, with the time), the top speed, the farthest distance from
  the centre and whether every value stayed finite.
- M2.1: the tops have a shaft (radius 2.5 mm, from 7.5 to 14 mm) between
  the tip and the body, and `TopContact` pushes overlapping tops apart
  after the impulses (down to `ARENA_SLOP`), as the arena contact does.
- M2.2: the CPU's launch ranges are the `CPU_*` constants, drawn in
  `_random_launch()`.
- M2.4: `cpu_range=<m/s min>,<m/s max>,<rpm min>,<rpm max>` draws from
  other ranges without editing the code. The ranges are now 0.5-1.2 m/s and
  1400-2200 RPM (median battle 8.6 s over 120 seeds, was 5 s with 45 %
  ending within 3 s).
- M2.3: spin and tilt gauges for both tops (the tilt bar ends where the
  body's rim reaches a flat floor, 29.2 deg), a ring at each top-to-top
  contact sized by the speed change it gives (`other_top_impulse()`), and
  a result panel. Display only: it reads the tops and never writes them.

## M1.4 (high-speed collisions)

Details and data: `../docs/M1.4_RESULTS.md`.

- A part that would reach the surface within the step bounces in that
  step (target `-bounce * vn`, stopping short by at most its gap) when
  the restitution is above zero; before, it arrived at rest and the bounce
  was lost. Applies to `TopContact` and the analytic arena and edge.
- `max_top_penetration_m`: deepest overlap between the two tops.
- The system angular momentum check stops 10 steps after the tops' last
  contact: further out, `r x p` about the origin moves by about 1e-6 of
  itself from single-precision positions alone.
- Cases `A4-01` to `A4-07`, with `A4-C05` to `A4-C07` at twice the rate
  for convergence.
- Time of impact (analytic arena and edge): when a part would reach the
  surface within the step, every contact is solved at the pose of the
  earliest such moment tau (centre moved by v tau, attitude turned freely
  for tau), and the engine is given that step's blend of the motion before
  and after the impact (`_hand_over_impact`); the true linear velocity is
  put back at the start of the next step. A 4 m/s impact on the fillet now
  converges at 960 Hz.# SPIN ARENA M0.3-B Physics Tests

Automated physics test framework for SPIN ARENA M0.3-B. It runs each test
case several times from an identical reset, records every physics step,
writes CSVs, marks each case PASS / FAIL against limits stored in the case
itself, compares the results with a stored baseline (regression check) and
writes a readable report. Cases: B0 (framework baseline), B1 (wall
impact), B2 (launch RPM), B3 (centre of mass).

Conclusions, plan checklist, known limits and recommendations for M1 are
in `VALIDATION_REPORT.md` (Traditional Chinese).

## M1.5 (battle state and result)

Details and data: `../docs/M1.5_RESULTS.md`.

- `battle_enabled` judges a two-top case as a battle (`BattleJudge`,
  `scripts/battle/battle_judge.gd`) from measured state only. Once both
  tops' samples of a step are in, a top has lost when its body has stayed
  on the floor for `battle_fall_hold_s` (fall) or its spin is below
  `battle_stop_rpm` (spin_out). The first such step ends the run: the
  other top wins, or it is a draw if both lost there; reaching
  `battle_time_limit_s` is a draw (time_limit). No ring-out: the arena
  wall keeps the tops in.
- Every run of a battle case must end with the same result at the same
  step; `expected_winner` (0 draw, 1, 2) and `expected_battle_reason`
  check the result.
- Cases `A5-01` to `A5-05`.
- Timing: `scenes/tests/physics_benchmark.tscn` (`-- cases=A5-01,A1-01`)
  times every physics step by the wall clock, with the diagnostics on and
  off, and writes `user://benchmark.csv` (or `out=`).
- Performance: the arena contact leaves out a disc that cannot reach the
  surface this step (`ArenaProfile.cylinder_gap_bound`, a lower bound on
  its gap), and both contact solvers skip unchanged impulses and stop a
  pass early once nothing changes. The results are the same as before.## Run

Headless (quits when done; exit code 0 = all PASS and no regression,
1 = any FAIL/INVALID or regression):

```
godot --headless --fixed-fps 60 --path m03b -- out=<results folder> cases=B0-01,B0-02
```

The whole suite (28 cases) takes about 3 minutes.

`--fixed-fps 60` runs the simulation as fast as the CPU allows instead of
in real time (about 20x faster here); the results are bit-identical to a
real-time run. Both arguments after `--` are optional: `cases` defaults to
every case, `out` to `user://results/<date_time>`. In the editor, press F5: the runner shows
progress and stays open when done.

### Regression baseline

Every run compares its summary with
`resources/baseline/test_summary_baseline.csv` (`baseline=<file>` picks
another). After a deliberate change, review the new results, then store
them as the new baseline:

```
godot --headless --fixed-fps 60 --path m03b -- out=<results folder> save_baseline
```

and commit the baseline file with the change. The tolerances
(`RegressionBaseline.TOLERANCES`) cover the known run-to-run spread with
room to spare: status must match; max tilt ±0.5°, fall time ±0.05 s
(and both must agree on "never"), stable spin ±0.1 s, energy change
±2e-4 J, energy rise ratio ±(1e-5 + 20 %), penetration ±0.05 mm, repeat
RPM gap ±0.5, initial RPM ±0.1, mean restitution ±0.005, tilt after the
wall ±0.5°, precession rate ±0.2 %.

## Modules

| Module | File | Role |
|---|---|---|
| PhysicsTestRunner | `scripts/tests/physics_test_runner.gd` | Loads cases, sequences runs, evaluates PASS/FAIL |
| PhysicsTestCase | `scripts/tests/physics_test_case.gd` | Resource: launch, world, material, run and pass-limit settings |
| PhysicsStateReset | `scripts/physics/physics_state_reset.gd` | Applies a case and freezes the top at the start pose; launches it |
| DiagnosticCollector | `scripts/diagnostics/diagnostic_collector.gd` | Per-step rows, contact events and run metrics (from M0.3-A) |
| CSVExporter | `scripts/diagnostics/csv_exporter.gd` | Writes all result files |
| RegressionBaseline | `scripts/tests/regression_baseline.gd` | Compares the summary with the stored baseline, metric by metric |
| ReportWriter | `scripts/diagnostics/report_writer.gd` | Writes report.md |
| DiagnosticTop | `scripts/physics/diagnostic_top.gd` | The spinning top rigid body (from M0.3-A) |

Test cases live in `resources/test_cases/*.tres`. To add one, copy a
`.tres` file, change `test_id` and the values, and run the suite.

## Output

```
<out>/report.md                                   readable report: result, one row per case, regressions
<out>/regression.csv                              every compared metric: baseline, current, allowed, result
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
| Penetration-corrected total energy never rises above its earlier minimum (fraction of launch energy, plus one free-fall step ½·m·(g·Δt)², Δt = the physics step) | `max_energy_rebound_ratio` |
| Deepest tip or rim penetration, beyond one step of travel at the fastest floor impact speed (limit = `max_penetration_m` + v_impact / physics_hz) | `max_penetration_m` |
| Largest RPM gap between repeats at the same step | `max_repeat_rpm_diff` |
| Angular momentum drift, torque-free cases only | `max_momentum_drift_ratio` |
| Energy drift, dissipation-free cases only | `max_energy_drift_ratio` |
| First-step RPM matches the launch RPM | `initial_rpm_tolerance_ratio` |
| Inertia tensor agrees with the engine's | `max_tensor_mismatch` |
| Mean max tilt agrees with another case (convergence) | `reference_test_id`, `max_tilt_diff_deg` |
| Wall cases: the top reaches the wall | `wall_enabled` |
| Deepest wall penetration, same rule with the wall impact speed | `max_penetration_m` |
| Wall restitution (centre-of-mass normal speed out / in) at most the effective wall bounce plus a margin, for impacts arriving at `min_restitution_speed_mps` or faster | `max_restitution_excess` |
| Every contact normal lines up with its surface normal (floor +y, wall −x, curved edge: the analytic normal at the contact point) | `min_normal_alignment` |
| Edge cases: the top reaches the edge; deepest edge penetration (behind the analytic surface), same rule with the edge impact speed | `edge_enabled`, `max_penetration_m` |
| Steady precession rate matches the exact slow root (frictionless floor) | `max_precession_error_ratio`, `precession_from_s` |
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
| B2-01 … B2-06 | RPM study: 300 / 450 / 600 / 900 / 1500 / 3000 RPM, otherwise as B0-01, 3 runs, 30 s |
| B2-P1, B2-P2, B2-P3 | Precession check: 900 / 1500 / 3000 RPM on a frictionless floor, 12 s; rate must match theory within 1% |
| B3-01 … B3-07 | Centre-of-mass study, parts mass model: 12 / 15 / 18 / 21 / 24 / 17.1 / 16.2 mm above the tip bottom, 900 RPM, otherwise as B0-01, 3 runs, 30 s |
| B3-P1, B3-P2 | Precession check, parts mass model, centre of mass at 12 / 24 mm, 1500 RPM, frictionless floor |
| B1-C01, B1-C02, B1-C03 | Curved arena edge (quarter circle, R 30 mm, 24 facets) hit at 1.0 / 1.5 / 2.5 m/s; normal alignment and repeat spread recorded only (see B1-C) |
| B1-D01 … B1-D05 | High-speed wall impact: 2 / 3 / 5 m/s at 480 Hz, 5 m/s at 960 Hz, 5 m/s without continuous CD; 3 runs |
| B1-E01 … B1-E05 | Hard landing, tilted 30°: 2 / 3 / 5 m/s down at 480 Hz, 5 m/s at 960 Hz, 5 m/s without continuous CD (record only); 3 runs |
| B1-B01, B1-B02, B1-B03 | Wall impact, friction study: wall friction 0.1 / 0.4 / 0.8, wall bounce 0.05, otherwise as B1-A |
| B1-A01, B1-A02, B1-A03 | Wall impact, restitution study: wall bounce 0 / 0.05 / 0.10, wall friction 0.40. Launched 1 mm above the floor at 1.2 m/s toward a wall 55 mm away; the top slides on its tip and hits at about 1 m/s. 480 Hz, 5 runs |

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

## B4: automation and regression

Against the M0.3-B B4 checklist: the runner loads every case, resets the
physics state, runs it, writes the CSVs, writes the summary and
`report.md`, and marks PASS / FAIL; the regression check adds
reproducibility across suite runs, not just across repeats inside one.

- A fresh run of the whole suite against the saved baseline: 319 metrics
  compared, 0 outside tolerance.
- Moving B0-01's centre of mass from 18 to 19 mm: caught (max tilt
  7.21° → 8.78°, status PASS → FAIL), exit code 1.
- Lowering B0-01's floor friction from 0.45 to 0.30 was not caught, and
  correctly so: the results did not change at all, because the tip grips
  the floor at any friction above about 0.01 (see B2, Precession).

## B1-A: wall impact

Results (5 runs each, 480 Hz):

| Case | Wall bounce | Measured restitution | Wall penetration | Energy rise |
|---|---|---|---|---|
| B1-A01 | 0 | 0.026 / 0.028 | 0.17 mm | 1.5e-5 |
| B1-A02 | 0.05 | 0.050 | 0.14 mm | 1.1e-5 |
| B1-A03 | 0.10 | 0.101 | 0.14 mm | 1.4e-5 |

- Restitution follows the set bounce. At bounce 0 some 0.026 remains:
  the impact also tilts the top, so the centre of mass moves a little
  differently from the contact point.
- The impact cuts the spin from 900 to about 590 RPM in one step. This
  is Coulomb friction at the rim: μ·J·r / I_y = 0.4 · 0.05 · 0.025 /
  1.56e-5 ≈ 32 rad/s, measured 31.9 rad/s.
- After the impact the top tilts to about 30°, the body reaches the floor
  at 0.17–0.19 s, and the spin falls below 60 RPM within 1 s. With bounce
  0.10 the rim touches the floor 9 times in 0.07 s (rim chatter); the
  whole top never leaves the floor (`air_episodes` 0).
- Contact normals line up with their surfaces exactly (|cos| = 1.000).

Slow secondary touches (the top drifting back to the wall at about
0.03 m/s and resting there for 0.2 s) are logged as
`wall_restitution_slow` and not judged: over such a contact the floor
friction at the tip changes the centre-of-mass velocity more than the
wall does.

## B1-B: wall friction

Results (5 runs each, 480 Hz, wall bounce 0.05):

| Case | Wall friction | Spin loss at impact | Coulomb prediction | 0.1 s later | Body on floor |
|---|---|---|---|---|---|
| B1-B01 | 0.1 | 8.39 rad/s | 8.38 (sliding) | 807 RPM, 10° tilt | 2.04 s |
| B1-B02 | 0.4 | 33.5 rad/s | 33.5 (sliding) | 567 RPM, 25° tilt | 0.19 s |
| B1-B03 | 0.8 | 61.9 rad/s | 62.9 (sticking) | 247 RPM, 30° tilt | 0.08 s |

- While the rim slides along the wall, the spin loss is μ·J·r / I_y and
  grows in proportion to the friction.
- At 0.8 the rim stops sliding during the impact: friction can at most
  bring the rim-to-wall slip to zero, F = m·v_rim / (1 + m·r² / I_y)
  ≈ 0.039 N·s, so the loss saturates. The same impulse throws the top
  sideways: 0.72 m/s after the impact, against 0.11 m/s at 0.1.
- Measured restitution 0.038 / 0.050 / 0.050.

## B2: launch RPM

Theory for this top (I_y = 1.5625e-5, I_x = 8.08e-6 kg·m² about the
centre of mass, centre of mass 18 mm above the tip bottom, l = 15.5 mm
above the centre of the round tip, which the floor pushes through): a
sleeping top needs ω² > 4·m·g·l·I / I_y², with I = I_x + m·l² about the
tip if the tip is held fixed (477 RPM) and I = I_x if it slides freely
(303 RPM).

| Case | RPM | Body on floor | Max tilt | Tilt, 5–25 s |
|---|---|---|---|---|
| B2-01 | 300 | 0.27 s | 30.5° | – |
| B2-02 | 450 | 1.21 s | 30.3° | – |
| B2-03 | 600 | 28.3 s | 30.4° | 6.6–25.6° |
| B2-04 | 900 | never (30 s) | 7.2° | 4.2–6.5° |
| B2-05 | 1500 | never | 4.4° | 3.7–4.2° |
| B2-06 | 3000 | never | 4.0° | 3.5–3.7° |

The top falls quickly at and below the threshold band, and holds its
tilt well above it, as theory expects. 600 RPM is above both thresholds
yet falls after 28 s: tip friction makes the tilt grow slowly (see
Precession), and the margin there is small.

B2-01 uses an energy-rise limit of 2e-4 instead of 1e-4. Its launch
energy is small (0.034 J), and the 3.7 µJ rise (m·g·7.5 µm) happens
after the fall, while tip and rim both rest on the floor: the tip's
penetration gets 20 µm shallower, and the penetration correction only
removes the deeper (rim) one. Weighting both depths by where the centre
of mass lies between them was tried and dropped: the correction jumps
whenever the tip touches down or lifts off, and the jumps read as energy
gains of about 5e-4 in nine cases.

### Precession

On a frictionless floor the centre of mass stays put and the steady
precession rate W solves I_x cos θ W² − I_y ω W + m g l = 0 with
l = 15.5 mm (the floor pushes through the centre of the round tip). The
measured rate (azimuth of the horizontal angular momentum, 2–12 s)
matches the slow root within 0.07–0.10 % (B2-P1…P3). The simple
m·g·l / (I_y·ω) with l = 18 mm is 13 % too high.

With tip friction (B2-03…06) the rate is about 0.88 of that, because the
tip no longer slides: it grips the floor and rolls in a small circle (the
centre of mass moves at a steady 0.011 m/s in B0-01). The frictionless
theory, which assumes the centre of mass stays put, does not apply to a
rolling tip. The friction coefficient itself barely matters here: B0-01
gives bit-identical results for every effective friction from 0.1 to
1.0, nearly the same down to 0.01, and the tip only starts to slide below
about 0.003. (An earlier version of this README blamed friction torque
from a sliding tip; the friction sweep shows the tip does not slide.)

## B3: centre-of-mass height

B3 uses the **parts mass model** (`mass_model = "parts"`): a 2 g tip
sphere, a 28 g body disc (R 25 mm, 8 mm thick) and a 20 g weight disc
(R 20 mm, 3 mm thick). The weight disc is placed where the centre of mass
comes out at `com_height_m`, and the inertia tensor about that centre of
mass is summed from the three parts with the parallel axis theorem, so
centre of mass and inertia always come from the same mass distribution.
The weight disc also collides. B0, B1 and B2 keep the default uniform
cylinder. 900 RPM, friction as B0-01.

| Case | Centre of mass | Weight disc at | l (to tip centre) | I_x about CoM | Fixed-tip threshold | 900 RPM / threshold | Max tilt | Body on floor |
|---|---|---|---|---|---|---|---|---|
| B3-01 | 12 mm | 4.55 mm | 9.5 mm | 8.84e-6 | 373 RPM | 2.41 | 4.5° | never |
| B3-02 | 15 mm | 12.05 mm | 12.5 mm | 7.28e-6 | 455 RPM | 1.98 | 6.2° | never |
| B3-07 | 16.2 mm (0.90 H0) | 15.05 mm | 13.7 mm | 7.04e-6 | 497 RPM | 1.81 | 7.8° | never |
| B3-06 | 17.1 mm (0.95 H0) | 17.3 mm | 14.6 mm | 6.99e-6 | 532 RPM | 1.69 | 9.6° | never |
| B3-03 | 18 mm (H0) | 19.55 mm | 15.5 mm | 7.07e-6 | 570 RPM | 1.58 | 12.6° | never |
| B3-04 | 21 mm | 27.05 mm | 18.5 mm | 8.21e-6 | 718 RPM | 1.25 | 30.4° | 25.0 s |
| B3-05 | 24 mm | 34.55 mm | 21.5 mm | 1.07e-5 | 894 RPM | 1.01 | 30.4° | 8.4 s |

I_y = 1.2755e-5 kg·m² in every case (the parts only move along the spin
axis). Threshold: ω² > 4·m·g·l·(I_x + m·l²) / I_y². The order of the
tilt growth follows the margin over the threshold exactly.

Compared with the uniform cylinder used before (I_y 1.563e-5), the 20 g
weight sits on a smaller radius, so I_y is 18 % lower, the threshold is
higher and the top is less stable at the same centre of mass: at 18 mm
the max tilt is 12.6° instead of 7.2°, at 24 mm it falls at 8.4 s
instead of 26.6 s. I_x is not monotonic in the centre of mass: it is
smallest around 17 mm, where the weight disc sits near the body disc.

Precession scales with l as theory says: B3-P1 (12 mm) 2.3509 rad/s
against 2.3505, B3-P2 (24 mm) 5.4225 against 5.4212 (errors 0.02 % and
0.02 %), so the summed tensor is the one the engine integrates.

The first B3 version moved only the centre of mass and kept the uniform
cylinder's moments (thresholds 296–701 RPM, max tilt 4.1°–30.4°); those
numbers did not describe any real mass distribution.

### Energy dip of a step without contact

In B3-01 (first version) the tip rose 0.1 µm above the floor at 12.89 s, so the next
step had no contact: a free-fall step of 42.5 µm. The engine's
semi-implicit Euler turns only half of the potential energy lost in such
a step into kinetic energy, so the total dips by ½·m·(g·Δt)² (Δt = 1/480 s) =
1.04e-5 J at 480 Hz, and it comes back when contact returns (the
corrected total is 0.0751248 J before and 0.0751247 J after). Measured
against the dip, the recovery read as a rise of 1.12e-4 of the launch
energy. The energy check now allows this one free-fall step on top of
`max_energy_rebound_ratio`; B0-01's real rise is 6.5e-8 J, so the
allowance hides none of the known effects.

### Penetration on hard landings

In B1-B03 the top is knocked over and the rim hits the floor at
0.53 m/s. It is 0.02 mm above the floor at one step and 1.10 mm below it
at the next, with no contact in between: collision is checked once per
step, so a part can sink about one step of travel (v · h) before the
first contact exists.

| Rate | Impact speed | One step of travel | Deepest penetration |
|---|---|---|---|
| 480 Hz | 0.53 m/s | 1.11 mm | 1.10 mm |
| 960 Hz | 0.58 m/s | 0.61 mm | 0.56 mm |

The next step pushes it back out. Continuous collision detection in
Godot covers straight-line motion only; this is the body rotating over.
The penetration check therefore allows one step of travel at the
fastest impact speed on top of `max_penetration_m`, so it still catches
a body that sinks or passes through.

### Repeatability

Two framework faults showed up here and are fixed:

- **Old physics rate at launch.** A new `physics_ticks_per_second` takes
  effect at the next frame, and one frame can hold many steps. The 3-step
  hold could end inside the old-rate frame, so the first run after the
  960 Hz case launched into a 1/960 s step. The hold now counts only
  steps whose `delta` matches the case's rate. (This was also the real
  cause of the B0-02 failure blamed on `state.step` earlier: the engine
  really did run the old step.) The gyroscopic integration uses
  `1 / Engine.physics_ticks_per_second`, which now always matches.
- **Contacts kept between runs.** B1 launches 1 mm above the floor,
  inside `contact_max_separation`. Between runs the top now waits at
  `PhysicsStateReset.PARK` (2 m up) so every contact pair is dropped.

What remains is engine-level: each B1 case splits into two outcomes,
bit-identical within each, differing by at most 0.56 RPM and 0.06° from
the moment body–floor, body–wall and tip–floor contacts first coexist.
This points to the order the engine solves simultaneous contacts in,
not to random noise. It stays inside the 1 RPM repeat limit.

## B1-C: curved arena edge

The edge is a quarter circle, R 30 mm, rising from the floor at
x = 60 mm to a vertical face at x = 90 mm, built from 24 flat facets
(`edge_segments`). Each facet is a BoxShape3D 20 mm deep behind the
surface (`edge_build = "boxes"`); behind a concave edge the boxes spread
apart, so their depth never reaches into the arena. Friction 0.4,
bounce 0.05, 480 Hz, 900 RPM, launched 1 mm above the floor toward it.
Normals and depths are checked against the analytic circle, not the
facets (a facet's normal is at most 1.9° off the circle's).

| Case | Launch | Edge impact speed | Edge penetration | CoM rise | Energy rise | Worst normal |cos| | Repeat spread |
|---|---|---|---|---|---|---|---|
| B1-C01 | 1.0 m/s | 0.53 m/s | 0.78 mm | 0.2 mm | 3.8e-5 | 0.70 | 0.03 RPM |
| B1-C02 | 1.5 m/s | 1.00 m/s | 1.11 mm | 7.6 mm | 2.0e-5 | 0.56 | 125 RPM |
| B1-C03 | 2.5 m/s | 2.39 m/s | 1.23 mm | 5.6 mm | 3.1e-5 | 0.52 | 62 RPM |

Energy, penetration and the rise up the edge (at most v²/2g) are
physical. What is not:

- **Contact normals near facet joints.** Every contact that begins on a
  facet's face has the right normal (|cos| ≥ 0.999). The bad ones are of
  the form (−cos α, sin α, 0), α the top's tilt: the radial normal of
  the top's cylinder side, chosen by the engine's SAT test where the rim
  meets a box corner at a facet joint. At 2.4 m/s the top's own cap
  normal is chosen once (|cos| 0.52).
- **Repeatability.** Runs of the same case part after such a contact,
  by up to 125 RPM, and the spread changes from one process run to the
  next.

What was tried and dropped:

| Edge / top shape | Worst normal |cos| | Energy rise | Note |
|---|---|---|---|
| ConcavePolygonShape3D, one triangle strip | 0.003 | 6.0e-3 | normals along the edge's length; the top went 348 mm "into" the edge |
| ConcavePolygonShape3D, 1 cm triangles | 0.002 | 9.0e-3 | no better |
| Boxes 5 mm deep, 48 facets | 0.22 | 4.1e-4 | SAT picks box edge × top axis |
| **Boxes 20 mm deep, 24 facets (kept)** | 0.52 | 3.8e-5 | wrong normals only at facet joints |
| Same, top body as a 32-sided convex hull | 0.01 | 3.7e-3 | worse |

So B1-C checks energy and penetration and records normal alignment and
repeat spread without judging them. A curved arena in GodotPhysics3D
needs another contact model: Jolt (Godot 4.4+), or an analytic contact
for the edge (the circle is known exactly, so normal and depth can be
computed instead of found by SAT). This is open for M1.

## B1-D / B1-E: high-speed impacts

Collision is checked once per step, so a part can travel up to one step
(v · h) into a surface before the first contact exists.

**Wall impacts (B1-D)**, launched 1 mm above the floor toward the wall:

| Case | Wall impact speed | Rate | Continuous CD | Wall penetration | / one step of travel |
|---|---|---|---|---|---|
| B1-D01 | 1.87 m/s | 480 Hz | on | 2.16 mm | 0.55 |
| B1-D02 | 2.94 m/s | 480 Hz | on | 1.07 mm | 0.17 |
| B1-D03 | 5.00 m/s | 480 Hz | on | 7.50 mm | 0.72 |
| B1-D04 | 5.00 m/s | 960 Hz | on | 2.29 mm | 0.44 |
| B1-D05 | 5.00 m/s | 480 Hz | off | 7.50 mm | 0.72 |

Penetration depends on where in a step the impact falls, so it is not
monotonic in speed, but it never passes one step of travel. Continuous
CD does nothing here: B1-D05 is bit-identical to B1-D03. Only a higher
rate helps (960 Hz: 2.3 mm). All contacts keep the wall normal, and the
energy check passes.

**Hard landings (B1-E)**, tilted 30° so tip and rim start about 5.6 mm
above the floor, falling straight down:

| Case | Launch | Rate | Continuous CD | Speed at first contact | Penetration |
|---|---|---|---|---|---|
| B1-E01 | 2 m/s | 480 Hz | on | 0.74 m/s | 0.22 mm |
| B1-E02 | 3 m/s | 480 Hz | on | 2.76 m/s | 0.22 mm |
| B1-E03 | 5 m/s | 480 Hz | on | 2.76 m/s | 0.22 mm |
| B1-E04 | 5 m/s | 960 Hz | on | 0.49 m/s | 0.20 mm |
| B1-E05 | 5 m/s | 480 Hz | off | 5.04 m/s | 13.7 mm |

Continuous CD stops the landing, but by **cutting the velocity**, not by
a collision: in B1-E03 the vertical speed drops from 5 m/s to 2.74 m/s
in the step before contact, exactly the speed that covers the 5.7 mm gap
in one step, and the kinetic energy above that is dropped. That is why
3 and 5 m/s give identical results. Without it (B1-E05, record only) the
tip sinks 13.7 mm, 1.3 steps of travel, and the energy check fails
(3.9e-4).

For M1: at combat speeds, penetration of a few mm is normal at 480 Hz,
continuous CD does not help wall impacts, and where it acts on landings
it removes impact energy before the contact, so restitution measured on
such impacts would be too low.

## M1.0 changes (engine comparison)

Results and the comparison with Jolt: `../docs/M1.0_RESULTS.md`.

- **Choosing the engine.** The physics engine is fixed at start-up. Copy
  `jolt_override.cfg` to `override.cfg` (Godot 4.4 or later) to run on
  Jolt; delete it to go back to GodotPhysics3D. `override.cfg` is git
  ignored. `run_info.csv` records the engine and the Jolt settings.
- **Only real contacts count.** A contact counts if it is at most
  `contact_touch_tolerance_m` (0.1 mm) apart or carries solver impulse.
  Jolt also reports speculative contacts, several mm apart, so the solver
  can stop a fast body early; those without impulse are left out and
  counted in `speculative_steps`. GodotPhysics3D reports none.
- **Curved edge lead-in.** The edge profile now starts 100 mm before
  `edge_x_m`, 3 mm under the floor, and rises to the floor at `edge_x_m`
  (1.7°). A box corner at floor level is hit by a part sliding over the
  seam (a ghost collision on Jolt); the real arena has no such corner.
- **`regression_metrics = false`** limits the regression check to
  PASS/FAIL. The B1-C cases use it, because on GodotPhysics3D their
  metrics differ from one process to the next.
- **Analytic curved edge (M1.0-5).** With `edge_build = "analytic"` the
  edge has no collision shapes; `DiagnosticTop._solve_edge` finds each
  part's deepest point from the arc's equation and solves normal and
  Coulomb friction impulses there (sequential impulses, speculative
  approach limit, restitution only when touching). The engine solves the
  floor after this callback, so a top leaning on the edge can still be
  driven in; depth beyond 0.2 mm is removed by moving the top along the
  normal, recorded as `max_edge_shift_mm`. B1-F01..03 repeat B1-C01..03
  with it and pass on both engines (normal |cos| 1.000, repeat spread 0).

## M1.0-6 (engine choice and baselines)

Chosen: Jolt (Godot 4.8) with the analytic arena edge, at 960 Hz. Details
and data: `../docs/M1.0_RESULTS.md`, section 8.

- **`spin_arena/physics_hz_scale`** (project setting, default 1) multiplies
  every case's `physics_hz`. `jolt_override.cfg` sets 2: Jolt's tilt at
  480 Hz is 2.3 deg off the converged value, while 960, 1920 and 3840 Hz
  agree within 0.1 deg. Case files stay shared between engines.
- **Baselines per engine**: `test_summary_baseline.csv` (GodotPhysics3D,
  480 Hz) and `test_summary_baseline_jolt.csv` (Jolt, 960 Hz), chosen by
  the running engine.
- **Precession reference**: `PrecessionReference` integrates the exact
  equations of a top dropped on a frictionless floor (the landing starts a
  nutation, so the steady-precession root used before does not apply). The
  rate is the least-squares slope of the azimuth, in the collector and the
  reference alike. Both engines damp nutation numerically and read 0.5 to
  3 % low, more at higher spin; the limit is 2.5 %.
- **Energy rise** counts only if both the raw and the penetration-corrected
  energy rise; **restitution** is judged on each run's first wall impact.

## M1.1 (round arena, analytic contact)

Details and data: `../docs/M1.1_RESULTS.md`.

- **`ArenaProfile`** (`scripts/physics/arena_profile.gd`): a bowl given by
  a profile revolved about the y axis, floor (flat or a spherical dish of
  `arena_dish_radius_m`), a fillet of `arena_fillet_m` and a vertical wall
  at `arena_radius_m`. With `arena_enabled` (and `floor_enabled` off) every
  contact with the arena is computed from it in `DiagnosticTop._solve_edge`.
  Contacts are tagged `floor` (floor piece: floor friction and bounce) or
  `edge` (fillet and wall: edge friction and bounce).
- **Contact solver fixes** (also used by the straight analytic edge):
  targets include this step's gravity, which the engine adds after the
  callback; contact velocities use the angular velocity the engine turns
  the top with (`_step_omega`), not the instantaneous one; any gap above
  1 um may close in one step and no more. The arena projects out depth
  beyond 1 um (`ARENA_SLOP`), the straight edge beyond 0.2 mm.
- **`launch_offset_m`** (x, z) starts the top off the centre, on the floor.
- **`max_period_error_ratio`**: in a frictionless dish the oscillation
  period (from turning points of the horizontal velocity along the
  offset) is checked against 2 pi sqrt((R_dish - tip radius) / g), the
  fast-spin limit.
- Cases `A1-01` to `A1-08`.

## M1.2 (two tops, free motion)

Details and data: `../docs/M1.2_RESULTS.md`.

- A second top (`DiagnosticTop2`) is parked apart and launched when a case
  sets `top2_enabled`, from the `top2_*` launch fields (`top2_launch_rpm`
  is signed). Both tops share `PhysicsStateReset.configure_top`.
- The second top's runs are judged against a copy of the case with its
  own launch (`PhysicsStateReset.second_top_case`) and reported as
  `<id>-T2`, in the summary and the per-run folders.
- Two-top checks: `forbid_top_contact`; `max_symmetry_rpm_diff` and
  `max_symmetry_tilt_diff_deg` (the second top as the first one's image,
  step by step); `independent_of_test_id` with `max_independence_diff`
  (the first top against the same top alone).
- Cases `A2-00` to `A2-04`.

## M1.3 (two tops, collisions)

Details and data: `../docs/M1.3_RESULTS.md`.

- `top_contact = "analytic"` replaces the engine's contact between the two
  tops with `TopContact` (`scripts/physics/top_contact.gd`): each top is a
  rounded disc (the body, and the weight disc in the parts model) plus the
  tip sphere; the closest points of each pair of parts come from projections
  updated for both parts together; normal and Coulomb friction impulses of
  both tops are solved together (`top_top_friction`, `top_top_bounce`).
- With a pair, the first top callback of a physics step runs the step for
  both tops (`prepare_step`, the pair, `finish_step`); the other top's
  callback then does nothing. The pair is always solved in the order
  (top, top2).
- System checks over both tops, step by step: `max_system_momentum_drift`,
  `max_system_angular_drift` (about the origin, orbital plus own angular
  momentum), `max_system_energy_rise` (counts only when both the raw and
  the penetration-corrected totals rise); `expected_top_restitution`
  (head-on cases) and `expected_final_rpm`.
- Cases `A3-01` to `A3-07`.