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
                var half:=int(row[1])
                var count:=half*2+1
                check(surface.lamps.transforms.size()-lamps==count,key+" missing lens")
                # Each column: concrete in the ground, tube from there without
                # a gap to the beam, and no lens more than one span from a mast.
                var columns:={}
                for i in range(start,surface.blocks.transforms.size()):
                    var t:Transform3D=surface.blocks.transforms[i]
                    var size:Color=surface.blocks.parameters[i]
                    var tint:Color=surface.blocks.paints[i]
                    var at:=roundi(t.origin.x/2.17)
                    if not t.basis.x.normalized().is_equal_approx(Vector3.RIGHT) or not t.basis.y.normalized().is_equal_approx(Vector3.UP):continue
                    if tint.is_equal_approx(Color("93928c")):
                        columns.get_or_add(at,{"tubes":[]}).pad=[t.origin.y-size.g*.5,t.origin.y+size.g*.5]
                    elif size.g>.191 or size.r<.12:columns.get_or_add(at,{"tubes":[]}).tubes.append([t.origin.y-size.g*.5,t.origin.y+size.g*.5])
                for k in range(-half,half+1):
                    check(columns.has(k) or (columns.has(k-1) and columns.has(k+1)) or (half==1 and columns.has(0)),key+" lens without a mast")
                for k in columns:
                    var share:=absf(float(k)/half)
                    var ground:=lerpf(row[4],row[3] if k<0 else row[5],share)
                    check(columns[k].has("pad"),key+" mast without a base")
                    if not columns[k].has("pad"):continue
                    check(columns[k].pad[0]<ground and columns[k].pad[1]>ground and columns[k].pad[1]<=ground+.0762,key+" base out of the ground")
                    var tubes:Array=columns[k].tubes
                    tubes.sort_custom(func(p,q):return p[0]<q[0])
                    check(not tubes.is_empty(),key+" base without a mast")
                    var reach:float=columns[k].pad[1]
                    for tube in tubes:
                        check(tube[0]<=reach+.002,key+" gap in a mast")
                        reach=maxf(reach,tube[1])
                    check(absf(reach-float(row[2])+.226)<.002,key+" unseated beam")
                last=d
                racks+=1
                bulbs+=count
        surface.free()
    print("Approach profiles ",entries.size()*2," rows ",racks," bulbs ",bulbs," errors ",bad)
    quit(1 if bad else 0)
