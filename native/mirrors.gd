# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Reflect the current eye through each actual pane. Its carrier may be
## fixed to the arch or ride on the moving hood. The back remains visible
## when folded; there is no separate user-controlled reflection state.
# The pilot looks out from a cut-away shell. Rear views need the intact
# airframe, including its separate duct lighting channel.
const HULL_LAYER:=1<<5
const DUCT_LAYER:=1<<6
const REFLECTION_ONLY:=HULL_LAYER|DUCT_LAYER
const MATERIAL=preload("res://shaders/mirror.gdshader")
const LEGACY:=["MiG-29A","F-20","J-7G","F-15C"]
const FRAMES:={
    "Su-15TM":["centre mirror",Vector2(.131,.056),.0105],
    "F-CK-1A":["mirror support",Vector2(.106,.046),.013],
    "Mirage-2000-5":["mirror support",Vector2(.088,.048),.014],
    "J-8I":["mirror housing",Vector2(.113,.044),.012],
    "Lightning-F6":["mirror",Vector2(.098,.034),.027],
    "J-10A":["canopy mirror",Vector2(.110,.043),.011]}
var panels:Array[Dictionary]=[]
var folded:=false
var travel:=0.
var sequence:=0

static func fitted(id:String)->bool:
    return id in LEGACY or FRAMES.has(id)

func _frame_for(node:Node3D,side:float,tag:String)->Node3D:
    if node.get_meta("label","")==tag and (side==0. or node.position.x*side>0.):
        return node
    for child in node.get_children():
        if child is Node3D:
            var target:=_frame_for(child,side,tag)
            if is_instance_valid(target):return target
    return null

func _bracket(sign_:float,mig:bool)->Node3D:
    # Early meshes have only a painted canopy rail. Its centre and the
    # pair of mechanical hinge points use the original pilot coordinates.
    var centre:=Vector3(.225*sign_,.048 if mig else .035,-.589 if mig else -.542)
    var normal:=((-centre).normalized()+Vector3(sign_*(.397 if mig else .378),-.019,1.).normalized()).normalized()
    var frame:=Basis.looking_at(-normal,Vector3.UP)
    var carrier:=Node3D.new()
    carrier.transform=Transform3D(frame,centre)
    add_child(carrier)
    var paint:=StandardMaterial3D.new()
    paint.albedo_color=Color("212628")
    paint.metallic=.52
    paint.roughness=.46
    var backing:=BoxMesh.new()
    backing.size=Vector3(.113,.055,.011)
    backing.material=paint
    var shell:=MeshInstance3D.new()
    shell.mesh=backing
    shell.layers=4
    shell.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    carrier.add_child(shell)
    var support:=MeshInstance3D.new()
    var rod:=CylinderMesh.new()
    rod.top_radius=.005
    rod.bottom_radius=.004
    rod.radial_segments=9
    rod.rings=1
    rod.height=.068 if mig else .079
    rod.material=paint
    support.layers=4
    support.mesh=rod
    support.position=centre+Vector3(0.,.049,-.019)
    support.rotation.x=-.61
    add_child(support)
    return carrier

