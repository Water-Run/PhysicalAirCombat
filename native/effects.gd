# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D

const GEO=preload("res://geo.gd")
const RIG=preload("res://rig.gd")
const WAKE=preload("res://shaders/wake.gdshader")
const PUFF=preload("res://shaders/puff.gdshader")

var fragments:Dictionary={}
var sources:Dictionary={}
var tracks:Dictionary={}
var clouds:Array=[]
var wake_material:=ShaderMaterial.new()
var cloud_material:=ShaderMaterial.new()
var ribbons:=ImmediateMesh.new()
var strip_node:=MeshInstance3D.new()
var clock:=-1.
var last_event:=-1
var visual_limit:=112
var debris_mat:=StandardMaterial3D.new()
var flare_mat:=StandardMaterial3D.new()
var bolt_mat:=StandardMaterial3D.new()
var hazard:=OmniLight3D.new()
var flash:Dictionary={}
var last_flame:Dictionary={}
var quality:=2
var fragments_batch:=MultiMeshInstance3D.new()
var breakup_field:=MultiMesh.new()
var blast_gas:=ShaderMaterial.new()
var blasts:Dictionary={}

func open(noise_:Texture2D,performance:int,volume:Texture3D=null)->void:
    quality=performance
    visual_limit=40 if performance==0 else 164
    wake_material.shader=WAKE
    wake_material.set_shader_parameter("noise_tex",noise_)
    wake_material.render_priority=-37
    cloud_material.shader=PUFF
    cloud_material.set_shader_parameter("noise_tex",noise_)
    cloud_material.render_priority=-38
    strip_node.mesh=ribbons
    strip_node.name="Vortex sheets"
    strip_node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    strip_node.extra_cull_margin=53.
    add_child(strip_node)
    debris_mat.albedo_color=Color("88857d")
    debris_mat.roughness=.651
    debris_mat.metallic=.42
    flare_mat.albedo_color=Color("ffd38a")
    flare_mat.emission_enabled=true
    flare_mat.emission=Color("ffd797")
    flare_mat.emission_energy_multiplier=12.
    bolt_mat.albedo_color=Color("fff7cf")
    bolt_mat.emission_enabled=true
    bolt_mat.emission=Color("ff8535")
    bolt_mat.emission_energy_multiplier=5.9
    hazard.light_color=Color("ff9235")
    hazard.omni_range=52.
    hazard.light_energy=0.
    add_child(hazard)
    var skin:=ShaderMaterial.new()
    skin.shader=preload("res://shaders/fragment.gdshader")
    var sheet:=BoxMesh.new()
    sheet.size=Vector3.ONE*2.
    sheet.subdivide_width=3
    sheet.subdivide_depth=3
    sheet.material=skin
    breakup_field.mesh=sheet
    breakup_field.transform_format=MultiMesh.TRANSFORM_3D
    breakup_field.use_custom_data=true
    fragments_batch.multimesh=breakup_field
    fragments_batch.name="Material fragments"
    fragments_batch.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if quality==0 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    add_child(fragments_batch)
    blast_gas.shader=preload("res://shaders/fireball.gdshader")
    blast_gas.set_shader_parameter("eddies",volume)
    blast_gas.set_shader_parameter("samples",14 if quality==0 else 23 if quality==1 else 34)
    blast_gas.render_priority=-33

