# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## A magnified optical demonstrator. One unit is the radius of the
## handbook pupil. All surfaces are original explanatory geometry.
const LAB=preload("res://detector_lab.gd")
var dial:Node3D
var elements:MultiMesh
var aperture:StandardMaterial3D
var spots:Array[MeshInstance3D]=[]
var pixel_index:=PackedInt32Array()
var tint:Color
var pattern:=-1
var previous_pixels:=PackedFloat64Array()
var active:=false

func _coat(color:Color,metal:=.25)->StandardMaterial3D:
    var mat:=StandardMaterial3D.new()
    mat.albedo_color=color
    mat.metallic=metal
    mat.roughness=.33
    return mat

func _piece(parent:Node3D,mesh:Mesh,paint:Material,z:float)->MeshInstance3D:
    var part:=MeshInstance3D.new()
    part.mesh=mesh
    part.material_override=paint
    part.position.z=z
    part.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(part)
    return part

func _disk(parent:Node3D,r:float,thick:float,z:float,coat:Material)->MeshInstance3D:
    var mesh:=CylinderMesh.new()
    mesh.height=thick
    mesh.top_radius=r
    mesh.bottom_radius=r
    mesh.radial_segments=56
    mesh.rings=1
    var node:=_piece(parent,mesh,coat,z)
    node.rotation.x=PI*.5
    return node

func _bezel(r:float,thickness:float,z:float,mat:Material)->void:
    var ring:=TorusMesh.new()
    ring.inner_radius=r-thickness
    ring.outer_radius=r+thickness
    ring.rings=64
    ring.ring_segments=8
    _piece(self,ring,mat,z).rotation.x=PI*.5

func _instances(mesh:Mesh,count:int,colored:=false)->MultiMesh:
    var holder:=MultiMeshInstance3D.new()
    var samples:=MultiMesh.new()
    samples.transform_format=MultiMesh.TRANSFORM_3D
    samples.use_colors=colored
    samples.mesh=mesh
    samples.instance_count=count
    holder.multimesh=samples
    holder.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(holder)
    return samples

func _array()->void:
    var pitch:=2./LAB.GRID
    var chip:=BoxMesh.new()
    chip.size=Vector3(.89*pitch,.89*pitch,.046)
    var mat:=StandardMaterial3D.new()
    mat.vertex_color_use_as_albedo=true
    mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    chip.material=mat
    var offsets:=PackedVector3Array()
    for y in LAB.GRID:
        for x in LAB.GRID:
            var pos:=Vector2.ONE-Vector2(x+.5,y+.5)*pitch
            if pos.length_squared()>1.:continue
            pixel_index.append(y*LAB.GRID+x)
            offsets.append(Vector3(pos.x,pos.y,-.045))
    elements=_instances(chip,offsets.size(),true)
    for i in offsets.size():
        elements.set_instance_transform(i,Transform3D(Basis.IDENTITY,offsets[i]))
        elements.set_instance_color(i,Color("192a37"))

func _mask(bands:Array,coat:StandardMaterial3D,metal:Material)->void:
    dial=Node3D.new()
    dial.name="Modulator"
    add_child(dial)
    _disk(self,1.,.032,.015,aperture)
    var surface:=SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    # The bright backing can only be seen through the same open arcs that
    # the C++ sampler integrates. Close each intervening sector with a plate.
    var normal:=Vector3.FORWARD
    for band in bands:
        var slices:=int(band[2])
        for i in slices:
            var from:=float(band[4])+TAU*(i+float(band[3]))/slices
            var to:=float(band[4])+TAU*(i+1.)/slices
            var count:=maxi(5,ceili(20.*(to-from)))
            for j in count:
                var a:=Vector2.from_angle(lerpf(from,to,float(j)/count))
                var b:=Vector2.from_angle(lerpf(from,to,float(j+1)/count))
                var p:Vector2=-a*band[0]
                var q:Vector2=-a*band[1]
                var r:Vector2=-b*band[1]
                var s:Vector2=-b*band[0]
                for point:Vector2 in [p,q,r,p,r,s]:
                    surface.set_normal(normal)
                    surface.add_vertex(Vector3(point.x,point.y,-.049))
    coat.cull_mode=BaseMaterial3D.CULL_DISABLED
    _piece(dial,surface.commit(),coat,0.)
    var hub:=float(bands[0][0])
    _disk(dial,hub,.12,-.032,metal)
    _disk(dial,hub*.56,.14,-.042,coat)