func open(id:String)->void:
    if not panels.is_empty():return
    var spec:Array=FRAMES.get(id,["",Vector2(.107,.048),.0061])
    var positions:=[0.] if id=="Su-15TM" else [-1.,1.]
    for side in positions:
        var carrier:=_bracket(side,id=="MiG-29A") if id in LEGACY else _frame_for(get_parent(),side,spec[0]) if FRAMES.has(id) else null
        if not is_instance_valid(carrier):continue
        var dimensions:Vector2=spec[1]
        var z:float=spec[2]
        var pivot:=Vector3.UP*(dimensions.y*.5+.002)
        var relay:=Vector3.ZERO
        var mechanism:Variant=carrier.get_meta("motion",{})
        if mechanism is Dictionary and mechanism.has("aperture"):
            var aperture:Array=mechanism.aperture
            dimensions=Vector2(aperture[0],aperture[1])
            z=float(mechanism.get("surface_z",z))
            if mechanism.has("relay_m"):
                var delta:Array=mechanism.relay_m
                relay=Vector3(delta[0],delta[1],delta[2])
            if mechanism.has("hinge"):
                var xyz:Array=mechanism.hinge
                pivot=Vector3(xyz[0],xyz[1],xyz[2])
        # On the moving canopies trim the whole bracket about its own
        # mechanical hinge. Keep the position and normal on the same plane.
        if side!=0. and id not in LEGACY and relay.is_zero_approx():
            var deck:=get_parent_node_3d()
            var at:=deck.to_local(carrier.global_position)
            var ray:=Vector3(side*.368,-.012,1.).normalized()
            var normal:=((-at).normalized()+ray).normalized()
            var old_pin:=carrier.to_global(pivot)
            var target:=deck.global_basis.orthonormalized()*Basis.looking_at(-normal,Vector3.UP)
            carrier.global_basis=target
            carrier.global_position+=old_pin-carrier.to_global(pivot)
        var screen:=MeshInstance3D.new()
        screen.name="Mirror" if side==0 else "Mirror L" if side<0 else "Mirror R"
        screen.layers=4
        var plate:=QuadMesh.new()
        plate.size=dimensions
        screen.mesh=plate
        screen.position.z=z
        screen.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        var coating:=ShaderMaterial.new()
        coating.shader=MATERIAL
        screen.material_override=coating
        carrier.add_child(screen)
        var vp:=SubViewport.new()
        var width:=256 if OS.has_feature("mobile") else 432
        vp.size=Vector2i(width,roundi(width*dimensions.y/dimensions.x))
        vp.world_3d=get_viewport().world_3d
        vp.render_target_update_mode=SubViewport.UPDATE_DISABLED
        vp.mesh_lod_threshold=4.2
        vp.positional_shadow_atlas_size=0
        add_child(vp)
        var eye:=Camera3D.new()
        eye.cull_mask=1|16|REFLECTION_ONLY
        vp.add_child(eye)
        eye.current=true
        coating.set_shader_parameter("reflection",vp.get_texture())
        panels.append({"mirror":screen,"view":vp,"camera":eye,"rest":carrier.transform,
            "carrier":carrier,"dimensions":dimensions,"hinge":pivot,"relay":relay,"was_visible":false})

func set_folded(value:bool)->void:
    folded=value
    sequence=0

func reset()->void:
    set_folded(false)

func sync(observer:Camera3D,dt:float)->void:
    if panels.is_empty():return
    var old:=travel
    travel=move_toward(travel,1. if folded else 0.,clampf(dt,0.,.09)*2.85)
    sequence+=1
    for i in panels.size():
        var panel:Dictionary=panels[i]
        var surface:MeshInstance3D=panel.mirror
        var dimensions:Vector2=panel.dimensions
        if old!=travel:
            var hinge:Vector3=panel.hinge
            var turn:=Basis(Vector3.RIGHT,-2.19*smoothstep(.0,1.,travel))
            panel.carrier.transform=panel.rest*Transform3D(turn,hinge-turn*hinge)
        var offset:=surface.to_local(observer.global_position)
        if not surface.is_visible_in_tree() or offset.z<.022 or not observer.is_position_in_frustum(surface.global_position):
            panel.was_visible=false
            continue
        var lens:Camera3D=panel.camera
        var basis_:Basis=surface.global_basis.orthonormalized()
        lens.global_transform=Transform3D(Basis(-basis_.x,basis_.y,-basis_.z),
                            surface.to_global(Vector3(offset.x,offset.y,-offset.z)))
        if panel.relay!=Vector3.ZERO:
            lens.global_position+=panel.carrier.get_parent_node_3d().global_basis*panel.relay
        var near_:=offset.z+.004
        lens.set_frustum(dimensions.y*near_/offset.z,Vector2(offset.x,-offset.y)*near_/offset.z,near_,96000.)
        if not panel.was_visible or old!=travel or sequence<4 or (sequence+i)%2==0:
            panel.view.render_target_update_mode=SubViewport.UPDATE_ONCE
        panel.was_visible=true
