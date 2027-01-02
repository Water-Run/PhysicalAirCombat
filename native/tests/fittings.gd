# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Signs, approach lights and wind cones that were struck: what the picture
## shows is where the solver has it, and a replay puts it back.
##   godot --path native -s res://tests/fittings.gd
## It needs a window: the headless renderer does not keep the instances.
const FIELD=preload("res://airfield.gd")
var faults:=PackedStringArray()

func check(ok:bool,text:String)->void:
    if not ok:faults.append(text)

func _initialize()->void:
    await process_frame
    if DisplayServer.get_name()=="headless":
        push_error("needs a window")
        quit(1)
        return
    var root_:=ProjectSettings.globalize_path("res://").path_join("../data")
    FIELD.install_approaches(root_)
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(root_+"/airfields.json"))
    var counts:=[0,0,0,0,0]
    for field in fields:
        var surface:=FIELD.new()
        root.add_child(surface)
        surface.open(field,null,false)
        check(surface.stands.is_empty(),"fitted out too early")
        surface._fit_out()
        for which in surface.stands:
            counts[which.x]+=1
            var shape:Array=FIELD.shape(which.x,(surface.stands[which].parts.size()-1)/2 if which.x==1 else 0,2.,PackedFloat64Array([0.,0.,0.]))
            if which.x!=1:check(shape.size()==surface.stands[which].parts.size(),"lengths of %s"%which)
        if field==fields[0]:_knock(surface)
        surface.free()
    check(counts[0]>400 and counts[1]>1900 and counts[2]>150 and counts[3]>5000 and counts[4]==8*fields.size(),"not all of them are there: %s"%[counts])
    _flight(root_,fields)
    for text in faults:push_error(text)
    print("fittings ",counts," ","ok" if faults.is_empty() else "FAILED")
    quit(0 if faults.is_empty() else 1)

func _pose(surface:Node3D,which:Vector2i,index:int)->Array:
    var part:Dictionary=surface.stands[which].parts[index]
    var out:=[]
    for i in part.blocks:out.append(surface.block_batch.multimesh.get_instance_transform(i))
    for i in part.lamps:out.append([surface.lamp_batch.multimesh.get_instance_transform(i),surface.lamp_batch.multimesh.get_instance_custom_data(i).a])
    for entry in part.nodes:out.append(entry[0].transform)
    if which.x==2:out.append(surface.cones.stands[which.y][index].transform)
    return out

func _knock(surface:Node3D)->void:
    var key:=str(surface.state.id)+"-"+str(surface.state.end)
    for kind in 5:
        var which:=Vector2i(kind,0)
        if not surface.stands.has(which):continue
        var last:int=surface.stands[which].parts.size()-1
        var before:=_pose(surface,which,last)
        var turn:=Vector3(.3,-.8,.2)
        var shift:=Vector3(4.,-.5,7.)
        var row:={"strip":key,"kind":float(kind),"row":0.,"pieces":[[float(last),0.,shift.x,shift.y,shift.z,turn.x,turn.y,turn.z]]}
        surface.knock([row.merged({"strip":"nowhere"},true)])
        check(str(_pose(surface,which,last))==str(before),"another strip moves this one")
        surface.knock([row])
        var after:=_pose(surface,which,last)
        var foot:Vector3=surface.stands[which].foot
        for i in after.size():
            var old=before[i]
            var new=after[i]
            if old is Array:
                check(new[1]==0. and old[1]>0.,"a lamp without a cable still shines")
                old=old[0];new=new[0]
            if kind==2 and i==after.size()-1:
                check(new.origin.is_equal_approx(foot+shift),"wind cone at %s"%new.origin)
                continue
            var want:Vector3=foot+shift+Basis.from_euler(turn)*(old.origin-foot)
            check(new.origin.distance_to(want)<.01,"kind %d at %s and not %s"%[kind,new.origin,want])
        surface.knock([])
        check(str(_pose(surface,which,last))==str(before),"kind %d does not go back"%kind)
        check(surface.struck.is_empty(),"still on the list")

## A whole flight over the wire: an aircraft sinks into a row of lights, and the
## picture takes the lengths from the frame.
func _flight(root_:String,fields:Array)->void:
    var physics:RefCounted=ClassDB.instantiate("FlightRuntime")
    check(physics.open(root_,""),"no runtime")
    var index:=-1
    var row:Array
    for i in fields.size():
        var profile:Dictionary=FIELD.approaches[str(fields[i].id)+"-"+str(fields[i].end)][0]
        for k in profile.rows.size():
            var r:Array=profile.rows[k]
            # Level ground, or the run-up touches something else first.
            if index<0 and r[0]>200. and r[0]<420. and r[1]<3. and absf(r[4])<.3 and absf(r[3]-r[5])<.1:index=i;row=r
    check(index>=0,"no level row")
    if index<0:return
    var field:Dictionary=fields[index]
    var surface:=FIELD.new()
    root.add_child(surface)
    surface.open(field,null,false)
    surface._fit_out()
    var struck:=false
    for sink in [3.,5.,7.,9.,11.]:
        var back:=float(row[0])+36.
        var heading:=deg_to_rad(float(field.heading))
        var unit:Vector2=FIELD.CONES.metres(float(field.lat))
        var plan:={"scenario":0,"runway":index,"weather":0,"seed":20,"hour":9.,"aircraft":"F-15C","assist":false,
            "sandbox":1,"testHeight":4.,"testSpeed":80.,"testSink":sink,"testPitch":3.,
            "airStart":{"latitude":float(field.lat)-back*cos(heading)/unit.y,"longitude":float(field.lon)-back*sin(heading)/unit.x,"heading":float(field.heading)}}
        var frame=JSON.parse_string(physics.exchange(JSON.stringify({"op":"start","config":plan})))
        check(frame is Dictionary and frame.has("own"),"no flight: "+str(frame).left(300))
        if not (frame is Dictionary and frame.has("own")):break
        check(not frame.has("fittings"),"something lies about before the flight")
        var named:=false
        for i in 20:
            frame=JSON.parse_string(physics.exchange('{"op":"frame","steps":30}'))
            for event in frame.events:named=named or event.key=="fitting"
        if not frame.has("fittings"):continue
        struck=true
        check(named,"no event for the contact")
        surface.knock(frame.fittings)
        var moved:=0
        for entry in frame.fittings:
            check(entry.strip==str(field.id)+"-"+str(field.end) and int(entry.kind)==1,"struck %s"%[entry])
            var which:=Vector2i(int(entry.kind),int(entry.row))
            var part:Dictionary=surface.stands[which].parts[int(entry.pieces[0][0])]
            var was:Transform3D=surface.blocks.transforms[part.blocks[0]]
            var now:Transform3D=surface.block_batch.multimesh.get_instance_transform(part.blocks[0])
            if was.origin.distance_to(now.origin)>.5:moved+=1
        check(moved>0,"the lights stay where they were")
        print("sink ",sink,": ",frame.fittings.size()," rows struck, ",moved," thrown, event ",named)
        break
    check(struck,"no flight met the lights")
    surface.free()
