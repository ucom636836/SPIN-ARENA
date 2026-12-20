"""Run from any directory with Python 3.9+ and a Godot 4.4+ console binary.

python native/verify_m32.py /path/to/godot
Uses disposable project copies. Does not update the tracked baselines.
"""
import csv
import itertools
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[1] / "m03b"
GODOT = shutil.which(sys.argv[1] if len(sys.argv) > 1 else "godot")
if not GODOT:
    raise SystemExit("Godot executable not found")


def run(project, *args, suite=False):
    result = subprocess.run(
        [GODOT, "--headless", "--path", str(project), *args],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8",
        errors="replace", timeout=3600,
    )
    log = result.stdout
    # A case can be a known FAIL in the checked-in physics baseline.
    if ("ERROR:" in log or result.returncode not in ((0, 1) if suite else (0,))
            or (suite and not any(s.startswith("Regressions: ") for s in log.splitlines()))):
        raise RuntimeError(f"{args}\n{log[-3000:]}")
    return log.splitlines()


def launches():
    for seed in range(1, 41):
        yield [f"seed={seed}"]
    for angle, speed, rpm, cpu in itertools.product(
        (0, 150, 180, 210), (0.3, 1.15, 2), (600, 1800, 3000),
        ("0,0.6,1000", "20,1.6,2600"),
    ):
        yield [f"player={angle},{speed},{rpm}", f"cpu={cpu}"]


def verify(folder):
    project = folder / "m03b"
    shutil.copytree(SOURCE, project, ignore=shutil.ignore_patterns(".godot", "override.cfg"))
    run(project, "--editor", "--quit")
    issues = []
    for engine in ("GodotPhysics3D", "Jolt"):
        if engine == "Jolt":
            shutil.copyfile(project / "jolt_override.cfg", project / "override.cfg")
        summaries = []
        for mode in ("off", "on"):
            out = folder / (engine + mode)
            run(project, "--fixed-fps", "60", "--", f"native_contact={mode}",
                f"out={out.as_posix()}", suite=True)
            info = (out / "run_info.csv").read_text(encoding="utf-8")
            expected = "Jolt Physics" if engine == "Jolt" else engine
            if f"physics/3d/physics_engine,{expected}" not in info.splitlines():
                raise RuntimeError(f"Wrong engine for {engine}")
            comparisons = (out / "regression.csv").read_text(encoding="utf-8").splitlines()
            if len(comparisons) != 1123:
                raise RuntimeError(f"Unexpected comparison count: {len(comparisons)-1}")
            failures = [r for r in csv.DictReader(comparisons) if r["result"] == "REGRESSION"]
            for row in failures:
                issues.append(f"{engine} {mode}: {row}")
            summaries.append({r["test_id"]: r for r in csv.DictReader(
                (out / "test_summary.csv").read_text(encoding="utf-8").splitlines())})
            print(engine, mode, len(failures), "regressions", flush=True)
        if summaries[0] != summaries[1]:
            for case in sorted(set(summaries[0]) | set(summaries[1])):
                if summaries[0].get(case) != summaries[1].get(case):
                    issues.append(f"{engine} summary mismatch: {case}")
    (project / "override.cfg").unlink()
    for i, launch in enumerate(launches(), 1):
        pair = []
        for mode in ("off", "on"):
            log = run(project, "--fixed-fps", "60", "res://scenes/game/battle.tscn",
                      "--", "autoplay", f"native_contact={mode}", *launch)
            rows = [s for s in log if s.startswith(("battle seed=", "check seed="))]
            if len(rows) != 2 or "finite=true" not in rows[1]:
                raise RuntimeError(f"Invalid battle {launch}: {log[-10:]}")
            pair.append(rows)
        if pair[0] != pair[1]:
            issues.append(f"{launch}: {pair}")
        print(f"{i}/112", *launch, flush=True)
    if issues:
        raise SystemExit("\n".join(issues))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        verify(Path(tmp))
