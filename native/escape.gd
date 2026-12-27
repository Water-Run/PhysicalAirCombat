# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Detached meshes are copies of the actual seat, occupant and hood. All
## positions and canopy opening come from the recorded simulation frame.
const RIG=preload("res://rig.gd")
var booster:MeshInstance3D
var flash:OmniLight3D
var hood:Node3D
var seat:Node3D
var drogues:Array[MeshInstance3D]=[]
var bridles:Array[MeshInstance3D]=[]
var person:Node3D
var canopy:=Node3D.new()
var cords:Array[MeshInstance3D]=[]
var trailing:=Vector3.UP
var tracking:=false
var target:=Vector3.ZERO

func _copy(rig:RIG,key:String)->Node3D:
    for part in rig.actuators:
        if part.label!=key:continue
        var branch:Node3D=part.node.duplicate(0)
        branch.visible=true
        branch.transform=Transform3D.IDENTITY
        rig._strip_detached(branch,1)
        add_child(branch)
        return branch
    var dummy:=Node3D.new()
    add_child(dummy)
    return dummy

func _fabric()->void:
    var surface:=SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var wire:=StandardMaterial3D.new()
    wire.albedo_color=Color("d5c7a2")
    var line:=CylinderMesh.new()
    line.top_radius=.006
    line.bottom_radius=.006
    line.radial_segments=5
    line.height=1.
    line.material=wire
    var m:=StandardMaterial3D.new()
    m.vertex_color_use_as_albedo=true
    m.cull_mode=BaseMaterial3D.CULL_DISABLED
    m.roughness=.94
    m.backlight_enabled=true
    m.backlight=Color("716658")
    surface.set_material(m)
    for gore in 24:
        var cord:=MeshInstance3D.new()
        cord.mesh=line
        add_child(cord)
        cords.append(cord)
        for ring in 9:
            for j in 4:
                for mask in [0,2,3,0,3,1]:
                    var u:float=(j+(mask&1))*.25
                    var angle:float=(gore+u)*TAU/24.
                    var t:float=(ring+(mask>>1))/9.
                    var theta:=lerpf(.064,1.42,t)
                    var bulge:=sin(u*PI)*sin(theta)*.163
                    var r:=(3.68+bulge)*sin(theta)
                    var y:=(2.41+bulge)*cos(theta)-.362
                    surface.set_color(Color("bb7046") if gore%6==0 else Color("e5d8b2") if gore%2==0 else Color("d5c69e"))
                    surface.add_vertex(Vector3(r*cos(angle),y,r*sin(angle)))
    surface.index()
    surface.generate_normals()
    var sail:=MeshInstance3D.new()
    sail.mesh=surface.commit()
    canopy.add_child(sail)
    add_child(canopy)
    for i in 2:
        var small:=MeshInstance3D.new()
        small.mesh=sail.mesh
        small.visible=false
        add_child(small)
        drogues.append(small)
        var cable:=MeshInstance3D.new()
        cable.mesh=line
        cable.visible=false
        add_child(cable)
        bridles.append(cable)

func open(rig:RIG)->void:
    hood=_copy(rig,"canopy hinge")
    seat=_copy(rig,"ejection seat")
    person=_copy(rig,"crew member")
    for branch in seat.get_children():
        if branch.get_meta("label","")=="crew member":branch.hide()
    _fabric()
    booster=RIG.exhaust_volume(.116,1.74,4.71)
    # The exhaust volume extends along +Z. Its source follows the seat
    # base through bank, pitch and the initial stabilization transient.
    booster.rotation.x=PI*.5
    booster.position=Vector3(0.,-.79,.04)
    seat.add_child(booster)
    flash=OmniLight3D.new()
    flash.light_color=Color("ffba70")
    flash.omni_range=3.34
    flash.position=booster.position
    seat.add_child(flash)

