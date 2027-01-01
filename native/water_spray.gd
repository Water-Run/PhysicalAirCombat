# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Water thrown up by hulls, engines and wings. The solver sends each sheet with
## its place, its velocity and its mass flow (AircraftSlot::water_jets). Nothing
## in here knows the type of the aircraft, and nothing happens without a sheet.
const GEO=preload("res://geo.gd")
const RIG=preload("res://rig.gd")
const BEAT:=1./40.     # s of flow in one parcel
const PATCH:=.1        # s of wake in one patch of foam
const SPRAY_LIFE:=3.6
const FOAM_LIFE:=42.
# The part of the work of the water that the sheets carry. The rest makes foam.
const CARRIED:=.2

var drops:=MultiMesh.new()
var foam:=MultiMesh.new()
var drop_paint:=ShaderMaterial.new()
var foam_paint:=ShaderMaterial.new()
var capacity:=Vector2i(1600,900)
var written:=Vector2i.ZERO
var anchor:Array=[]     # geographic point that the batches are laid out around
var epoch:=0.
var fed:Dictionary={}   # last beat of every sheet
var clock:=-1.

func open(noise:Texture2D,quality:int)->void:
    name="Water spray"
    capacity=[Vector2i(420,260),Vector2i(1000,600),Vector2i(1600,900)][clampi(quality,0,2)]
    _batch(drops,drop_paint,preload("res://shaders/spray.gdshader"),QuadMesh.new(),capacity.x,-36,noise)
    _batch(foam,foam_paint,preload("res://shaders/sea_foam.gdshader"),PlaneMesh.new(),capacity.y,-41,noise)
    foam.mesh.size=Vector2.ONE
    drop_paint.set_shader_parameter("beat",BEAT)

func _batch(field:MultiMesh,paint:ShaderMaterial,shader:Shader,shape:Mesh,count:int,order:int,noise:Texture2D)->void:
    paint.shader=shader
    paint.render_priority=order
    paint.set_shader_parameter("noise_tex",noise)
    field.mesh=shape
    field.transform_format=MultiMesh.TRANSFORM_3D
    field.use_custom_data=true
    field.instance_count=count
    field.visible_instance_count=0
    var node:=MultiMeshInstance3D.new()
    node.multimesh=field
    node.material_override=paint
    node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    # The shader moves the parcels, so the engine cannot bound them.
    node.custom_aabb=AABB(Vector3.ONE*-6000.,Vector3.ONE*12000.)
    add_child(node)

func reset()->void:
    written=Vector2i.ZERO
    fed.clear()
    anchor=[]
    drops.visible_instance_count=0
    foam.visible_instance_count=0

static func dice(a:int,b:int)->float:
    return float(hash(Vector2i(a,b))&0xffff)/65536.

## Sheets of one aircraft at one record. `who` keeps the aircraft apart.
func feed(who:int,pose:Dictionary,geo:GEO,origin:Vector3,frame:Basis,now:float,wind:Vector3)->void:
    var rows:Array=pose.get("spray",[])
    if rows.is_empty():return
    if anchor.is_empty() or geo.local(anchor).distance_to(origin)>4000.:
        reset()
        anchor=geo.geo(origin)
        epoch=now
    var base:=geo.local(anchor)
    var carrier:=RIG.vec(pose.velocity)
    var level:=origin.y-(float(pose.position[2])-float(pose.waterline))-base.y
    for row in rows:
        var key:=who*1000+int(row[0])
        var at:=origin+frame*RIG.vec(row[1])-base
        var jet:=RIG.vec(row[2])
        var reach:=frame*RIG.vec(row[3])
        var flow:=float(row[4])
        # Water level under this sheet, on the slope of its own wave.
        var local:=level+float(row[5])-float(pose.waterline) if row.size()>5 else level
        _parcels(key,at,jet,reach,flow,carrier,local,now-epoch,wind)
        _patches(key,at,jet,reach,flow,carrier,local,now-epoch)

func _due(key:int,now:float,step:float)->Vector2i:
    var last:=floori(now/step)
    var from:=int(fed.get(key,last-1))
    if last-from>12 or last<from:from=last-1
    fed[key]=last
    return Vector2i(from+1,last)

func _parcels(key:int,at:Vector3,jet:Vector3,reach:Vector3,flow:float,carrier:Vector3,level:float,now:float,wind:Vector3)->void:
    var due:=_due(key,now,BEAT)
    for beat in range(due.x,due.y+1):
        var born:=beat*BEAT
        # Two parcels for each beat break the sheet up along its edge.
        var count:=2 if flow>60. else 1
        for n in count:
            var a:=dice(key*2+n,beat)
            var b:=dice(key*2+n+7919,beat)
            var c:=dice(key*2+n+15101,beat)
            var spot:=at-carrier*(now-born)+reach*(a*2.-1.)
            spot.y=level+.05
            # Ligaments of a torn sheet leave at some angle to each other.
            var v:=jet*(.62+.55*b)+Vector3(c-.5,(a-.5)*.7,b-.5)*jet.length()*.22
            var mass:=flow*BEAT/count
            var radius:=clampf(.5*reach.length(),.18,.9)
            var i:=written.x%capacity.x
            written.x+=1
            drops.set_instance_transform(i,Transform3D(Basis(v,wind,Vector3(radius,mass,a*13.)),spot))
            drops.set_instance_custom_data(i,Color(born,SPRAY_LIFE,level,0.))
    drops.visible_instance_count=mini(written.x,capacity.x)

func _patches(key:int,at:Vector3,jet:Vector3,reach:Vector3,flow:float,carrier:Vector3,level:float,now:float)->void:
    var due:=_due(key+500000,now,PATCH)
    var flat:=Vector3(carrier.x,0.,carrier.z)
    for beat in range(due.x,due.y+1):
        var born:=beat*PATCH
        var spot:=at-carrier*(now-born)
        spot.y=level+.06
        var along:=flat*PATCH*.5
        if along.length()<.3:along=Vector3(reach.x,0.,reach.z).normalized()*.3+Vector3(.01,0.,0.)
        # Work left in the water on each metre of the wake.
        var work:=flow*.5*jet.length_squared()*(1.-CARRIED)/CARRIED*PATCH/maxf(.6,2.*along.length())
        var wide:=clampf(reach.length(),.4,2.5)
        var i:=written.y%capacity.y
        written.y+=1
        foam.set_instance_transform(i,Transform3D(Basis(along,Vector3.UP,Vector3(wide,work,dice(key,beat)*9.)),spot))
        foam.set_instance_custom_data(i,Color(born,FOAM_LIFE,0.,0.))
    foam.visible_instance_count=mini(written.y,capacity.y)

func draw_at(geo:GEO,now:float,day:float,sun:Vector3)->void:
    clock=now
    if anchor.is_empty():return
    position=geo.local(anchor)
    for paint:ShaderMaterial in [drop_paint,foam_paint]:
        paint.set_shader_parameter("clock",now-epoch)
        paint.set_shader_parameter("daylight",day)
    drop_paint.set_shader_parameter("sunward",sun)
