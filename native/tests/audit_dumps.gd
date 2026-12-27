# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Read-only sweep of recorded results. Writes only aggregates beneath
## local/diagnostics. A flagged sample is a review lead, not a verdict.
const TAPE=preload("res://flight_tape.gd")

func snapshot(f:Dictionary)->Dictionary:
    if f.is_empty():return {}
    var planes:=[]
    for p in [f.own]+f.peers:
        var row:={}
        for key in ["slot","id","position","angles","velocity","integrity","end","water","impact","crush","damage","legs"]:
            if p.has(key):row[key]=p[key]
        planes.append(row)
    return {"tick":f.tick,"planes":planes,"objects":f.get("objects",[]),"debris":f.get("debris",[])}

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if args.is_empty():quit(2);return
    var out:=ProjectSettings.globalize_path("res://../local/diagnostics/")
    if args.size()>1:
        if not args[1].is_valid_filename() or args[1] in [".",".."]:quit(2);return
        out=out.path_join(args[1])+"/"
    DirAccess.make_dir_recursive_absolute(out)
    var report:=FileAccess.open(out+"audit.jsonl",FileAccess.WRITE)
    var windows:=FileAccess.open(out+"contacts.jsonl",FileAccess.WRITE)
    if report==null or windows==null:quit(2);return
    var failed:=0
    for filename in DirAccess.get_files_at(args[0]):
        if not filename.ends_with(".acr"):continue
        var tape:=TAPE.new()
        if not tape.load_index(args[0].path_join(filename)):
            push_error("Incomplete tape "+filename)
            failed+=1
            continue
        var stats:={"source":filename,"model":tape.header.config.get("aircraft",""),"frames":0,"unreadable":0,
            "events":{},"peak":0.,"low":0.,"shift":0.,"time":0,"part":-1,"health":1.,"peak_tick":0,"peak_intact":0.,"end":0,"water_speed":0.,"longest":0}
        var last:=-1
        var streak:=0
        var before:Dictionary={}
        stats["hz"]=tape.header.hz
        stats["version"]=tape.header.version
        stats["event_counts"]={}
        for i in tape.index.size():
            var row:=tape.result(i)
            if row.is_empty():
                stats.unreadable+=1
                failed+=1
                continue
            var f:Dictionary=row.frame
            var previous:=before
            before=f
            var me:Dictionary=f.own
            var s:Dictionary=f.state
            stats.frames+=1
            stats.end=me.end
            stats.health=s.integrity
            stats.last=f.tick
            for ev in f.get("events",[]):
                if ev.seq<=last:continue
                last=int(ev.seq)
                stats.event_counts[ev.key]=stats.event_counts.get(ev.key,0)+1
                if ev.key in ["direct","proximity","inert_contact","ricochet","perforation","water","impact","collision","breakup","water_breakup","structural_loss"]:
                    # Keep the actual adjacent packets. Some older recordings
                    # have gaps or no target data, which must stay explicit.
                    var next:=tape.result(i+1) if i+1<tape.index.size() else {}
                    windows.store_line(JSON.stringify({"source":filename,"hz":tape.header.hz,"event":ev,
                        "before":snapshot(previous),"at":snapshot(f),"after":snapshot(next.get("frame",{}))}))
                if ev.actor!=f.slot:continue
                if not stats.events.has(ev.key):stats.events[ev.key]=ev.tick
                if ev.key=="water" and stats.water_speed==0.:
                    stats.water_speed=Vector3(me.velocity[0],me.velocity[1],me.velocity[2]).length()*3.6
            if int(me.end)!=0:continue
            if s.nz>stats.peak:
                stats.peak=s.nz
                stats.peak_tick=f.tick
                stats.peak_intact=s.integrity
            stats.low=minf(stats.low,s.nz)
            streak=(streak+1) if s.nz>12. else 0
            stats.longest=maxi(stats.longest,streak)
            if s.broken<1:continue
            var lattice:PackedFloat32Array=f.recorded_fields[0]
            if lattice.size()!=16384:continue
            for id in [0,1,2,7,8,9,10,11,12,13,14,15]:
                var base:int=id*256
                if lattice[base+4]<=0.:continue
                for j in range(base+12,base+108,4):
                    var shift:=Vector3(lattice[j],lattice[j+1],lattice[j+2]).length()
                    if shift>stats.shift:
                        stats.shift=shift
                        stats.time=f.tick
                        stats.part=id
        tape.finish()
        report.store_line(JSON.stringify(stats))
        report.flush()
        windows.flush()
        print(stats.model," ",stats.frames," peak ",stats.peak," shift ",stats.shift," part ",stats.part)
    report.close()
    windows.close()
    quit(1 if failed else 0)
