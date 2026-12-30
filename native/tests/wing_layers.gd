# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Supply an isolated, reversible material fault to the production wing
## shader. A peeled top or bottom sheet may expose the opposite one.
## A fully severed material cell removes both and the web between them.
const BAY=preload("res://bay.gd")
const MODEL:="J-7G"
const MEMBER:=5
const RADIUS:=.30
const AIM:=Vector3(-3.139,-.379,1.204)
var bay:=BAY.new()
var sim:RefCounted
var data:=ProjectSettings.globalize_path("res://../data")
var out:String
var failed:=false
var mask:=Node3D.new()

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if DisplayServer.get_name()=="headless" or args.is_empty() or not args[0].is_valid_filename() or args[0] in [".",".."]:
        quit(2)
        return
    out=ProjectSettings.globalize_path("res://../build/pictures/layers/")+args[0]+"/"
    if DirAccess.make_dir_recursive_absolute(out)!=OK:quit(2);return
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data):quit(2);return
    root.add_child(bay)
    call_deferred("run")

func require(ok:bool,reason:String)->void:
    if not ok:
        push_error(reason)
        failed=true

func build_mask()->void:
    bay.add_child(mask)
    for plate in bay.rig.surfaces[MEMBER]:
        if plate.get_meta("inside_part",false) or not plate.get_meta("spar",false):continue
        var mesh:=MeshInstance3D.new()
        mesh.mesh=plate.mesh
        mesh.transform=plate.global_transform
        var source:ShaderMaterial=plate.get_surface_override_material(0)
        var material:=ShaderMaterial.new()
        material.shader=preload("res://shaders/missing_surface.gdshader")
        for property in ["reference","skeleton","member","ribs","rib_count","spar"]:
            material.set_shader_parameter(property,source.get_shader_parameter(property))
        mesh.material_override=material
        mask.add_child(mesh)
    mask.hide()

func view(key:String,sign_:int)->Image:
    var eye:=bay.camera
    eye.set_orthogonal(1.13,.01,25.)
    eye.look_at_from_position(AIM+Vector3.UP*sign_*3.,AIM,Vector3.FORWARD)
    eye.force_update_transform()
    bay.repaint()
    for _wait in 4:await RenderingServer.frame_post_draw
    var image:=bay.get_texture().get_image()
    var tag:="upper" if sign_>0 else "lower"
    require(image!=null and image.save_png(out+key+"-"+tag+".png")==OK,"save "+key+" "+tag)
    return image

func fitting(fleet:Dictionary)->void:
    bay.choose_backdrop(2)
    if not bay.inspect(sim,{"fuel":.75,"loadout":0},MODEL,0,fleet[MODEL],"guide"):
        failed=true
        return
    var field:PackedFloat32Array=sim.skin_field(0)
    for test in ["plain","skin","rewind"]:
        var own:Dictionary=bay.frame.own.duplicate(true)
        var grid:=field.duplicate()
        if test=="skin":
            var start:=4*((36+MEMBER)*64+50)
            grid[4*(MEMBER*64+27)+3]=1.
            grid[start]=AIM.x
            grid[start+1]=AIM.y-.047
            grid[start+2]=1.458
            grid[start+3]=.393
            own.damage.append({"id":MEMBER,"detached":false,"lostSkin":.018,"openedM2":.485,
                "fire":0.,"health":.97,"center":[AIM.x,AIM.y,AIM.z],"half":[1.,.12,1.4]})
        bay.rig.restore_structure()
        bay.rig.load_field(grid)
        bay.rig.pose(own,bay.frame.state.time,bay.frame.state)
        require(bay.rig.parts[26]!=null and bay.rig.parts[26].is_visible_in_tree(),"lost live hanger")
        for side in ["tip","lower"]:
            var offset:=Vector3(-1.726,-.081,-.149) if side=="tip" else Vector3(-1.231,-1.36,-1.448)
            var target:=Vector3(-3.139,-.497,1.516)
            var cam:=bay.camera
            cam.set_perspective(28.,.01,25.)
            cam.look_at_from_position(target+offset,target)
            cam.force_update_transform()
            bay.repaint()
            for _pause in 4:await RenderingServer.frame_post_draw
            require(bay.get_texture().get_image().save_png(out+test+"-"+side+".png")==OK,"save fitting")

func run()->void:
    var fleet:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    bay.resize_for(Vector2(880,660))
    bay.choose_backdrop(3)
    if not bay.inspect(sim,{"fuel":.75,"loadout":3},MODEL,0,fleet[MODEL],"guide"):
        quit(3)
        return
    bay.studio.environment.glow_enabled=false
    bay.studio.environment.ssao_enabled=false
    var clean:PackedFloat32Array=sim.skin_field(0)
    require(clean.size()==64*64*4,"missing reference field")
    build_mask()
    var baseline:={}
    for face in [0,1,-1,2,3]:
        var grid:=clean.duplicate()
        var own:Dictionary=bay.frame.own.duplicate(true)
        var name:String={0:"intact",1:"top",-1:"bottom",2:"through",3:"rewound"}[face]
        if face in [1,-1,2]:
            var i:=4*((36+MEMBER)*64+50)
            grid[4*(MEMBER*64+27)+3]=1.
            grid[i]=AIM.x
            grid[i+1]=AIM.y+.047*(1 if face==2 else face)
            grid[i+2]=AIM.z
            grid[i+3]=RADIUS
            own.damage.append({"id":MEMBER,"detached":false,"lostSkin":.01,"openedM2":PI*RADIUS*RADIUS,
                "fire":0.,"health":.99,"center":[AIM.x,AIM.y,AIM.z],"half":[1.,.12,1.4]})
        if face==2:
            for x in range(31,42):
                for y in range(2,8):grid[4*((36+y)*64+x)+3]=1.
        bay.rig.restore_structure()
        bay.rig.load_field(grid)
        bay.rig.pose(own,bay.frame.state.time,bay.frame.state)
        for side in [1,-1]:
            var img:=await view(name,side)
            if face==0:baseline[side]=img
            var coverage:=0.
            var delta:=0.
            var samples:=0
            for x in range(387,494,2):
                for y in range(277,384,2):
                    var a:=img.get_pixel(x,y)
                    var b:Color=baseline[side].get_pixel(x,y)
                    coverage+=a.a
                    delta+=absf(a.r-b.r)+absf(a.g-b.g)+absf(a.b-b.b)
                    samples+=1
            coverage/=samples
            delta/=3.*samples
            print(name," view ",side," coverage ",coverage," RGB change ",delta)
            require(coverage<.03 if face==2 else coverage>.97,"wrong remaining coverage "+name+" / "+str(side))
            if face in [1,-1]:
                require(delta>.015 if face==side else delta<.012,"sheet side reversed or both faces missing")
            if face==3:require(delta<.002,"rewind retained a future opening")
            # The inspection overlay must mark the same facing that the
            # material shader removed, including a rear-facing aperture.
            bay.rig.hide()
            mask.show()
            var layer:=await view("mask-"+name,side)
            var projected:=layer.get_pixel(440,330).a
            require(projected>.98 if face==2 or face==side else projected<.02,"inspection side "+name+" / "+str(side))
            mask.hide()
            bay.rig.show()
    await fitting(fleet)
    bay.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
