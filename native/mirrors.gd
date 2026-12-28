# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Physical planar reflection. For each mirror the optical camera is the
## observer reflected about its plane. Reframing uses an off-centre frustum.
const MATERIAL=preload("res://shaders/mirror.gdshader")
var panels:Array[Dictionary]=[]
var enabled:=false
var sequence:=0
var dimensions:=Vector2(.107,.048)
var position_adjust:=Vector2.ZERO

func _frame_for(node:Node3D,side:float)->Node3D:
    if node.get_meta("label","")=="mirror support" and node.position.x*side>0.:
        return node
    for child in node.get_children():
        if child is Node3D:
            var target:=_frame_for(child,side)
            if is_instance_valid(target):return target
    return null

func open(id:String) -> void:
    var mig:=id=="MiG-29A"
    for sign_ in [-1.,1.]:
        # The production IDF carries the mirrors on the lifting bow.
        var anchor:=_frame_for(get_parent(),sign_) if id=="F-CK-1A" else null
        var center:=Vector3(.225*sign_,.048 if mig else .035,-.589 if mig else -.542)
        var normal:=((-center).normalized()+Vector3(sign_*.153,-.052,1.).normalized()).normalized()
        var frame:=Basis.looking_at(-normal,Vector3.UP)
        var screen:=MeshInstance3D.new()
        screen.name="Mirror L" if sign_<0 else "Mirror R"
        screen.layers=4
        screen.transform=Transform3D(frame,center)
        var plate:=QuadMesh.new()
        plate.size=dimensions
        screen.mesh=plate
        screen.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        var coating:=ShaderMaterial.new()
        coating.shader=MATERIAL
        screen.material_override=coating
        add_child(screen)
        var support:=MeshInstance3D.new()
        var rod:=CylinderMesh.new()
        rod.top_radius=.005
        rod.bottom_radius=.004
        rod.radial_segments=9
        rod.rings=1
        rod.height=.068 if mig else .079
        var steel:=StandardMaterial3D.new()
        steel.albedo_color=Color("212628")
        steel.metallic=.71
        steel.roughness=.46
        rod.material=steel
        support.layers=4
        support.mesh=rod
        support.position=center+Vector3(0.,.024,-.019)
        support.rotation.x=-.93
        if is_instance_valid(anchor):
            support.free()
        else:add_child(support)
        var vp:=SubViewport.new()
        vp.size=Vector2i(268,120) if OS.has_feature("mobile") else Vector2i(468,210)
        vp.world_3d=get_viewport().world_3d
        vp.render_target_update_mode=SubViewport.UPDATE_DISABLED
        vp.mesh_lod_threshold=4.2
        vp.positional_shadow_atlas_size=0
        add_child(vp)
        var eye:=Camera3D.new()
        eye.cull_mask=1|16
        vp.add_child(eye)
        eye.current=true
        coating.set_shader_parameter("reflection",vp.get_texture())
        panels.append({"mirror":screen,"view":vp,"camera":eye,"material":coating,"rest":frame,"carrier":anchor})
    visible=false

func toggle(value:bool) -> void:
    enabled=value
    visible=value
    for panel in panels:
        panel.material.set_shader_parameter("enabled",enabled)
        if not value:
            panel.view.render_target_update_mode=SubViewport.UPDATE_DISABLED

func reset() -> void:
    position_adjust=Vector2.ZERO
    for panel in panels:panel.mirror.basis=panel.rest

func sync(observer:Camera3D)->void:
    if not enabled or not is_visible_in_tree():return
    sequence+=1
    for i in panels.size():
        var panel:Dictionary=panels[i]
        var surface:MeshInstance3D=panel.mirror
        if is_instance_valid(panel.carrier):
            surface.global_transform=panel.carrier.global_transform.translated_local(Vector3(0.,0.,.014))
        var offset:=surface.to_local(observer.global_position)
        if offset.z<.025 or not observer.is_position_in_frustum(surface.global_position):
            continue
        var lens:Camera3D=panel.camera
        var basis_:Basis=surface.global_basis
        lens.global_transform=Transform3D(Basis(-basis_.x,basis_.y,-basis_.z),
                            surface.to_global(Vector3(offset.x,offset.y,-offset.z)))
        var near_:float=offset.z+.004
        lens.set_frustum(dimensions.y*near_/offset.z,Vector2(offset.x,-offset.y)*near_/offset.z,near_,96000.)
        if sequence<4 or (sequence+i)%2==0:
            panel.view.render_target_update_mode=SubViewport.UPDATE_ONCE
