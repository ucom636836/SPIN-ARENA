# SPIN ARENA M0.3-A Diagnostics

Godot 4.3 physics diagnostics for a single spinning top on a flat floor.
Records every 120 Hz physics step to CSV, with spin/precession split,
angular momentum, energy terms and classified contacts.

## Run

Open `project.godot` in Godot 4.3+, press F5, then **Launch**. When the top
stops (RPM < 60 after 1 s), an anomaly is detected, or 120 s pass, the logs
are written to `user://`:

- `m03a_steps.csv`: one row per physics step
- `m03a_events.csv`: contact begin/end, rim crossing, tensor mismatch, anomaly

## Fixed test conditions

| Parameter | Value |
|---|---|
| Launch RPM | 900 |
| Launch tilt | 4° |
| Physics rate | 120 Hz |
| Mass | 50 g |
| Tip radius | 2.5 mm |
| Residual contact torque | 0 |

## Changes from the M0.3-A draft

- **Standby freeze**: Reset freezes the top at the start pose
  (`FREEZE_MODE_STATIC`), so it cannot fall before launch.
- **Inertia tensor check**: principal moments are checked to be positive,
  finite and physically consistent; the world tensor is built as
  `R · diag(I) · Rᵀ` instead of inverting the engine's tensor, and the
  engine's inverse tensor is cross-checked every step (`tensor_mismatch`).
- **Contact classification**: contacts are split into tip and body by the
  engine's contact shape index (`tip_contacts`, `body_contacts`, and
  `tip_contact_*` / `body_contact_*` events).
- Gravity for potential energy is read from the project settings.
- Floor collision is a 0.2 m slab (top at y = 0), as validated in M0.2.
- `save_logs()` loop fixed (the draft had a broken `for` line).
