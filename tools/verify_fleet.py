# SPDX-License-Identifier: GPL-3.0-or-later
"""Single solidified model verification gate for PhysicalAirCombat.

Runs in order:
  1. TypeScript typecheck (npm run check)
  2. Offline TS modeler bake (tools/bake.mjs)
  3. Embree AO / LOD / cutaway bake (tools/skin.py --rays 96)
  4. Native Godot PackedScene compile (res://bake.gd)
  5. Headless dense gear/hood cycles, loaded steering and landing + mesh intersections
  6. Full actuator sweep + clean/land/maneuver/cutaway screenshots (tests/movement.gd)
  7. Moving-mesh crossing sweep (tools/clearance.py)
  8. Clean-cruise shell / bay-leak / retracted-door audit (tools/shell_audit.py --strict)

--mechanisms-only stops after step 5. A failed mechanism does not suppress
the other aircraft reports or the visual checks. The gate still exits nonzero.
"""
import argparse
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT / "local/toolchains/godot/Godot_v4.8-stable_win64_console.exe"
PY = ROOT / "local/py/Scripts/python.exe"
if not PY.is_file():
    PY = Path(sys.executable)
FLEET = ["MiG-29A", "F-20", "F-5A", "J-7G", "F-15C", "J-12", "B737-800",
         "J-10A", "Trident-1E", "J-8I", "Tu-154", "A340-313", "F-CK-1A", "H-6N", "B-52H","An-22","Lightning-F6","Mirage-2000-5","Su-15TM"]


def run(cmd, env=None, stop=True):
    print("==>", " ".join(str(c) for c in cmd), flush=True)
    res = subprocess.run([str(c) for c in cmd], cwd=ROOT, env=env)
    if stop and res.returncode:
        sys.exit(res.returncode)
    return res.returncode


def mechanisms(models, godot, env):
    failed = []
    for model in models:
        sample = [godot, "--headless", "--audio-driver", "Dummy", "--path", "native", "-s",
                  "res://tests/gear_sweep.gd", "--", "--articulation", model]
        check = [PY, "-B", "tools/crossing.py", model, "articulation"]
        if run(sample, env, stop=False) or run(check, env, stop=False):
            failed.append(model)
    if failed:
        print("Mechanism review required:", ", ".join(failed), file=sys.stderr, flush=True)
    return failed


def main():
    p = argparse.ArgumentParser()
    p.add_argument("models", nargs="*", default=FLEET)
    p.add_argument("--godot", default=os.getenv("GODOT", GODOT), help="Godot executable")
    p.add_argument("--mechanisms-only", action="store_true", help="headless clearance gate, no screenshots")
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
        if (ROOT / "tools/modeler/cockpit.ts").exists() and m in ("MiG-29A", "F-20", "J-7G","F-15C","J-10A","F-CK-1A","J-8I","H-6N","J-12","B737-800","B-52H","Mirage-2000-5","Su-15TM","Lightning-F6"):
            if f"{m}.pit" not in bake_keys:
                bake_keys.append(f"{m}.pit")

    if not args.skip_build:
        run(["npm.cmd" if os.name == "nt" else "npm", "run", "check"], env)
        run(["node", "tools/bake.mjs", *bake_keys], env)
        run([PY, "-B", "tools/skin.py", "--rays", str(args.rays), *bake_keys], env)
        run([args.godot, "--headless", "--path", "native", "-s", "res://bake.gd", "--", *bake_keys], env)

    failed = mechanisms(args.models, args.godot, env)
    if args.mechanisms_only:
        return int(bool(failed))

    run([args.godot, "--path", "native", "--audio-driver", "Dummy", "-s", "res://tests/movement.gd", "--", *args.models], env)
    run([PY, "-B", "tools/model_guard.py", *args.models], env)
    run([PY, "-B", "tools/clearance.py", *args.models], env)
    audit_cmd = [PY, "-B", "tools/shell_audit.py", *args.models]
    if not args.allow_audit_warn:
        audit_cmd.append("--strict")
    run(audit_cmd, env)
    if failed:
        return 1
    print("Review complete (shell findings not gated)" if args.allow_audit_warn else "Checks passed", args.models, flush=True)


if __name__ == "__main__":
    sys.exit(main())