func _shatter(packet:Dictionary,geo:GEO)->void:
    var seen:={}
    var data:PackedFloat32Array=packet.get("shards",PackedFloat32Array())
    for group in packet.get("wreckage",[]):
        var key:=int(group.id)
        var t:=float(group.age)
        if group.has("instances"):
            data.append_array(PackedFloat32Array(group.instances))
        if t>14.75 or float(group.work)<110000.:continue
        seen[key]=true
        if not blasts.has(key):
            var item:=MeshInstance3D.new()
            item.mesh=BoxMesh.new()
            item.material_override=blast_gas
            item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            add_child(item)
            blasts[key]=item
        var wet:=bool(group.wet)
        var fuel:=-1. if wet else clampf(sqrt(float(group.fuel)/2060.),0.,1.)
        var level:=clampf(pow(float(group.work)*.000000015,.256),.14,1.92)
        var radius:=(4.15+maxf(0.,fuel)*14.47+minf(t,6.)*1.37)*(1.-exp(-6.54*t))*level
        radius=maxf(.61,radius*(1.28 if wet else 1.))
        var gas:MeshInstance3D=blasts[key]
        gas.position=geo.local(group.at)+Vector3(t*1.67,radius*.278+t*(.62+maxf(.13,fuel)*1.98),-t*.67)
        gas.scale=Vector3.ONE*radius*2.06
        gas.set_instance_shader_parameter("plume",Vector4(t,radius,fuel,float(key%44)*.0751))
        if fuel>0. and t<1.04:
            var brightness:=level*fuel*471.*exp(-t*4.8)
            if brightness>hazard.light_energy:
                hazard.position=gas.position
                hazard.light_energy=brightness
                hazard.omni_range=radius*4.1
    for key in blasts.keys():
        if not seen.has(key):
            blasts[key].queue_free()
            blasts.erase(key)
    if flash.is_empty() and hazard.light_energy>0.:
        hazard.light_energy=maxf(0.,hazard.light_energy*.796-.08)
    var count:=data.size()>>4
    if count!=breakup_field.instance_count:breakup_field.instance_count=count
    if count:breakup_field.buffer=data

func _part(d:Dictionary,aircraft:Dictionary) -> Node3D:
    var group:=Node3D.new()
    group.name="Fragment_%d"%int(d.serial)
    add_child(group)
    var item:Node3D
    if aircraft.has(int(d.owner)) and d.part>=0:
        item=aircraft[int(d.owner)].fragment(int(d.part))
    if item!=null:
        item.position-=RIG.vec(d.get("pivot",[0,0,0]))
    else:
        item=MeshInstance3D.new()
        var rock:=BoxMesh.new()
        rock.size=RIG.vec(d.half)*2.
        rock.material=debris_mat
        item.mesh=rock
    group.add_child(item)
    return group

func _pieces(packet:Dictionary,geo:GEO,collection:Dictionary) -> void:
    var seen:={}
    for d in packet.debris:
        var key:=int(d.serial)
        if not fragments.has(key):
            fragments[key]=_part(d,collection)
        seen[key]=true
        var node:Node3D=fragments[key]
        node.position=geo.local(d.position)
        node.basis=Basis.from_euler(RIG.vec(d.angles))
    for key in fragments.keys():
        if not seen.has(key):
            fragments[key].queue_free()
            fragments.erase(key)

func _sample(key:String,start:Array,half:float,strength:float,tint:Color,max_age:float,min_interval:float) -> void:
    if not tracks.has(key):tracks[key]={"points":[],"life":max_age,"time":-100.}
    var track:Dictionary=tracks[key]
    var points:Array=track.points
    if clock-track.time<min_interval:return
    points.append([start,clock,half,strength,tint])
    track.time=clock
    if points.size()>450:points.pop_front()

func _stream(geo:GEO,view:Camera3D)->void:
    ribbons.clear_surfaces()
    wake_material.set_shader_parameter("seconds",clock)
    for key in tracks.keys():
        var path:Dictionary=tracks[key]
        var points:Array=path.points
        while points.size()>0 and clock-points[0][1]>path.life:
            points.pop_front()
        if points.is_empty():
            tracks.erase(key)
            continue
        if points.size()<2:continue
        ribbons.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP,wake_material)
        var prior:=Vector3.ZERO
        var tangent:=Vector3.RIGHT
        for i in points.size():
            var point:Array=points[i]
            var age:float=clock-point[1]
            var t:float=age/path.life
            var pos:=geo.local(point[0])
            pos+=Vector3(-1.8,.568,.91)*age
            if i==0:prior=pos-(geo.local(points[1][0])-pos)
            var ray:Vector3=(pos-view.position).normalized()
            var side:Vector3=(pos-prior).cross(ray).normalized()
            if side.length_squared()<.69:side=tangent
            if side.dot(tangent)<0.:side=-side
            tangent=side
            prior=pos
            var radius:float=point[2]*(1.+t*7.43)
            var color:Color=point[4]
            color.a=point[3]*(1.-t)*(1.-t)*smoothstep(.006,.092,t+.017)
            for j in 2:
                ribbons.surface_set_color(color)
                ribbons.surface_set_uv(Vector2(j,point[1]*7.5))
                ribbons.surface_add_vertex(pos+side*(radius*(2.*j-1.)))
        ribbons.surface_end()

