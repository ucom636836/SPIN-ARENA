"""Compare all sixteen M4.0 pairings in an imported Jolt build with SpinNative."""
import argparse
import itertools
import subprocess
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("--godot", default="godot")
parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[2])
args = parser.parse_args()
heights = {"standard": "18.00", "low": "14.18", "high": "20.58", "stamina": "18.00"}


def run(player, cpu, native):
    cmd = [args.godot, "--headless", "--path", str(args.project), "--fixed-fps", "60",
           "res://scenes/game/battle.tscn", "--", "autoplay", "seed=7",
           "player=180,2,600", "cpu=0,2,600", f"native_contact={native}",
           f"player_top={player}", f"cpu_top={cpu}"]
    proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          encoding="utf-8", errors="replace", timeout=180)
    lines = proc.stdout.splitlines()
    result = [s for s in lines if s.startswith(("battle seed=", "check seed="))]
    if (proc.returncode or "ERROR:" in proc.stdout or len(result) != 2
            or "finite=true" not in result[1]):
        raise RuntimeError(proc.stdout)
    if (player, cpu) != ("standard", "standard"):
        expected = f"tops player={player} cpu={cpu} com_mm={heights[player]},{heights[cpu]}"
        if expected not in lines:
            raise RuntimeError(proc.stdout)
    return result


for a, b in itertools.product(heights, repeat=2):
    reference = run(a, b, "off")
    actual = run(a, b, "on")
    if reference != actual:
        raise RuntimeError((a, b, reference, actual))
    print(a, b, actual[0], flush=True)
