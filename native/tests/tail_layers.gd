# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Use the installed mesh, not a surrogate plate. A single shear opening
## can remove the facing under the camera, never the opposite sheet.
## Loss of a complete material cell must still cut right through.
const BAY=preload("res://bay.gd")
const TAIL=preload("res://tail_profiles.gd")
const MASK=preload("res://shaders/missing_surface.gdshader")
var data:=ProjectSettings.globalize_path("res://../data")
var bay:=BAY.new()
var api:RefCounted
var failed:=false
var checks:=0
var folder:String

func check(ok:bool,msg:String)->void:
    checks+=1
    if ok:return
    failed=true
    push_error(msg)

func _initialize()->void:
    api=ClassDB.instantiate("FlightRuntime")
    if api==null or not api.open(data):
        quit(2)
        return
    root.add_child(bay)
    folder=ProjectSettings.globalize_path("res://../build/pictures/tail-layers/")
    DirAccess.make_dir_recursive_absolute(folder)
    call_deferred("run")

func view(name_:String,point:Vector3,normal:Vector3,width:float)->Image:
    var cam:=bay.camera
    cam.set_orthogonal(width,.01,80.)
    cam.look_at_from_position(point+normal*16.,point,Vector3.FORWARD if absf(normal.y)>.1 else Vector3.UP)
    cam.force_update_transform()
    bay.repaint()
    for _n in 3:await RenderingServer.frame_post_draw
    var img:=bay.get_texture().get_image()
    check(img.save_png(folder+name_+".png")==OK,"capture "+name_)
    return img

func layers(id:String,member:int,grid:PackedFloat32Array,stations:Array)->void:
    var vertical:=member>=11
    var sign_:=1. if member in [10,12] else -1.
    var rib:Array=stations[stations.size()/2]
    var chord:float=rib[2]-rib[1]
    var z:=float(rib[1])+chord*.39
    var p:=Vector3(rib[3]*sign_,rib[0],z) if vertical else Vector3(rib[0]*sign_,rib[3],z)
    var axis:=Vector3.RIGHT if vertical else Vector3.UP
    var radius:=minf(chord*.22,.46)
    var shadow:=Node3D.new()
    bay.add_child(shadow)
    for group in bay.rig.parts:
        if group!=null:group.visible=int(group.get_meta("part",-1))==member
    for part in bay.rig.surfaces[member]:
        if part.get_meta("inside_part",false):continue
        var coat:=part.get_surface_override_material(0) as ShaderMaterial
        if coat==null:continue
        var leaf:=MeshInstance3D.new()
        leaf.mesh=part.mesh
        leaf.transform=part.global_transform
        var mask:=ShaderMaterial.new()
        mask.shader=MASK
        for prop in ["reference","member","skeleton"]:
            mask.set_shader_parameter(prop,coat.get_shader_parameter(prop))
        TAIL.bind(mask,id,member)
        leaf.material_override=mask
        shadow.add_child(leaf)
    shadow.hide()
    var original:={}
    for mode in [0,-1,1,2,3]:
        var patch:=grid.duplicate()
        if mode in [-1,1,2]:
            var start:=4*(64*(36+member)+50)
            patch[4*(member*64+27)+3]=1.
            var cut:=p+axis*(float(rib[4])*.38*signf(mode))
            for i in 3:patch[start+i]=cut[i]
            patch[start+3]=radius
        if mode==2:
            for i in range(4*(member*64+52),4*(member*64+64)):patch[i]=65535.
        bay.rig.load_field(patch)
        for side in [-1,1]:
            var tag:="%s-%d-%d-%d"%[id,member,mode,side]
            var im:=await view(tag,p,axis*side,radius*4.)
            if mode==0:original[side]=im
            var delta:=.0
            var total:=.0
            var samples:=0
            for u in range(286,355,3):
                for v in range(206,275,3):
                    var a:=im.get_pixel(u,v)
                    var b:Color=original[side].get_pixel(u,v)
                    delta+=absf(a.r-b.r)+absf(a.g-b.g)+absf(a.b-b.b)
                    total+=a.a
                    samples+=1
            delta/=samples*3.
            total/=samples
            check(total<.03 if mode==2 else total>.97,tag+" remaining coverage "+str(total))
            if mode in [-1,1]:
                check(delta>.01 if mode==side else delta<.015,tag+" wrong facing "+str(delta))
            if mode==3:check(delta<.002,tag+" stale damage after seek")
            bay.rig.hide()
            shadow.show()
            var missing:=await view(tag+"-mask",p,axis*side,radius*4.)
            var coverage:=missing.get_pixel(320,240).a
            check(coverage>.95 if mode==2 or mode==side else coverage<.05,tag+" mask "+str(coverage))
            shadow.hide()
            bay.rig.show()
    shadow.free()
    bay.rig.load_field(grid)

func run()->void:
    var fleet:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    bay.resize_for(Vector2(640,480))
    bay.choose_backdrop(3)
    var render:=DisplayServer.get_name()!="headless"
    var models:=OS.get_cmdline_user_args()
    if models.is_empty():models=PackedStringArray(["J-8I","F-15C"])
    for id in models:
        if not bay.inspect(api,{"fuel":.75,"loadout":3},id,0,fleet[id],"guide"):
            quit(3)
            return
        var shell:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/shells/"+id+".json"))
        bay.studio.environment.glow_enabled=false
        bay.studio.environment.ssao_enabled=false
        for member in [9,10,11,12]:
            if not bay.rig.surfaces.has(member):continue
            var group:String="tailplane" if member<11 else "fin"
            var rows:Array=shell.get(group,[])
            var bound:=0
            for leaf in bay.rig.surfaces[member]:
                var material:=leaf.get_surface_override_material(0) as ShaderMaterial
                if material==null or material.shader!=bay.rig.SKIN:continue
                var n:int=material.get_shader_parameter("tail_count")
                check(n==rows.size() and n>1,id+" missing profile "+group)
                var pairs:PackedVector4Array=material.get_shader_parameter("ribs")
                for j in rows.size():
                    var pair:=pairs[j>>1]
                    var index:=(j&1)*2
                    check(absf(pair[index]-rows[j][0])<.00001 and absf(pair[index+1]-rows[j][3])<.00001,
                        id+" profile drift in "+group)
                bound+=1
            check(bound>0,id+" no bound materials for "+str(member))
            if render and member in [10,11,12]:
                await layers(id,member,api.skin_field(0),rows)
        print(id," tail surface checks ",checks)
    bay.free()
    api.close()
    quit(1 if failed else 0)