func _air(geo:GEO,actor:RIG,s:Dictionary,pose_:Dictionary) -> void:
    var flow:=smoothstep(7.,18.4,absf(s.alpha))*.79+smoothstep(2.23,6.21,absf(s.nz))*.65
    flow*=smoothstep(2200.,8500.,s.qbar)
    var ambient:float=s.get("humidity",.58)
    var local_cloud:=smoothstep(.55,.98,ambient+.084*flow)
    flow*=local_cloud
    var origin:=actor.position
    var frame:=actor.basis
    var wing:=5.616 if actor.mig else 4.06
    for i in 2:
        var sign_:float=1. if i else -1.
        var side:=sign_*wing
        var tip:=origin+frame*Vector3(side,-.168+pose_.flex[i][0],2.53 if actor.mig else 1.52)
        if flow>.09 and not s.wow:
            _sample("tip%d"%i,geo.geo(tip),.048,minf(.69,flow*.585),Color(.862,.9,.94),1.168,.012)
        var wake:=flow
        if wake>.12 and not s.wow:
            for j in 4:
                var x:=.24+.138*j
                var v:=origin+frame*Vector3(side*x,.267-(.21*x)+pose_.flex[i][0]*x*x,
                    (-2.86 if actor.mig else -1.28)+x*3.14)
                _sample("sheet%d_%d"%[i,j],geo.geo(v),.318+.057*j,minf(.37,wake*.234),
                    Color(.912,.928,.96),clampf(7.1/maxf(71.,s.tas),.019,.092),.004)
        if s.altitude>7540. and i<s.engines.size() and s.engines[i].flow>1.:
            var tail:=origin+frame*Vector3(sign_*.88 if actor.mig else 0.,-.11,6.6)
            _sample("ice%d"%i,geo.geo(tail),1.24,smoothstep(7540.,9840.,s.altitude)*.85,
                Color(.86,.892,.936),12.,.06)
    if pose_.get("water",false) and s.tas>4.:
        var rush:=smoothstep(4.,92.,s.tas)
        for side in [-1.,1.]:
            var foam:=origin+frame*Vector3(side*(1.16+2.7*rush),0.,1.53)
            foam.y=origin.y-float(s.agl)+.135
            _sample("foam"+str(side),geo.geo(foam),.21+1.2*rush,.41+.34*rush,Color("cddfe9"),1.76,.036)
    if not pose_.get("water",false) and s.wow and s.brake>.18 and s.cas>26.:
        for side in [-1,1]:
            var tire:=origin+frame*Vector3(side*(1.55 if actor.mig else 1.855),-.98*s.agl,.8)
            _sample("brake%d"%side,geo.geo(tire),.256,.47*s.brake,Color(.424,.415,.408),1.95,.024)
func _combustion(p:Dictionary,geo:GEO)->void:
    var frame:=RIG.orientation(p.angles)
    var origin:=geo.local(p.position)
    var velocity:=RIG.vec(p.velocity)
    for hit in p.damage:
        if hit.detached:continue
        var fire:=float(hit.get("fire",0.))
        var fuel:=float(hit.get("mist",0.))
        if maxf(fire,fuel)<.007:continue
        var local:=RIG.vec(hit.get("breach",hit.get("center",[0.,0.,0.])))
        var site:=geo.geo(origin+frame*local)
        var id:="fire%d-%d"%[p.slot,hit.id]
        if fire>.018:
            _sample(id,site,.49+.71*fire,minf(.93,.48+fire),Color("322f2e"),3.79,.022)
            var t:=floori(clock*40.)
            if int(last_flame.get(id,-1))==t:continue
            last_flame[id]=t
            var depth:=minf(.38,.083+3.4/maxf(8.,velocity.length()))
            _cloud(site,velocity*.68+Vector3.UP*1.4,1.13+2.6*fire,depth,1.16*sqrt(fire),float((t*119+int(hit.id))%87)/14.)
        elif fuel>.04:
            _sample(id,site,.19+.35*fuel,.47*fuel,Color("c4bab0"),1.17,.018)

