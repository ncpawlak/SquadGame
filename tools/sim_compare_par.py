#!/usr/bin/env python3
"""Runs tools/sim_separation_compare.gd across several Godot processes (a few shards per config, all configs at once) and
merges the result into the usual comparison tables. About 5 to 8 times faster than the serial run on a many-core machine:
separate processes do not contend on the engine's refcounts the way worker threads in one process do, and every match is
independent and seeded.

    python tools/sim_compare_par.py [--matches 400] [--seed 31337] [--shards 4] [--full] [--hold 20:26:32] [--no-cache]

The legacy results are cached in .godot/compare_cache, keyed by matches, seed, shard count and a hash of
tests/engine_golden_legacy.txt (the legacy engine path is pinned by that golden, so a stale cache cannot survive a change
to it); pass --no-cache to recompute. GODOT=<path to Godot console executable> overrides the executable search.
"""
import argparse
import glob
import hashlib
import os
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def find_godot() -> str:
    if os.environ.get("GODOT"):
        return os.environ["GODOT"]
    for pat in [os.path.expandvars(r"%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine*\Godot*_console.exe"),
                "/usr/bin/godot", "/usr/local/bin/godot"]:
        hits = glob.glob(pat)
        if hits:
            return hits[0]
    return shutil.which("godot") or "godot"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--matches", type=int, default=400)
    ap.add_argument("--seed", type=int, default=31337)
    ap.add_argument("--shards", type=int, default=4, help="processes per config")
    ap.add_argument("--full", action="store_true", help="also movement and fightoff configs")
    ap.add_argument("--hold", default="", help="front:flex:center hold distances")
    ap.add_argument("--no-cache", action="store_true")
    a = ap.parse_args()
    godot = find_godot()
    cfgs = ["legacy", "movement", "fightoff", "phase1", "phase2", "phase3", "cover", "zones", "all"] if a.full else ["legacy", "phase3", "cover", "zones", "all"]
    golden = open(os.path.join(ROOT, "tests", "engine_golden_legacy.txt"), "rb").read()
    key = "%d_%d_%d_%s" % (a.matches, a.seed, a.shards, hashlib.sha256(golden).hexdigest()[:12])
    cache = os.path.join(ROOT, ".godot", "compare_cache", key)
    out = tempfile.mkdtemp(prefix="compare_")
    t0 = time.time()
    procs = []
    env_base = dict(os.environ, MATCHES=str(a.matches), SEED=str(a.seed))
    if a.hold:
        env_base["HOLD"] = a.hold
    for cfg in cfgs:
        cached = glob.glob(os.path.join(cache, "legacy_*.json")) if cfg == "legacy" and not a.no_cache else []
        if len(cached) == a.shards:
            for f in cached:
                shutil.copy(f, out)
            print("legacy: cached results used (%s)" % key)
            continue
        for i in range(a.shards):
            env = dict(env_base, SHARD="%d/%d" % (i, a.shards), CFG=cfg, OUT=os.path.join(out, "%s_%d.json" % (cfg, i)))
            procs.append(subprocess.Popen([godot, "--headless", "--path", ROOT, "--script", "res://tools/sim_separation_compare.gd"],
                                          env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
    for p in procs:
        p.wait()
    missing = [c for c in cfgs for i in range(a.shards) if not os.path.exists(os.path.join(out, "%s_%d.json" % (c, i)))]
    if missing:
        print("shards failed:", missing[:6])
        return 1
    if not a.no_cache and not os.path.isdir(cache):
        os.makedirs(cache, exist_ok=True)
        for f in glob.glob(os.path.join(out, "legacy_*.json")):
            shutil.copy(f, cache)
    print("sims done in %.0f s; merging" % (time.time() - t0))
    env = dict(env_base, MERGE=out)
    if a.full:
        env["FULL"] = "1"
    r = subprocess.run([godot, "--headless", "--path", ROOT, "--script", "res://tools/sim_separation_compare.gd"], env=env,
                       capture_output=True, text=True)
    for line in r.stdout.splitlines():
        if line.startswith(("==", "kills", "accuracy", "rounds", "match", "hill", "TDM", "KOTH", "share", "home", "favourite", "game length")):
            print(line)
    shutil.rmtree(out, ignore_errors=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
