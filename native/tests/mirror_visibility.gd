# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise the normal cockpit camera, reflection cameras and breakaway
## meshes headlessly. Pass baked aircraft IDs after -- to override the set.

const RIG=preload("res://rig.gd")
const REAR=preload("res://mirrors.gd")
const PILOT=preload("res://camera.gd")
var errors:=0

func _initialize()->void:
    call_deferred("run")

func check(ok:bool,message:String)->void:
    if ok:return
    errors+=1
    push_error(message)

func test(id:String,camera:Camera3D)->void:
    var craft=RIG.new()
    root.add_child(craft)
    if not craft.open(id,true):
        check(false,id+" failed loading")
        craft.free()
        return
    var rear=REAR.new()
    craft.flight_deck.add_child(rear)
    rear.open(id)
    var fitted:=REAR.fitted(id)
    check(fitted==not rear.panels.is_empty(),id+" mirrors")
    var orig:Dictionary[MeshInstance3D,int]={}
    for i in [0,1]:
        for m in craft.parts[i].find_children("*","MeshInstance3D",true,false):
            orig[m]=m.layers
    check(not orig.is_empty(),id+" empty body")
    for folded in [false,true]:
        rear.set_folded(folded)
        craft.inside(true)
        for i in [0,1]:
            check(craft.parts[i].visible==fitted,id+" root visibility")
        for m in orig:
            if not fitted:continue
            check((m.layers&camera.cull_mask)==0,id+" shell in cockpit")
            check((m.layers==REAR.DUCT_LAYER)==(orig[m]==16),id+" duct channel")
            for p in rear.panels:
                check((m.layers&p.camera.cull_mask)!=0,id+" missing reflection")
                check((p.mirror.layers&p.camera.cull_mask)==0,id+" recursive reflection")
        craft.inside(false)
        for m in orig:
            check(m.layers==orig[m],id+" layers not restored")
    craft.inside(true)
    if fitted:
        var piece=craft.fragment(1)
        var meshes:=0
        for m in piece.find_children("*","MeshInstance3D",true,false):
            meshes+=1
            check((m.layers&camera.cull_mask)!=0,id+" invisible fragment")
        check(meshes>0,id+" empty fragment")
        root.add_child(piece)
        piece.queue_free()
    craft._wear([{"id":1,"detached":true}])
    craft.inside(false)
    check(not craft.parts[1].visible,id+" detached nose reappeared")
    craft.inside(true)
    check(not craft.parts[1].visible,id+" detached nose reflected")
    craft.restore_structure()
    check(craft.parts[1].visible==fitted,id+" seek while inside")
    craft.inside(false)
    check(craft.parts[1].visible,id+" seek outside")
    print(id," panels=",rear.panels.size()," meshes=",orig.size()," errors=",errors)
    craft.free()

func run()->void:
    var camera=PILOT.new()
    root.add_child(camera)
    var ids:=OS.get_cmdline_user_args()
    if ids.is_empty():ids=PackedStringArray(["MiG-29A","F-15C","Mirage-2000-5","J-8I","H-6N"])
    for id in ids:test(id,camera)
    camera.free()
    quit(1 if errors else 0)