func _aligned(up:Vector3,right:Vector3)->Basis:
    var forward:=right.cross(up)
    if forward.length_squared()<.0001:forward=Vector3.FORWARD.cross(up)
    return Basis(up.cross(forward).normalized(),up.normalized(),forward.normalized()).orthonormalized()

func present(s:Dictionary,geo:RefCounted)->void:
    visible=s.get("hoodAway",false)
    tracking=false
    if not visible:return
    var attitude:=RIG.orientation(s.angles)
    hood.position=geo.local(s.hood)
    hood.basis=attitude*Basis(Vector3.RIGHT,-.54-float(s.age)*3.1)
    seat.visible=s.launched
    person.visible=s.launched
    canopy.visible=false
    for c in cords:c.visible=false
    for d in drogues:d.visible=false
    for d in bridles:d.visible=false
    if not s.launched:return
    var up:=RIG.vec(s.up)
    var right:=RIG.vec(s.right)
    var flight:=_aligned(up,right)
    var held:bool=not s.released
    var down:bool=int(s.phase) in [6,7]
    var open_ratio:float=clampf(s.inflation,0.,1.)
    var vel:=RIG.vec(s.speed)
    trailing=Vector3.UP if vel.length()<.1 else (-vel.normalized()+Vector3.UP*(.04+open_ratio*1.4)).normalized()
    var upright:=_aligned(Vector3.UP,right)
    var life:Basis=flight if held else upright
    seat.position=geo.local(s.chair)+up*.37
    seat.basis=flight if held else flight*Basis(Vector3.RIGHT,(s.chairTime-.45)*1.77)
    var fill:=float(s.get("drogue",0.)) if held and not down else 0.
    if fill>.005:
        var count:=clampi(int(s.get("stabilizers",1)),1,2)
        var aft:=_aligned(trailing,right)
        for i in count:
            var lateral:=0. if count==1 else (-1. if i==0 else 1.)
            var anchor:=seat.position+flight*Vector3(lateral*.21,.15,.18)
            var end:=trailing*(.53+1.76*fill)+aft.x*lateral*.96*fill
            var size_:float=fill*(.16 if count==1 else .116)
            drogues[i].visible=true
            drogues[i].position=anchor+end
            drogues[i].basis=aft.scaled_local(Vector3.ONE*size_)
            bridles[i].visible=true
            bridles[i].position=anchor+end*.5
            bridles[i].basis=Basis(Quaternion(Vector3.UP,end.normalized())).scaled_local(Vector3(1.,end.length(),1.))
    var power:=float(s.get("boost",0.)) if held and not down else 0.
    booster.visible=power>.001
    flash.light_energy=power*4.1
    if booster.visible:
        booster.set_instance_shader_parameter("level",power)
        booster.set_instance_shader_parameter("clock_s",float(s.chairTime))
        booster.set_instance_shader_parameter("rotor",.93)
    person.position=geo.local(s.person)+life.y*.37
    person.basis=life
    target=person.position+Vector3.UP*open_ratio*(1.8 if not down else 0.)
    tracking=true
    if down:
        person.basis=upright*Basis(Vector3.RIGHT,1.37 if int(s.phase)==7 else -.29)
        person.position.y-=.4
        return
    if held or open_ratio<.001:return
    canopy.visible=true
    canopy.position=person.position+trailing*float(s.line)*.85
    var radius:=sqrt(float(s.get("canopyArea",41.))/41.)
    canopy.basis=_aligned(trailing,right).scaled_local(Vector3(open_ratio,.83+.17*open_ratio,open_ratio)*radius)
    for i in cords.size():
        var c:=cords[i]
        var a:=i*TAU/cords.size()
        var low:=person.position+life*Vector3(.175*signf(cos(a)),-.157,.046)
        var top:=canopy.transform*Vector3(3.64*cos(a),0.,3.64*sin(a))
        var delta:=top-low
        c.visible=true
        c.position=(low+top)*.5
        c.basis=Basis(Quaternion(Vector3.UP,delta.normalized())).scaled_local(Vector3(1.,delta.length(),1.))
