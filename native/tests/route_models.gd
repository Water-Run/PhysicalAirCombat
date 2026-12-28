# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Read-only aircraft scene inventory. Run from the source project so the
## reference list and the same generated assets as the client are available.
const INVENTORY=preload("res://aircraft_inventory.gd")

func scene_meshes(key:String)->int:
    var path:="res://generated/"+key+".scn"
    if not ResourceLoader.exists(path):return 0
    var packed:=ResourceLoader.load(path,"PackedScene") as PackedScene
    if packed==null or not packed.can_instantiate():return -1
    var model:=packed.instantiate()
    var count:=0
    for node in model.find_children("*","MeshInstance3D",true,false):
        if node.mesh!=null and node.mesh.get_surface_count()>0:count+=1
    model.free()
    return count if count>0 else -1

func _initialize()->void:
    var data:=ProjectSettings.globalize_path("res://../data")
    var runtime:RefCounted=ClassDB.instantiate("FlightRuntime")
    if runtime==null or not runtime.open(data):
        push_error("Flight runtime unavailable")
        quit(1)
        return
    var info:Dictionary=JSON.parse_string(runtime.exchange('{"op":"info"}'))
    if not info.get("ok",false):
        push_error("Aircraft catalogue unavailable")
        quit(1)
        return
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var available_seats:=INVENTORY.scan(info.aircraft,profiles,data)
    var seats:={}
    for row in info.aircraft:seats[row.id]=row.player
    var file:=ProjectSettings.globalize_path("res://../tools/route_models.json")
    if not FileAccess.file_exists(file):
        push_error("Missing aircraft comparison list")
        quit(1)
        return
    var candidates:Array=JSON.parse_string(FileAccess.get_file_as_string(file))
    var args:=OS.get_cmdline_user_args()
    var complete:=true
    var valid:=true
    var controls:=args.has("controls")
    if controls:
        candidates.append({"id":"J-7G","pilot":true})
        candidates.append({"id":"B737-800","pilot":false})
    for item in candidates:
        var id:String=item.id
        var exterior:=scene_meshes(id)
        var cockpit:=scene_meshes(id+".pit") if item.pilot else 0
        var registered:=seats.has(id)
        var visible:bool=id in available_seats.models and exterior>0
        var selectable:bool=visible and id in available_seats.pilots and cockpit>0
        var available:bool=visible and (not item.pilot or selectable)
        var control:=controls and id in ["J-7G","B737-800"]
        var mismatched:=registered and bool(seats[id])!=bool(item.pilot)
        if exterior<0 or cockpit<0 or mismatched or (control and not available):
            valid=false
        if not control and not available:complete=false
        print("Aircraft ",id," registered=",registered," exterior=",exterior," cockpit=",cockpit,
              " catalog_visible=",visible," pilot_selectable=",selectable," control=",control)
    print("Inventory valid=",valid," all candidates have required scenes=",complete)
    quit(0 if valid and (complete or not args.has("require-scenes")) else 1)