func _cloud(center:Array,velocity:Vector3,diameter:float,duration:float,heat:float,random:float)->void:
    if clouds.size()>=visual_limit:return
    var mesh:=MeshInstance3D.new()
    var quad:=QuadMesh.new()
    quad.size=Vector2.ONE
    mesh.mesh=quad
    mesh.material_override=cloud_material
    mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    mesh.extra_cull_margin=diameter*2.
    add_child(mesh)
    clouds.append({"origin":center,"vel":velocity,"diameter":diameter,"age":0.,"life":duration,
        "heat":heat,"seed":random,"node":mesh})

func _event(e:Dictionary,packet:Dictionary) -> void:
    var intensity:=0.
    var hot:=0.
    match e.key:
        "proximity","direct","surface":
            intensity=1.12 if e.weapon!=1 else .17
            hot=1.25
        "structure","bridge":
            intensity=clampf(absf(e.value)*.019,.27,1.67)
            hot=.093
        "eject","canopy_release","seat_release":
            intensity=.113 if e.key=="eject" else .061
            hot=.286 if e.key=="eject" else .03
        "inert_contact":
            intensity=.231
            hot=.068
        "impact","collision":
            var energy:=float(packet.state.contactEnergy) if e.actor==packet.slot else .0
            intensity=clampf(sqrt(energy*.000000288)+absf(e.value)*.032,.44,2.7)
            hot=.16 if energy<1.3e6 else .43
        "water","water_fragment":
            intensity=clampf(.145+absf(e.value)*.111,.14,1.45)
        "part_impact":
            intensity=clampf(sqrt(maxf(0.,e.value)*.00000013),.18,1.26)
            hot=.124
        "touchdown":
            if e.value<.68:return
            intensity=clampf(e.value/12.,.14,.48)
        "scrape","separation":intensity=.235;hot=.126
        "gun":intensity=.043;hot=1.72
        "release":intensity=.128;hot=1.28
        _:return
    var rng:=RandomNumberGenerator.new()
    rng.seed=int(e.tick)*71+int(e.actor)+518
    for i in clampi(int(intensity*18.),3,37):
        var v:=Vector3(rng.randf_range(-1.,1.),rng.randf_range(-.18,1.),rng.randf_range(-1.,1.))
        var speed:=rng.randf_range(4.69,21.7)*intensity
        var life:float=rng.randf_range(1.63,5.2)*sqrt(intensity)
        if e.key=="gun":life=.091
        _cloud(e.position,v*speed,rng.randf_range(5.,17.6)*intensity,life,hot,rng.randf()*5.)
    if hot>.78:
        flash={"p":e.position,"at":clock,"level":intensity}

func _particles(geo:GEO,dt:float)->void:
    for i in range(clouds.size()-1,-1,-1):
        var p:Dictionary=clouds[i]
        p.age+=dt
        if p.age>=p.life:
            p.node.queue_free()
            clouds.remove_at(i)
            continue
        var t:float=p.age/p.life
        var shift:Vector3=p.vel*(1.-exp(-p.age*1.53))*.66
        shift.y+=p.age*(1.18+p.heat)*.87
        p.node.position=geo.local(p.origin)+shift
        var scale_:float=p.diameter*(.113+.927*sqrt(t)+.43*(1.-exp(-11.*p.age)))
        p.node.set_instance_shader_parameter("timing",Vector4(t,scale_,p.heat,p.seed))
    if not flash.is_empty():
        hazard.position=geo.local(flash.p)
        hazard.light_energy=flash.level*183.*exp(-maxf(.0,clock-flash.at)*10.32)
        if clock-flash.at>1.3:
            flash.clear()
            hazard.light_energy=0.

