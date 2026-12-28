# SPDX-License-Identifier: GPL-3.0-or-later
"""Single solidified model verification gate for PhysicalAirCombat.

Runs in order:
  1. TypeScript typecheck (npm run check)
  2. Offline TS modeler bake (tools/bake.mjs)
  3. Embree AO / LOD / cutaway bake (tools/skin.py --rays 96)
  4. Native Godot PackedScene compile (res://bake.gd)
  5. Full actuator sweep + clean/land/maneuver/cutaway screenshots (tests/movement.gd)
  6. Moving-mesh crossing sweep (tools/clearance.py)
  7. Clean-cruise shell / bay-leak / retracted-door audit (tools/shell_audit.py --strict)

Any failure stops the gate with non-zero exit status so nacelle splits,
floating doors, or protruding retracted wheels cannot escape into a build.
"""
import argparse
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT / "local/toolchains/godot/Godot_v4.8-stable_win64_console.exe"
PY = ROOT / "local/py/Scripts/python.exe"


def run(cmd, env=None):
    print("==>", " ".join(str(c) for c in cmd), flush=True)
    res = subprocess.run([str(c) for c in cmd], cwd=ROOT, env=env)
    if res.returncode != 0:
        sys.exit(res.returncode)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("models", nargs="*", default=["MiG-29A", "F-20", "F-5A", "J-7G", "F-15C", "J-12", "B737-800", "J-10A", "Trident-1E", "J-8I", "Tu-154", "A340-313", "F-CK-1A"])
    p.add_argument("--rays", type=int, default=96)
    p.add_argument("--skip-build", action="store_true", help="skip bake/skin/godot compile")
    p.add_argument("--allow-audit-warn", action="store_true")
    args = p.parse_args()

    env = os.environ.copy()
    env["JSBSIM_DEBUG"] = "0"
    home = ROOT / "local/godot-home"
    home.mkdir(parents=True, exist_ok=True)
    env["APPDATA"] = str(home)

    bake_keys = list(args.models)
    if "F-15C" in args.models:bake_keys.append("store-7")
    for m in args.models:
        if (ROOT / "tools/modeler/cockpit.ts").exists() and m in ("MiG-29A", "F-20", "J-7G","F-15C","J-10A","F-CK-1A","J-8I"):
            if f"{m}.pit" not in bake_keys:
                bake_keys.append(f"{m}.pit")

    if not args.skip_build:
        run(["npm.cmd" if os.name == "nt" else "npm", "run", "check"], env)
        run(["node", "tools/bake.mjs", *bake_keys], env)
        run([PY, "-B", "tools/skin.py", "--rays", str(args.rays), *bake_keys], env)
        run([GODOT, "--headless", "--path", "native", "-s", "res://bake.gd", "--", *bake_keys], env)

    run([GODOT, "--path", "native", "--audio-driver", "Dummy", "-s", "res://tests/movement.gd", "--", *args.models], env)
    run([PY, "-B", "tools/model_guard.py", *args.models], env)
    run([PY, "-B", "tools/clearance.py", *args.models], env)
    audit_cmd = [PY, "-B", "tools/shell_audit.py", *args.models]
    if not args.allow_audit_warn:
        audit_cmd.append("--strict")
    run(audit_cmd, env)
    print("Review complete (shell findings not gated)" if args.allow_audit_warn else "Checks passed", args.models, flush=True)


if __name__ == "__main__":
    main()
