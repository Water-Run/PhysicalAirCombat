# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify ticks, camera tracking and measured contacts for the two public takes.

Run after native/tests/airframe_motion.gd. For each take, measure the pressure
intervals at full simulation frequency and export compact tables and WebP.
python tools/check_airframe_motion.py build/captures/cinema build/motion
"""
from argparse import ArgumentParser
from csv import DictWriter
from itertools import groupby
import json
from math import cos, degrees, dist, radians, sin, sqrt
from pathlib import Path

from PIL import Image
from airframe_strip import export

ROOT = Path(__file__).resolve().parents[1]
CHART = ROOT / "tools/photos/airframe_motion.json"


def need(valid, message):
    if not valid:
        raise ValueError(message)


def read(path):
    return [json.loads(line) for line in path.read_text("utf8").splitlines() if line.strip()]


def projection(field, row):
    # Projection of the airframe reference point along the runway centre
    # line. A ground-track distance, distinct from any wheel contact patch.
    lat,lon,_ = row["position"]
    a = radians(field["lat"])
    h = radians(field["heading"])
    q = 1.-.00669437999014*sin(a)**2
    n = 6378137./sqrt(q)
    east = radians(lon-field["lon"])*n*cos(a)
    north = radians(lat-field["lat"])*n*(1.-.00669437999014)/q
    return east*sin(h)+north*cos(h)


def camera(row, heading, runway):
    x,y,z = row["camera_relative"]
    if not runway:
        return x,y,z
    # Godot body heading, pitch, bank. Resolve the recorded local
    # offset back into the horizontal runway frame for every picture.
    bank,pitch,yaw = map(radians,row["angles_deg"])
    x,y = cos(bank)*x+sin(bank)*y,cos(bank)*y-sin(bank)*x
    y,z = cos(pitch)*y-sin(pitch)*z,sin(pitch)*y+cos(pitch)*z
    d = radians(heading)-yaw
    return cos(d)*x+sin(d)*z,y+row["agl_m"],-sin(d)*x+cos(d)*z


def table(row, field, file):
    left,right=row["tip_mm"]
    return dict(tick=int(row["tick"]),seconds=round(row["time"],7),frame=file,
                tas_mps=row["tas_mps"],climb_mps=row["climb_mps"],nz_g=row["nz"],
                pitch_deg=row["angles_deg"][1],roll_deg=row["angles_deg"][0],
                reference_agl_m=row["agl_m"],reference_along_m=round(projection(field,row),3),
                tip_left_mm=round(left,3),tip_right_mm=round(right,3),
                tail_right_deg=round(degrees(row["servos"][1][3]),5),
                nose_n=round(row["load_n"][0],2),main_left_n=round(row["load_n"][1],2),
                main_right_n=round(row["load_n"][2],2),mains_n=round(row["main_n"],2),
                main_contacts=int(row["main_contacts"]),any_load=int(row["any_wheel"]))


def intervals(state, predicate):
    for valid, rows in groupby(state, predicate):
        if not valid:
            continue
        group=list(rows)
        yield group[0],group[-1],group


def report(name, profile, source, out, field, width, quality, encode):
    folder=source/name
    pics=read(folder/"shots.jsonl")
    state=read(folder/"state.jsonl")
    n,step,hz=profile["frames"],profile["frame_step"],profile["start"]["physicsHz"]
    need(len(state)==1+(n-1)*step and len(pics)==n,"incomplete take")
    mapping={}
    run=profile["runway_camera"]
    optic=profile["cameras"][0]
    largest=0.
    for k,row in enumerate(state):
        need(row["tick"]==k and row["hz"]==hz and row["end"]==0,"missing physics tick")
        need(row["aircraft"]==profile["start"]["aircraft"] and
             row["livery"]==profile["start"]["livery"],"changed model or paint")
        need(abs(row["time"]-k/hz)<1.e-7,"non-uniform physics clock")
        need(abs(sum(row["load_n"][1:3])-row["main_n"])<1.e-4,"inconsistent main load")
        need(row["any_wheel"]==any(v>0. for v in row["load_n"]),"contact mismatch")
        for i,rail in enumerate(row["outer_rail_0_1mm"]):
            need(abs(.05*(rail[1]+rail[4])-row["tip_mm"][i])<1.e-5,"wrong tip axis")
    for k,row in enumerate(pics):
        tick=k*step
        need(row["tick"]==tick and all(row[key]==value for key,value in state[tick].items()),
             "picture and physical sample disagree")
        need(row["camera"]==optic and abs(row["camera_fov_deg"]-optic[6])<.0001,"changed lens")
        largest=max(largest,dist(camera(row,state[0]["angles_deg"][2],run),optic[:3]))
        with Image.open(folder/row["file"]) as image:
            need(image.size==(row["width"],row["height"]) and image.size==(1920,1080),
                 "not a full HD source frame")
            image.verify()
        mapping[tick]=row["file"]
    need(largest<.002,f"camera wandered by {largest} metres")

    def sample(row):
        return table(row,field,mapping.get(row["tick"],""))
    for key,rows in (("physics",state),("frames",pics)):
        with (out/f"{name}-{key}.csv").open("w",encoding="utf-8-sig",newline="") as stream:
            writer=DictWriter(stream,fieldnames=list(sample(rows[0])))
            writer.writeheader()
            writer.writerows(map(sample,rows))
    result={"id":name,"field":profile["field"],"end":profile["end"],"hz":hz,"frames":n,
            "fps":hz/step,"ticks":len(state),"max_camera_error_mm":round(1000*largest,4)}
    for label,fn in (("peak_nz",lambda r:r["nz"]),("low_nz",lambda r:-r["nz"]),
                     ("up_tip",lambda r:r["tip_mm"][1]),("down_tip",lambda r:-r["tip_mm"][1])):
        result[label]=sample(max(state,key=fn))
        result[label+"_photo"]=sample(max(pics,key=fn))
    if run:
        groups=list(intervals(state,lambda r:r["main_n"]>0.))
        result["main_contacts"]=[
            dict(start=sample(first),last=sample(last),
                 peak=sample(max(group,key=lambda r:r["main_n"])),
                 photo=sample(max((r for r in group if r["tick"] in mapping),key=lambda r:r["main_n"])))
            for first,last,group in groups]
        result["nose_contact_ticks"]=[int(a["tick"]) for a,_,_ in intervals(state,lambda r:r["load_n"][0]>0.)]
        windows=[]
        for (_,end,_),(start,_,_) in zip(groups,groups[1:]):
            free=state[int(end["tick"])+1:int(start["tick"])]
            clear=max(intervals(free,lambda r:not r["any_wheel"]),key=lambda t:len(t[2]))
            begin,last,rows=clear
            need(len(rows)>hz/10,"no distinct interval with all wheels unloaded")
            windows.append(dict(start_tick=int(begin["tick"]),end_tick=int(last["tick"])+1,
                                seconds=len(rows)/hz,
                                photo=sample(max((r for r in rows if r["tick"] in mapping),
                                                 key=lambda r:r["agl_m"]))))
        need(len(groups)>=3 and len(windows)>=2,"missing successive ground contacts")
        result["unloaded_between_contacts"]=windows
    else:
        need(all(not r["any_wheel"] for r in state),"unexpected ground support")
        need(result["up_tip"]["tip_right_mm"]>0.>result["down_tip"]["tip_right_mm"],
             "no change in deflection sign")
    (out/f"{name}.json").write_text(json.dumps(result,indent=2,ensure_ascii=False)+"\n","utf8")
    print(name,n,"frames,",len(state),"samples, camera error",result["max_camera_error_mm"],"mm")
    if encode:
        export(folder/"shots.jsonl",out/(name+".webp"),width,hz/step,quality)


if __name__=="__main__":
    cli=ArgumentParser(description=__doc__)
    cli.add_argument("source",type=Path)
    cli.add_argument("out",type=Path)
    cli.add_argument("--width",type=int,default=1024)
    cli.add_argument("--quality",type=int,default=75)
    cli.add_argument("--verify-only",action="store_true")
    args=cli.parse_args()
    args.out.mkdir(parents=True,exist_ok=True)
    fields=json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    for name,profile in json.loads(CHART.read_text("utf8")).items():
        field=next(f for f in fields if f["id"]==profile["field"] and f["end"]==profile["end"])
        report(name,profile,args.source,args.out,field,args.width,args.quality,not args.verify_only)