func _moving(packet:Dictionary,geo:GEO)->void:
    var seen:={}
    for entry in packet.objects:
        var id:=int(entry.id)
        var tracer:bool=entry.type==1
        if not sources.has(id):
            var node:Node3D
            if tracer:
                var trail:=MeshInstance3D.new()
                var mesh:=CapsuleMesh.new()
                mesh.radius=.031
                mesh.height=5.6
                mesh.radial_segments=8
                mesh.rings=2
                mesh.material=bolt_mat
                trail.mesh=mesh
                node=trail
            else:
                node=RIG.component(int(entry.type))
                var jet:=MeshInstance3D.new()
                jet.name="Burn"
                var tip:=SphereMesh.new()
                tip.radius=.071
                tip.height=.142
                tip.radial_segments=10
                tip.rings=5
                var coat:=StandardMaterial3D.new()
                coat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
                coat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
                coat.albedo_color=Color(2.92,1.39,.42,.81)
                tip.material=coat
                jet.mesh=tip
                jet.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                node.add_child(jet)
            sources[id]=node
            add_child(node)
        var item:Node3D=sources[id]
        seen[id]=true
        var velocity:=RIG.vec(entry.velocity)
        if entry.get("attached",-1)>=0:velocity=RIG.vec(entry.axis)*2.
        item.position=geo.local(entry.position)
        if velocity.length()>1.:
            item.basis=Basis(Quaternion(Vector3.UP if tracer else Vector3.FORWARD,velocity.normalized()))
        if not tracer:
            var power:=float(entry.get("power",0.))
            var smoke:=float(entry.get("smoke",0.))
            var jet:MeshInstance3D=item.get_node("Burn")
            var length_:float=[0.,0.,1.43,1.43,1.047,1.445,1.83,1.989,.92,1.06,1.366,1.39,1.412][int(entry.type)]
            var half:=(.514+.25*sin(clock*199.+id))*power
            jet.visible=power>.005
            jet.scale.z=maxf(.01,half/.071)
            jet.position.z=length_+half*.96
            if smoke>.01:
                _sample("object"+str(id),geo.geo(item.position+item.basis.z*length_),.135+.133*smoke,
                    .72*smoke,Color(.78,.814,.85),1.71+smoke*3.9,.023)
    var i:=0
    for lure in packet.decoys:
        var id:=-100-i
        i+=1
        if not sources.has(id):
            var node:=MeshInstance3D.new()
            var dot:=SphereMesh.new()
            dot.radius=.138
            dot.height=.276
            dot.radial_segments=10
            dot.rings=4
            node.mesh=dot
            add_child(node)
            sources[id]=node
        seen[id]=true
        sources[id].position=geo.local(lure.position)
        sources[id].material_override=flare_mat if lure.hot else debris_mat
        if lure.hot:
            _sample("flare"+str(id),lure.position,.17,.643,Color(.71,.717,.727),2.87,.021)
    for id in sources.keys():
        if seen.has(id):continue
        sources[id].queue_free()
        sources.erase(id)

func sync(packet:Dictionary,geo:GEO,aircraft:Dictionary,actor:RIG,view:Camera3D,dt:float)->void:
    var next:float=packet.tick/120.
    if next<clock:
        last_event=-1
        tracks.clear()
    clock=next
    var newest:=last_event
    for e in packet.events:
        if int(e.tick)>last_event:_event(e,packet)
        newest=maxi(newest,int(e.tick))
    last_event=newest
    _pieces(packet,geo,aircraft)
    _moving(packet,geo)
    for subject in aircraft.values():
        if subject.visible and not subject.last_pose.is_empty():_combustion(subject.last_pose,geo)
    if int(packet.own.end)==0:
        _air(geo,actor,packet.state,packet.own)
    _stream(geo,view)
    _particles(geo,dt)
    _shatter(packet,geo)
