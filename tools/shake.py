#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Look for shaking of the aircraft and of the picture.

  shake.py flight [--program build/shake_survey] [--out FILE] [TYPE ...]
      flies every case of each type at 540 Hz and prints the half range of the
      wing tips, the tailplane and the load about a 1.5 s mean, by window.
  shake.py picture FILE ...
      reads the tables of native/tests/picture_shake.gd and prints the half
      range about a 0.5 s mean: pixels, millimetres and instrument units.
"""
import argparse,collections,concurrent.futures,csv,io,math,os,pathlib,subprocess

ROOT=pathlib.Path(__file__).resolve().parents[1]
TYPES="B737-800 B-52H H-6N F-20 MiG-29A F-15C F-CK-1A J-7G J-8I J-10A J-12 Lightning-F6 Su-15TM Mirage-2000-5".split()
SHOWN={"bend_l_m":(1000,"mm"),"tail_m":(1000,"mm"),"nz":(1,"g")}
PIXELS="nose_y left_y right_y tail_y world_x world_y".split()
LENGTHS="flex_l stab_root stab_tip".split()
READINGS="ind_pitch ind_roll ind_vs ind_cas ind_alt".split()

def flight(options):
    def fly(kind):
        run=subprocess.run([options.program,str(ROOT),kind],capture_output=True,text=True,env={**os.environ,"JSBSIM_DEBUG":"0"})
        if run.returncode:raise SystemExit(kind+": "+run.stderr[-400:])
        return [r for r in csv.reader(io.StringIO(run.stdout)) if len(r)==14]
    # Each run keeps a terrain open, which costs many file handles.
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        rows=[r for part in pool.map(fly,options.names or TYPES) for r in part]
    if options.out:
        with open(options.out,"w",newline="") as file:
            out=csv.writer(file)
            out.writerow("type case law fuel speed weather quantity 0-1s 1-4s 4-10s 10-16s 16-22s crossings_hz step".split())
            out.writerows(rows)
    print("| 机型 | 辅助 | 量 | 平飞 0–1 s | 平飞 16–22 s | 受扰最大 | 受扰 16–22 s | 最后一窗最大的工况 |")
    print("| --- | --- | --- | ---: | ---: | ---: | ---: | --- |")
    for kind in options.names or TYPES:
        for law in ("0","2"):
            for name,(scale,unit) in SHOWN.items():
                own=[r for r in rows if r[0]==kind and r[2]==law and r[6]==name]
                calm=[r for r in own if r[1]=="level"]
                rest=[r for r in own if r[1]!="level"]
                if not rest:continue
                last=max(rest,key=lambda r:float(r[11]))
                peak=lambda some,cols:max((float(r[c])*scale for r in some for c in cols),default=0.) # under 1e-5 is not listed
                print(f"| {kind} | {law} | {name} {unit} | {peak(calm,[7]):.2g} | {peak(calm,[11]):.2g} | {peak(rest,range(7,12)):.3g} | {peak(rest,[11]):.2g} | {last[1]} {last[3]} |")

def picture(options):
    for name in options.names:
        runs=collections.OrderedDict()
        for r in csv.DictReader(open(name)):runs.setdefault((r["case"],r["view"]),[]).append(r)
        print(name,"largest over the run / over the last quarter")
        for key,rows in runs.items():
            step=float(rows[1]["t"])-float(rows[0]["t"]);half=max(1,round(.25/step))
            line=[]
            for column in PIXELS+LENGTHS+READINGS:
                if column not in rows[0]:continue
                v=[float(r[column]) for r in rows]
                if any(map(math.isnan,v)):continue
                sums=[0.]
                for x in v:sums.append(sums[-1]+x)
                rest=[abs(v[i]-(sums[i+half+1]-sums[i-half])/(2*half+1)) for i in range(half,len(v)-half)]
                scale=1000 if column in LENGTHS else 1
                line.append(f"{column} {max(rest)*scale:.2g}/{max(rest[len(rest)*3//4:])*scale:.2g}")
            print(" ",*key," ".join(line))

def main():
    args=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    args.add_argument("mode",choices=["flight","picture"]);args.add_argument("names",nargs="*")
    args.add_argument("--program",default=str(ROOT/"build/shake_survey"));args.add_argument("--out")
    options=args.parse_args()
    (flight if options.mode=="flight" else picture)(options)

if __name__=="__main__":main()
