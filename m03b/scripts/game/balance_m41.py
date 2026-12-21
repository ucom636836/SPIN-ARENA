"""Run symmetric launch fixtures in both seat orders on an imported Jolt project."""
import argparse
import itertools
import json
import re
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("--godot", default="godot")
parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[2])
parser.add_argument("--jobs", type=int, default=1)
args = parser.parse_args()
types = ("standard", "low", "high", "stamina")
fixtures = [(0, 2, 600), (8, 1.5, 1200), (5, 1.1, 1600), (12, 1.8, 1400)]


def match(case):
    a, b, (angle, speed, rpm) = case
    cmd = [args.godot, "--headless", "--path", str(args.project), "--fixed-fps", "60",
           "res://scenes/game/battle.tscn", "--", "autoplay", "benchmark", "seed=7",
           f"player={180+angle},{speed},{rpm}", f"cpu={angle},{speed},{rpm}",
           f"player_top={a}", f"cpu_top={b}", "native_contact=on"]
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       encoding="utf-8", errors="replace", timeout=600)
    lines = p.stdout.splitlines()
    result = re.search(r"^battle .*? hits=(\d+) -> (top 1 wins|top 2 wins|draw) (.*)$",
                       p.stdout, re.M)
    info = [json.loads(s[6:]) for s in lines if s.startswith("BENCH ")]
    if (p.returncode or "ERROR:" in p.stdout or not result or "finite=true" not in p.stdout
            or len(info) != 1 or info[0]["hz"] != 960 or info[0]["engine"] != "Jolt Physics"):
        raise RuntimeError(p.stdout)
    print(a, b, angle, speed, rpm, *result.groups(), flush=True)
    return a, b, result[2]


with ThreadPoolExecutor(max_workers=args.jobs) as pool:
    rows = list(pool.map(match, itertools.product(types, types, fixtures)))
for a, b in itertools.combinations(types, 2):
    pair = [(x, y, w) for x, y, w in rows if {x, y} == {a, b}]
    wins = sum(w == ("top 1 wins" if x == a else "top 2 wins") for x, y, w in pair)
    draws = sum(w == "draw" for _, _, w in pair)
    print("W/L/D", a, b, wins, len(pair)-wins-draws, draws)
