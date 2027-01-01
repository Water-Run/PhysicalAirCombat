# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Verify complete, reversible sets of albedo sheets on production rigs.
## Graphics builds also render both flanks, registration and tail closeups.
const BAY=preload("res://bay.gd")
const LIB=preload("res://liveries.gd")
const RIG=preload("res://rig.gd")
const SWEEP=preload("res://tests/gear_sweep.gd")
var bay:=BAY.new()
var api:RefCounted
var data:=ProjectSettings.globalize_path("res://../data")
var folder:String
var graphics:=false
var failed:=false
var checks:=0
var id:String
var number:int
var book:FileAccess
var landing:Dictionary
var in_arrival:=false

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    graphics=DisplayServer.get_name()!="headless"
    if graphics:
        if args.is_empty() or not args[0].is_valid_filename() or args[0] in [".",".."]:
            quit(2);return
        folder=ProjectSettings.globalize_path("res://../build/pictures/paint/")+args[0]+"/"
        args.remove_at(0)
        if DirAccess.make_dir_recursive_absolute(folder)!=OK:quit(2);return
        book=FileAccess.open(folder+"lenses.jsonl",FileAccess.WRITE)
        if book==null:quit(2);return
    api=ClassDB.instantiate("FlightRuntime")
    if api==null or not api.open(data):quit(3);return
    root.add_child(bay)
    call_deferred("run",PackedStringArray(LIB.TITLES.keys()) if args.is_empty() else args)

func require(ok:bool,label:String)->void:
    checks+=1
    if not ok:
        failed=true
        push_error(id+" "+str(number)+" "+label)

func frame(key:String,focus:Vector3,offset:Vector3,fov:float)->Image:
    var cam:=bay.camera
    if fov<0.:cam.set_orthogonal(-fov,.01,240.)
    else:cam.set_perspective(fov,.01,240.)
    cam.look_at_from_position(focus+offset,focus,Vector3.FORWARD if absf(offset.normalized().y)>.999 else Vector3.UP)
    cam.force_update_transform()
    bay.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    bay.repaint()
    for i in 4:await RenderingServer.frame_post_draw
    var img:=bay.get_texture().get_image()
    var file:=id+"-"+str(number)+"-"+key+".png"
    require(img!=null and img.save_png(folder+file)==OK,"frame "+key)
    var position:=cam.position
    book.store_line(JSON.stringify({"file":file,"model":id,"slot":number,"tick":bay.frame.tick,
        "camera_m":[position.x,position.y,position.z],"aim_m":[focus.x,focus.y,focus.z],
        "fov_or_neg_height":fov,"gear":landing.own.gear if in_arrival else bay.frame.own.gear,
        "width":img.get_width(),"height":img.get_height()}))
    return img

# Use a constant background and ambient term for the byte comparison.
# Keep the physical sky, probes and haze in all the inspection views.
func profile(key:String,span:float)->PackedByteArray:
    var outdoor:=bay.studio.environment
    var reference:=Environment.new()
    reference.background_mode=Environment.BG_COLOR
    reference.background_color=Color("29374b")
    reference.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    reference.ambient_light_color=Color.WHITE
    reference.ambient_light_energy=.75
    reference.reflected_light_source=Environment.REFLECTION_SOURCE_DISABLED
    reference.tonemap_mode=Environment.TONE_MAPPER_ACES
    reference.tonemap_exposure=.64
    bay.studio.environment=reference
    var img:=await frame(key,Vector3(0.,.045*span,bay.rig.framing_center.z),Vector3(-2.06*span,.0,.0),-.735*span)
    bay.studio.environment=outdoor
    return img.get_data()

func views(span:float)->void:
    var centre:=Vector3(0.,0.,bay.rig.framing_center.z)
    for side in [-1,1]:
        var key:="left" if side<0 else "right"
        await frame(key,centre+Vector3.UP*.045*span,Vector3(2.06*span*side,.0,.0),-.735*span)
        if id=="B737-800":
            await frame(key+"-bow",Vector3(0.,-.06,-9.47),Vector3(24.2*side,1.,-7.75),28.)
            await frame(key+"-tail",Vector3(.0,4.01,16.47),Vector3(20.31*side,1.69,5.68),33.)
        if id=="MiG-29A":
            await frame(key+"-intake",Vector3(1.09*side,-.15,-1.65),Vector3(side*6.34,-1.63,-.93),27.)
            await frame(key+"-fin",Vector3(1.16*side,.87,4.25),Vector3(side*8.84,.17,1.133),35.)
    await frame("upper",centre,Vector3(.04,1.82*span,.07),38.)
    await frame("lower",centre,Vector3(.04,-1.82*span,.07),38.)
    await frame("approach",centre,Vector3(-1.05*span,.265*span,-1.34*span),24.)
    if not landing.is_empty():
        in_arrival=true
        bay.rig.pose(landing.own,landing.state.time,landing.state)
        await frame("gear",centre,Vector3(-1.39*span,-.16*span,-.68*span),26.)
        if id=="B737-800":
            for side in [-1,1]:
                await frame("left-nose-door" if side<0 else "right-nose-door",Vector3(0.,-2.13,-14.38),Vector3(4.2*side,-.53,-.44),29.)
        in_arrival=false
        bay.rig.pose(bay.frame.own,bay.frame.state.time,bay.frame.state)

