"""Run paired M3.4 benchmarks with an imported m03b project and Jolt override."""
import argparse
import json
import statistics
import subprocess
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("--godot", default="godot")
parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1] / "m03b")
parser.add_argument("--mode", choices=["window", "headless", "both"], default="both")
parser.add_argument("--repeat", type=int, default=3)
args = parser.parse_args()
if args.repeat < 1:
    parser.error("--repeat must be positive")


def measure(mode, seed, native):
    flags = ["--headless"] if mode == "headless" else [
        "--windowed", "--resolution", "960x540", "--disable-vsync", "--audio-driver", "Dummy"]
    cmd = [args.godot, "--path", str(args.project), "--fixed-fps", "60", *flags,
           "res://scenes/game/battle.tscn", "--", "autoplay", "benchmark",
           f"seed={seed}", f"native_contact={native}"]
    proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          encoding="utf-8", errors="replace", timeout=300)
    lines = proc.stdout.splitlines()
    metrics = [json.loads(s[6:]) for s in lines if s.startswith("BENCH ")]
    outcome = [s for s in lines if s.startswith(("battle seed=", "check seed="))]
    if (proc.returncode or "ERROR:" in proc.stdout or len(metrics) != 1 or
            len(outcome) != 2 or "finite=true" not in outcome[1]):
        raise RuntimeError(proc.stdout[-3000:])
    m = metrics[0]
    if (m["engine"] != "Jolt Physics" or m["hz"] != 960 or m["seed"] != seed
            or not m["frames"] or (m["display"] == "headless") != (mode == "headless")):
        raise RuntimeError(m)
    m["native"] = native
    m["us_per_step"] = m["elapsed_us"] / m["steps"]
    print("RUN", json.dumps(m), flush=True)
    return m, outcome


modes = ["headless", "window"] if args.mode == "both" else [args.mode]
for seed in (7, 4):
    expected = None
    for mode in modes:
        groups = {"off": [], "on": []}
        for trial in range(args.repeat):
            for native in (("off", "on") if trial % 2 == 0 else ("on", "off")):
                row, outcome = measure(mode, seed, native)
                if expected is None:
                    expected = outcome
                    print(*expected, sep="\n", flush=True)
                if expected != outcome:
                    raise RuntimeError(f"Outcome changed: {expected} vs {outcome}")
                groups[native].append(row)
        for native, rows in groups.items():
            step = statistics.median(r["us_per_step"] for r in rows)
            p95 = statistics.median(r["p95_us"] for r in rows) / 1000
            worst = max(r["max_us"] for r in rows) / 1000
            late = sum(r["over_60hz"] for r in rows) / sum(r["frames"] for r in rows)
            print(f"SUMMARY {seed} {mode} {native} {step:.2f} {p95:.3f} {worst:.3f} {late:.2%}", flush=True)