func _radio(metal:Material)->void:
    # A teaching diagram of the illuminated face, with the readout
    # brightness carried by the receiving bars rather than a spinning mask.
    var strip:=BoxMesh.new()
    strip.size=Vector3(.089,1.,.048)
    strip.material=aperture
    var bars:=_instances(strip,13)
    for k in 13:
        var x:float=(k-6)*.143
        var h:=2.*sqrt(1.-x*x)*.94
        bars.set_instance_transform(k,Transform3D(Basis.from_scale(Vector3(1.,h,1.)),Vector3(x,0.,-.032)))
    _bezel(.55,.017,-.066,metal)
    _bezel(.90,.017,-.066,metal)

func build(layout:Dictionary,color:Color)->void:
    name="ReceiverFace"
    pattern=layout.pattern
    tint=color
    var black:=_coat(Color("1b2530"),.45)
    var silver:=_coat(Color("b1bdc7"),.74)
    var brass:=_coat(Color("bf9051"),.65)
    aperture=_coat(tint.darkened(.4))
    aperture.emission_enabled=true
    aperture.emission=tint
    _disk(self,1.16,.26,.152,black)
    _bezel(1.09,.079,-.006,silver)
    _bezel(1.006,.019,-.053,brass)
    var head:=CylinderMesh.new()
    head.height=.045
    head.radial_segments=8
    head.rings=1
    head.top_radius=.039
    head.bottom_radius=.039
    head.material=black
    var fasteners:=_instances(head,12)
    for i in 12:
        var angle:=TAU*i/12.
        fasteners.set_instance_transform(i,Transform3D(Basis(Vector3.RIGHT,PI*.5),
            Vector3(1.094*cos(angle),1.094*sin(angle),-.08)))
    if pattern==6:_array()
    elif pattern in [4,5]:_radio(silver)
    else:_mask(layout.bands,black.duplicate(),silver)
    for hue in ["ffad56","49e3ca"]:
        var spot:=SphereMesh.new()
        spot.radius=float(layout.core)
        spot.height=2.*spot.radius
        spot.radial_segments=16
        spot.rings=6
        var paint:=_coat(Color(hue),0.)
        paint.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
        var point:=_piece(self,spot,paint,-.122)
        point.hide()
        spots.append(point)

func show_sample(lab:LAB)->void:
    if dial:dial.rotation.z=lab.phase
    aperture.emission_energy_multiplier=.06+.77*lab.signal_level
    aperture.albedo_color=tint.darkened(.42 if lab.running() else .86)
    if elements!=null and (previous_pixels!=lab.pixels or active!=lab.running()):
        previous_pixels=lab.pixels
        active=lab.running()
        for k in pixel_index.size():
            var value:=float(lab.pixels[pixel_index[k]]) if active and pixel_index[k]<lab.pixels.size() else 0.
            elements.set_instance_color(k,Color("192a37").lerp(tint,sqrt(value)))
    for k in 2:
        var source:=lab.spot if k==0 else lab.second
        spots[k].visible=lab.illuminated and (k==0 or lab.paired) and source.length_squared()<=1. and lab.source>0.
        spots[k].position=Vector3(-source.x,-source.y,-.122)

# In a recording only the measured centre, voltage and phase are needed.
# Do not synthesize an array image from the true pose of another actor.
func show_frame(meter:Dictionary)->void:
    if dial:dial.rotation.z=float(meter.get("phase",0.))
    var powered:bool=meter.get("active",false)
    aperture.emission_energy_multiplier=.06+.77*float(meter.get("reading",0.))
    aperture.albedo_color=tint.darkened(.42 if powered else .86)
    spots[1].hide()
    var location:Array=meter.get("spot",[])
    spots[0].visible=powered and location.size()==2 and float(meter.get("through",0.))>0.
    if spots[0].visible:spots[0].position=Vector3(-location[0],-location[1],-.122)
