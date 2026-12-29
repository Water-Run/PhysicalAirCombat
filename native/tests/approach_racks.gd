# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const FIELD=preload("res://airfield.gd")
var bad:=0

func check(ok:bool,issue:String)->void:
    if ok:return
    bad+=1
    push_error(issue)

func _initialize()->void:
    var root_:String=ProjectSettings.globalize_path("res://../data")
    FIELD.install_approaches(root_)
    var entries:Array=JSON.parse_string(FileAccess.get_file_as_string(root_+"/airfields.json"))
    var racks:=0
    var bulbs:=0
    for entry in entries:
        var key:String=entry.id+"-"+entry.end
        var pairs:Array=FIELD.approaches.get(key,[])
        check(pairs.size()==2,key+" missing approach metadata")
        var surface=FIELD.new()
        surface.state=entry
        for profile in pairs:
            var last:=0.
            for row in profile.rows:
                var d:=float(row[0])
                check(d>last and d<=float(profile.limit),key+" bad distance")
                check(not profile.get("gaps",[]).has(row[0]),key+" occupied road clearance")
                var start:int=surface.blocks.transforms.size()
                var lamps:int=surface.lamps.transforms.size()
                surface._rack(row,d,Color.WHITE)
                var count:=int(row[1])*2+1
                check(surface.lamps.transforms.size()-lamps==count,key+" missing lens")
                for side in 3:
                    var ix:int=start+1
                    for prev in side:ix+=4 if float(row[2])-float(row[3+prev])+.103>2.2 else 2
                    var mast:Transform3D=surface.blocks.transforms[ix]
                    var h:=mast.basis.y.length()
                    check(h>0. and mast.origin.y-h*.5<=float(row[3+side]),key+" suspended base")
                    check(absf(mast.origin.y+h*.5-row[2]+.177)<.002,key+" unseated beam")
                last=d
                racks+=1
                bulbs+=count
        surface.free()
    print("Approach profiles ",entries.size()*2," rows ",racks," bulbs ",bulbs," errors ",bad)
    quit(1 if bad else 0)
