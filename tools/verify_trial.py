# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify a Godot project or a staged desktop build with an isolated profile."""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from time import monotonic

if __package__:
    from .store_geometry import stores
else:
    from store_geometry import stores

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_WINDOWS = ROOT / "local/toolchains/godot/Godot_v4.8-stable_win64_console.exe"
ERROR = re.compile(r"^(?:SCRIPT ERROR|SHADER ERROR|ERROR|WARNING|FATAL):", re.MULTILINE)
TRIAL = re.compile(r"^TRIAL (\w+) at ([\d.]+) part ([-\d.]+)", re.MULTILINE)


def routes():
    yield "workflow", []
    yield "eagle", ["--eagle-qa"]
    yield "armament", ["--armament-qa"]
    yield "controls", ["--combat-qa"]
    yield "exhibits", ["--exhibits-qa"]
    yield "exhibits-compact", ["--exhibits-qa","--mobile"]
    yield "missions", ["--missions-qa"]
    yield "missions-compact", ["--missions-qa","--mobile"]
    yield "airfields", ["--airfields-qa"]
    yield "airfields-compact", ["--airfields-qa","--mobile"]
    for preset in range(7):
        yield f"trial-{preset}", [f"--trial-qa={preset}", "--step-qa"]
    yield "trial-gsh", ["--trial-qa=3", "--step-qa", "--metal-qa", "--gsh-qa"]
    yield "dry", ["--trial-qa=1", "--step-qa", "--dry-trial"]
    for model in ("MiG-29A", "F-5A", "B737-800", "F-15C", "J-12"):
        yield model, ["--trial-qa=4", f"--trial-model={model}", "--step-qa"]
    for preset, seed in ((0, 20), (1, 20), (2, 20), (3, 20), (4, 3), (4, 4), (5, 8727)):
        yield f"sky-{preset}-{seed}", [f"--weather-qa={preset},{seed}"]


def validate(name, log):
    error = ERROR.search(log)
    if error:
        raise RuntimeError(log[error.start():error.start()+450])
    if name=="eagle":
        if not re.search(r"^EAGLE COMPLETE J-12 rpm .+ errors 0$", log, re.MULTILINE):
            raise RuntimeError("twin engine or mixed flight check failed")
        return {"flight": "F-15C", "wingman": "J-12"}
    if name=="armament":
        inventory=[json.loads(p.read_text("utf8")) for p in (ROOT/"native/components/known/aircraft").glob("*.json")]
        done=re.search(r"^Armament complete (\d+) installed, (\d+) pilots, (\d+) station links$",log,re.MULTILINE)
        if not done or int(done[1])!=len(inventory) or int(done[2])!=sum(p["seat"]=="pilot" for p in inventory) or int(done[3])<=0:
            raise RuntimeError("missing seats, airframes or station links in the package")
        return {"aircraft":int(done[1]),"pilots":int(done[2]),"links":int(done[3])}
    if name=="controls":
        if not re.search(r"^COMBAT COMPLETE .+ errors 0$",log,re.MULTILINE):
            raise RuntimeError("missing arm/track/reset controls or combat display")
        return {"combat":True}
    if name.startswith("exhibits"):
        done = re.search(r"^EXHIBIT COMPLETE (\d+) errors 0$", log, re.MULTILINE)
        if not done or int(done[1]) != len(stores()):
            raise RuntimeError("store exhibit checks incomplete")
        return {"exhibits": int(done[1])}
    if name.startswith("missions"):
        if not re.search(r"^MISSION COMPLETE .+ errors 0$", log, re.MULTILINE):
            raise RuntimeError("mixed mission or local save check incomplete")
        return {"seats": 4}
    if name.startswith("airfields"):
        done = re.search(r"^AIRFIELD COMPLETE (\d+) errors 0$", log, re.MULTILINE)
        expected = len(json.loads((ROOT/"data/airfields.json").read_text(encoding="utf8")))
        if not done or int(done[1]) != expected:
            raise RuntimeError("airport handbook coverage incomplete")
        return {"runways": expected}
    if name == "workflow":
        if "QA route complete, errors 0" not in log or "QA meter" not in log:
            raise RuntimeError("menu / flight / replay route incomplete")
        return {"screens": len(re.findall(r"^QA .*? FPS ", log, re.MULTILINE))}
    if name.startswith("sky-"):
        sample = re.search(r"STORM (\d+) (\d+) base ([\d.]+) top ([\d.]+) nearest ([\d.]+) ([\d.]+)", log)
        if not sample or "WEATHER COMPLETE" not in log:
            raise RuntimeError("no verified atmosphere and replay sample")
        preset, seed, base, top, drawn_base, drawn_top = map(float, sample.groups())
        if name != f"sky-{int(preset)}-{int(seed)}" or abs(base-drawn_base)>2 or abs(top-drawn_top)>6:
            raise RuntimeError("different weather in renderer and simulator")
        return {"base_m": base, "top_m": top}
    done = re.search(r"TRIAL COMPLETE (\d+) frames (\d+) hz 540 errors 0", log)
    if not done or int(done[2]) < 60:
        raise RuntimeError("incomplete 540 Hz contact recording")
    events = [(key, float(when), int(float(part))) for key, when, part in TRIAL.findall(log)]
    if [e[1] for e in events] != sorted(e[1] for e in events):
        raise RuntimeError("contact events are out of physical-time order")
    if name=="trial-gsh":
        offsets = [float(m) for m in re.findall(r"^Paint offset m ([\d.eE+-]+)$",log,re.MULTILINE)]
        if int(done[1])!=3 or not offsets or "GSH CONTACT " not in log or "QA round-contact-skin " not in log:
            raise RuntimeError("missing gun receipt, contact projection or layer comparison")
        return {"frames":int(done[2]),"events":events,"paint_offsets_m":offsets}
    if name in {"dry","trial-1"}:
        contact = next((e for e in events if e[0] == "scrape"), None)
        if not contact:
            raise RuntimeError("missing initial wing contact")
        gone = next((e for e in events if e[0]=="separation" and e[2]==contact[2]), None)
        if gone and gone[1] <= contact[1]:
            raise RuntimeError("contact instantly removed the entire assembly")
    if name in {"trial-4","B737-800","J-12","F-15C","F-5A","MiG-29A"} and not re.search(r"TRIAL opened [1-9]",log):
        raise RuntimeError("contact produced no surface response")
    return {"frames": int(done[2]), "events": events}


