# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Headless scenery paging check. Exercises real replacement tables,
## visual LOD, scene changes and outstanding worker disposal.

const LAND=preload("res://terrain.gd")
const SCENERY=preload("res://landmarks.gd")
const GEO=preload("res://geo.gd")
const AIR={"night":0.,"extinction":.000025,"haze":Vector3(.473,.56,.71)}
var data:=ProjectSettings.globalize_path("res://../data")
var faults:=0
var origin:=GEO.new()
var props:=SCENERY.new()
var terrain:=LAND.new()

func _initialize()->void:
    for item in OS.get_cmdline_user_args():
        if not item.begins_with("--"):data=item
    call_deferred("run")

func check(ok:bool,why:String)->void:
    if ok:return
    faults+=1
    push_error(why)

func settle(target:Array)->void:
    origin.set_origin(target)
    for tick in 640:
        props.sync(origin,AIR)
        await process_frame
        if props.pending_jobs.is_empty():
            # A second pass picks up stale completions after teleport.
            props.sync(origin,AIR)
            if props.pending_jobs.is_empty():return
    check(false,"Landmark requests did not settle")

func run()->void:
    root.add_child(terrain)
    root.add_child(props)
    var stub:=ImageTexture.create_from_image(Image.create_empty(8,8,false,Image.FORMAT_RGBA8))
    terrain.detailed=stub
    var book:Variant=JSON.parse_string(FileAccess.get_file_as_string(data+"/city/landmarks.json"))
    if not book is Dictionary or not props.open(data,stub,false,terrain):
        push_error("Landmark archive unavailable")
        quit(1)
        return
    check(props.anchors==book.sites.size() and props.anchors>0,"Site count")
    # Begin three loads and immediately leave the area. The old geometry
    # must not appear at the destination during the queue drain.
    for row in book.sites:
        origin.set_origin([row.lat,row.lon,row.base+55.])
        props.sync(origin,AIR)
        check(props.pending_jobs.size()<=props.lanes,"Outstanding work bound")
    await settle([23.35,116.9,250.])
    check(props.live.is_empty(),"Old geometry survived a district change")
    for row in book.sites:
        await settle([row.lat,row.lon,row.base+55.])
        var item:=props.live.get(row.key) as MeshInstance3D
        check(is_instance_valid(item) and item.visible and item.get_meta("close"),str(row.key)+" did not enter near LOD")
        if not is_instance_valid(item):continue
        check(item.mesh.get_surface_count()==row.high.size(),str(row.key)+" mesh count")
        check(item.position.distance_to(Vector3(0,-55.,0))<.008,str(row.key)+" rebase")
        await settle([row.lat,row.lon,row.base+float(row.near)*1.37+float(row.radius)+24.])
        var far:=props.live.get(row.key) as MeshInstance3D
        check(is_instance_valid(far) and not far.get_meta("close"),str(row.key)+" far LOD")
        if is_instance_valid(far):
            check(far.mesh.get_surface_count()==row.low.size() and far.get_child_count()==0,str(row.key)+" retained near-only geometry")
    check(props.rejected.is_empty(),"Archive decode failures")
    print("Landmarks ",props.anchors," pages ",props.loads," faults ",faults)
    origin.set_origin([26.08,119.30,95.])
    props.sync(origin,AIR)
    props.free()
    terrain.free()
    quit(int(faults>0))