func sheets(rig:RIG)->Dictionary:
    var items:Dictionary={}
    for m in rig.materials:
        if m.shader!=RIG.SKIN:continue
        var t:=m.get_shader_parameter("paint") as Texture2D
        if t!=null:items[m]=[t,m.get_shader_parameter("grain"),m.get_shader_parameter("skeleton")]
    return items

func verify(rig:RIG,stock:Dictionary,other:Dictionary)->void:
    var sets:=LIB.sheets(id,number)
    var used:Dictionary={}
    var applied:=0
    for mat:ShaderMaterial in stock:
        var initial:Texture2D=stock[mat][0]
        var key:=initial.resource_name
        var tex:=mat.get_shader_parameter("paint") as Texture2D
        var goal:Texture2D=sets.get(key,initial)
        require(tex!=null and tex.resource_name==goal.resource_name,"mixed paint")
        require(mat.get_shader_parameter("grain")==stock[mat][1],"grain replaced")
        require(mat.get_shader_parameter("skeleton")==stock[mat][2],"wrong damage field")
        if sets.has(key):
            require(tex.get_size()==initial.get_size() and tex!=initial,"wrong size or lost layer")
            used[key]=true
            applied+=1
        else:require(tex==initial,"unexpected replacement")
    require(used.size()==sets.size(),"unreferenced paint maps")
    for mat:ShaderMaterial in other:
        require(mat.get_shader_parameter("paint")==other[mat][0],"second plane changed")
    require(rig.livery==number,"selection")
    if number==0:
        require(applied==0,"factory livery")
        return
    require(applied>0,"empty set")
    var snapshot:=rig.fragment(1)
    require(snapshot!=null,"missing detached nose")
    bay.add_child(snapshot)
    snapshot.position+=Vector3.DOWN*20.
    var saved:Dictionary={}
    for m:MeshInstance3D in snapshot.find_children("*","MeshInstance3D",true,false):
        var coat:=m.get_active_material(0) as ShaderMaterial
        if coat==null or coat.shader!=RIG.SKIN:continue
        var paint:=coat.get_shader_parameter("paint") as Texture2D
        if paint!=null:saved[coat]=paint
    require(not saved.is_empty(),"fragment lost all paint")
    rig.set_livery(0)
    for coat:ShaderMaterial in saved:require(coat.get_shader_parameter("paint")==saved[coat],"fragment recoloured")
    if graphics:
        bay.repaint()
        for turn in 3:await RenderingServer.frame_post_draw
        snapshot.free()
    else:
        await process_frame
        snapshot.queue_free()
    var start:=Time.get_ticks_usec()
    rig.set_livery(number)
    print("Reuse ",id," ",number," ",(Time.get_ticks_usec()-start)*.001," ms")

func run(models:PackedStringArray)->void:
    var fleet:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    bay.resize_for(Vector2(1360,850))
    bay.choose_backdrop(2)
    bay.component_lighting()
    for key in models:
        id=key
        if not bay.inspect(api,{"fuel":.75,"loadout":3},id,0,fleet[id],"guide"):quit(4);return
        bay.studio.environment.tonemap_exposure=.64
        var rig:=bay.rig
        if graphics:
            landing=SWEEP.seek(api,id,bay.frame,1.)
            require(not landing.is_empty() and landing.own.gear>.99,"missing arrival pose")
        var controls:=RIG.new()
        root.add_child(controls)
        if not controls.open(id):quit(5);return
        controls.hide()
        var stock:=sheets(rig)
        var other:=sheets(controls)
        require(not stock.is_empty(),"missing albedos")
        var span:=float(fleet[id].length_m)
        var names:=LIB.choices(id)
        require(names.size()==LIB.TITLES[id].size() and names.size()>=3 and names.size()<=LIB.MAX_SLOTS,"incomplete menu")
        var seen:Dictionary={}
        var titles:Dictionary={}
        var visible:Dictionary={}
        var original:PackedByteArray
        for i in names.size():
            number=i
            require(not names[i].is_empty() and not titles.has(names[i]),"duplicate or blank title")
            titles[names[i]]=true
            require(LIB.active(id,{"liveries":{id:i}})==i,"per-model selection")
            var start:=Time.get_ticks_usec()
            rig.set_livery(i)
            var elapsed:=Time.get_ticks_usec()-start
            var pack:=LIB.sheets(id,i)
            var maps:=PackedStringArray()
            for source in pack:maps.append(source+"="+pack[source].resource_name)
            maps.sort()
            var signature:=",".join(maps)
            require(not seen.has(signature),"duplicate set")
            seen[signature]=true
            rig.inspect(5)
            rig.inspect(0)
            rig.pose(bay.frame.own,bay.frame.state.time,bay.frame.state)
            await verify(rig,stock,other)
            print(id," ",i," ",names[i]," load ",elapsed*.001," ms, ",checks," checks")
            if graphics:
                await views(span)
                var proof:=await profile("profile",span)
                if i==0:original=proof
                else:require(original!=proof,"visually identical option")
                var digest:=hash(proof)
                require(not visible.has(digest),"duplicate rendered profile")
                visible[digest]=true
        for invalid in [-1,names.size(),999]:
            rig.set_livery(invalid)
            number=0
            await verify(rig,stock,other)
        if graphics:
            var back:=await profile("restored",span)
            require(back==original,"factory image not restored")
        controls.free()
    if book!=null:book.close()
    bay.free()
    api.close()
    await process_frame
    print("Livery checks ",checks)
    quit(1 if failed else 0)