def gun_receipts(profile, log):
    """Compare the replay captions with the trial's own saved events."""
    totals = []
    for path in profile.rglob("flight-*.jsonl"):
        with path.open(encoding="utf8") as tape:
            header = json.loads(tape.readline())
            gun = (header.get("trialGun") or {}).get("gun")
            if gun is None:
                continue
            for line in tape:
                events = json.loads(line).get("events")
                if not isinstance(events, list):
                    continue
                for event in events:
                    if event.get("key")!="direct" or not event.get("received") or event.get("gun")!=gun:
                        continue
                    parts = event["received"]
                    area = sum(round(p["openingM2"]*1e6) for p in parts)
                    # The total and each part were rounded to the nearest centijoule.
                    delta = abs(sum(p["workJ"] for p in parts)-event["workJ"])
                    if delta > .005*(len(parts)+1)+1e-7:
                        raise RuntimeError("recorded work differs from the sum of the receiving parts")
                    if not 0 <= event["firstTransferMs"] <= event["lastTransferMs"] <= event["spreadMs"]:
                        raise RuntimeError("inconsistent transfer times in the saved event")
                    totals.append(area)
    shown = []
    for line in log.splitlines():
        if not line.startswith("RECEIVED "):
            continue
        match = re.search(r"(\d+(?:\.\d+)?) (cm²|m²) J ",line)
        shown.append(round(float(match[1])*(100 if match[2]=="cm²" else 1e6)) if match else 0)
    # Square metres use three decimals. Square centimetres can show every mm².
    expected = [a if a<100000 else (a+500)//1000*1000 for a in totals]
    if not totals or expected!=shown:
        raise RuntimeError(f"replay openings in mm² {shown}, expected {expected} from recording")
    return totals


def run():
    arg = argparse.ArgumentParser(description=__doc__)
    target = arg.add_mutually_exclusive_group()
    target.add_argument("--exe", type=Path, help="standalone Windows or Linux binary")
    target.add_argument("--godot", type=Path, default=DEFAULT_WINDOWS if os.name=="nt" else Path("godot"))
    arg.add_argument("--project", type=Path, default=ROOT/"native")
    arg.add_argument("--output", type=Path, default=ROOT/"local"/"diagnostics")
    arg.add_argument("--timeout", type=float, default=240)
    names = dict(routes())
    arg.add_argument("--case", dest="cases", choices=list(names), action="append")
    cfg = arg.parse_args()
    cfg.output.mkdir(parents=True, exist_ok=True)
    report = Path(tempfile.mkdtemp(prefix="trial-",dir=cfg.output)).resolve()
    print(f"Results {report}",flush=True)
    summary = {}
    failed = False
    if cfg.exe:
        command = [str(cfg.exe.resolve())]
        cwd = cfg.exe.resolve().parent
    else:
        command = [str(cfg.godot.resolve() if cfg.godot.exists() else cfg.godot), "--path",str(cfg.project.resolve())]
        cwd = cfg.project.resolve().parent
    for name in cfg.cases or names:
        start = monotonic()
        profile = report/name
        profile.mkdir()
        log = profile/"client.log"
        env = {**os.environ,"APPDATA":str(profile),"XDG_DATA_HOME":str(profile),
               "XDG_CONFIG_HOME":str(profile),"XDG_CACHE_HOME":str(profile),"JSBSIM_DEBUG":"0"}
        if sys.platform=="darwin":
            env["HOME"]=str(profile)
        # A light loading screen can draw thousands of frames a second. The
        # time limit ends a stuck run, so the frame limit only backs it up.
        # Only the child process uses this profile. Never read or mutate a player's save.
        cmd = command+["--audio-driver","Dummy","--position","-3200,-2000",
                       "--quit-after","400000","--","--qa","--offline",*names[name]]
        try:
            with log.open("wb") as out:
                child = subprocess.run(cmd,env=env,cwd=cwd,timeout=cfg.timeout,
                    stdout=out,stderr=subprocess.STDOUT,creationflags=getattr(subprocess,"CREATE_NO_WINDOW",0))
            text=log.read_text(encoding="utf8",errors="replace")
            result=validate(name,text)
            if name=="trial-gsh":
                result["opening_mm2"]=gun_receipts(profile,text)
            if child.returncode:
                raise RuntimeError(f"exit {child.returncode}")
            summary[name]={"ok":True,**result}
        except (OSError,subprocess.TimeoutExpired,RuntimeError,ValueError,KeyError) as err:
            summary[name]={"ok":False,"error":str(err)}
            failed=True
        summary[name]["seconds"]=round(monotonic()-start,2)
        print(name, "OK" if summary[name]["ok"] else summary[name]["error"], flush=True)
        (report/"summary.json").write_text(json.dumps(summary,ensure_ascii=False,indent=2),encoding="utf8")
    return int(failed)


if __name__=="__main__":
    sys.exit(run())
