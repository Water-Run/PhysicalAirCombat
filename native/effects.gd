# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D

const GEO=preload("res://geo.gd")
const RIG=preload("res://rig.gd")
const DRIVE=preload("res://store_drive.gd")
const WAKE=preload("res://shaders/wake.gdshader")
const PUFF=preload("res://shaders/puff.gdshader")

var fragments:Dictionary={}
var sources:Dictionary={}
var tracks:Dictionary={}
var clouds:Array=[]
var rings:Array=[]
var wake_material:=ShaderMaterial.new()
var motor_material:=ShaderMaterial.new()
var cloud_material:=ShaderMaterial.new()
var pressure_sheet:=MeshInstance3D.new()
var pressure_mat:=ShaderMaterial.new()
var mist:=MeshInstance3D.new()
var mist_mat:=ShaderMaterial.new()
var daylight:=1.
var sunward:=Vector3.UP
var ribbons:=ImmediateMesh.new()
var strip_node:=MeshInstance3D.new()
var clock:=-1.
var last_event:=-1
var visual_limit:=112
var debris_mat:=StandardMaterial3D.new()
var flare_mat:=StandardMaterial3D.new()
var bolt_mat:=StandardMaterial3D.new()
var hazard:=OmniLight3D.new()
var bursts:Array=[]
var weapon_sparks:=preload("res://weapon_sparks.gd").new()
var sea:=preload("res://water_spray.gd").new()
var sprites:=MultiMesh.new()
var sprite_node:MultiMeshInstance3D
var pressure_pa:=101325.
var sound_mps:=340.
var rain_mm_h:=0.
var quality:=2
var fragments_batch:=MultiMeshInstance3D.new()
var breakup_field:=MultiMesh.new()
var blast_gas:=ShaderMaterial.new()
var blasts:Dictionary={}
var fuel_volumes:Dictionary={}
var active_fuel:Dictionary={}

func open(noise_:Texture2D,performance:int,volume:Texture3D=null)->void:
    quality=performance
    visual_limit=40 if performance==0 else 164
    motor_material.shader=preload("res://shaders/exhaust.gdshader")
    motor_material.set_shader_parameter("turbulent",noise_)
    motor_material.render_priority=-35
    var front:=PlaneMesh.new()
    front.subdivide_width=95
    front.subdivide_depth=15
    pressure_mat.shader=preload("res://shaders/pressure_front.gdshader")
    pressure_mat.set_shader_parameter("texture_air",noise_)
    pressure_mat.render_priority=-40
    pressure_sheet.name="Transonic pressure front"
    pressure_sheet.mesh=front
    pressure_sheet.material_override=pressure_mat
    pressure_sheet.custom_aabb=AABB(Vector3(-1.,-1.,-.1),Vector3(2.,2.,5.))
    pressure_sheet.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    pressure_sheet.visible=false
    add_child(pressure_sheet)
    mist_mat.shader=preload("res://shaders/condensation.gdshader")
    mist_mat.set_shader_parameter("eddies",volume)
    mist_mat.set_shader_parameter("samples",[14,22,30][clampi(performance,0,2)])
    mist_mat.render_priority=-39
    mist.name="Transonic condensation"
    mist.mesh=BoxMesh.new()
    mist.material_override=mist_mat
    mist.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    mist.visible=false
    add_child(mist)
    wake_material.shader=WAKE
    wake_material.set_shader_parameter("noise_tex",noise_)
    wake_material.render_priority=-37
    cloud_material.shader=PUFF
    cloud_material.set_shader_parameter("noise_tex",noise_)
    cloud_material.render_priority=-38
    sprites.mesh=QuadMesh.new()
    sprites.transform_format=MultiMesh.TRANSFORM_3D
    sprites.use_custom_data=true
    sprites.use_colors=true
    sprites.instance_count=visual_limit
    sprites.visible_instance_count=0
    sprite_node=MultiMeshInstance3D.new()
    sprite_node.multimesh=sprites
    sprite_node.material_override=cloud_material
    sprite_node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    sprite_node.extra_cull_margin=24.
    add_child(sprite_node)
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
    add_child(weapon_sparks)
    sea.open(noise_,performance)
    add_child(sea)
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
        if group.get("rangeOnly",false):continue
        var key:=int(group.id)
        var t:=float(group.age)
        if group.has("instances"):
            data.append_array(PackedFloat32Array(group.instances))
        # Dry airborne debris cannot entrain soil. A fuel inventory
        # alone is insufficient to light the fire volume.
        var thermal:=maxf(0.,float(group.get("hotGasKg",0.)))
        var impact:bool=group.wet or group.get("groundContact",false)
        if t>14.75 or (thermal<.001 and (not impact or float(group.work)<110000.)):continue
        seen[key]=true
        if not blasts.has(key):
            var item:=MeshInstance3D.new()
            item.mesh=BoxMesh.new()
            item.material_override=blast_gas
            item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            add_child(item)
            blasts[key]=item
        var wet:=bool(group.wet)
        var work:=maxf(0.,float(group.work))
        var heat:=1.-exp(-sqrt(thermal)*.55)
        var fuel:=-1. if wet else heat
        var level:=clampf(pow(work*.000000015,.256),.14,1.92)
        var radius:=(4.15+maxf(0.,fuel)*14.47+minf(t,6.)*1.37)*(1.-exp(-6.54*t))*level
        radius=maxf(.61,radius*(1.28 if wet else 1.))
        var gas:MeshInstance3D=blasts[key]
        gas.position=geo.local(group.at)+drift*t+Vector3.UP*(radius*.278+t*(.62+maxf(.13,fuel)*1.98))
        gas.scale=Vector3.ONE*radius*2.06
        # As the ground cloud expands, its projected area grows while
        # the available material stays finite. Rain suppresses dry dust.
        var column:=work/(PI*radius*radius)
        var dust:=(1.-exp(-column/2.4e6))*exp(-.075*rain_mm_h) if impact else .0
        var opacity:=maxf(dust,heat) if not wet else 1.-exp(-column/5.e5)
        if not wet and group.has("burnW"):
            var power:=maxf(0.,float(group.burnW))
            fuel*=power/maxf(1.,power+thermal*FUEL_HEAT*1.9)
        # Current records already include cooling. Old groups without a
        # rate use the same expansion envelope for the flash and the lamp.
        if group.has("burnW") and fuel>0.:
            gas.set_instance_shader_parameter("jet",Vector4(0.,0.,0.,maxf(t,.0001)))
        else:
            gas.set_instance_shader_parameter("jet",Vector4.ZERO)
        gas.set_instance_shader_parameter("opacity_scale",opacity)
        gas.set_instance_shader_parameter("plume",Vector4(t,radius,fuel,float(key%44)*.0751))
        if fuel>0.:
            var brightness:=minf(150.,2.5*radius*radius)*fuel*opacity
            if not group.has("burnW"):brightness*=1.-smoothstep(.281,1.1+fuel*1.41,t)
            if brightness>hazard.light_energy:
                hazard.position=gas.position
                hazard.light_energy=brightness
                hazard.omni_range=radius*4.1
    for key in blasts.keys():
        if not seen.has(key):
            blasts[key].queue_free()
            blasts.erase(key)
    var count:=data.size()>>4
    if count!=breakup_field.instance_count:breakup_field.instance_count=count
    if count:
        # Both native buffers and remote instance lists use the recording
        # aircraft as origin. The scene may now be several hundred metres away.
        fragments_batch.position=geo.local(packet.own.position)
        breakup_field.buffer=data

func _part(d:Dictionary,aircraft:Dictionary) -> Node3D:
    var group:=Node3D.new()
    group.name="Fragment_%d"%int(d.serial)
    add_child(group)
    var item:Node3D
    if d.part<0 and int(d.get("store",0))>1:
        item=RIG.component(int(d.store))
        if d.has("storeSlice"):preload("res://store_fragment.gd").trim(item,d.storeSlice,float(d.pivot[2]))
    elif aircraft.has(int(d.owner)) and d.part>=0:
        item=aircraft[int(d.owner)].fragment(int(d.part),d.get("panel",[]),d.get("panelRails",[]),int(d.get("store",0)))
    if item!=null:
        item.position-=RIG.vec(d.get("pivot",[0,0,0]))
    else:
        item=MeshInstance3D.new()
        var rock:=BoxMesh.new()
        rock.size=RIG.vec(d.half)*2.
        rock.material=debris_mat
        item.mesh=rock
    group.add_child(item)
    if d.has("wheelTurn"):
        var wheels:=[]
        for axle in item.find_children("*","Node3D",true,false):
            if axle.get_meta("label","")=="wheel":wheels.append([axle,axle.basis])
        group.set_meta("wheels",wheels)
    if d.has("seatedMask"):
        var seats:=[]
        for anchor in item.find_children("*","Node3D",true,false):
            if anchor.has_meta("crew_index"):seats.append(anchor)
        group.set_meta("seats",seats)
    if d.has("rotor"):
        var hubs:=[]
        var actions:=[]
        var pins:=[]
        for part in item.find_children("*","Node3D",true,false):
            var kind:String=part.get_meta("label","")
            if kind in ["propeller","front fan"]:
                hubs.append(part)
                if kind=="propeller":
                    var old:=part.get_node_or_null("Shutter")
                    if old:old.free()
                    actions.append({"node":part,"engine":0,"part":0,"label":kind})
            elif kind=="blade pitch":pins.append(part)
        group.set_meta("hubs",hubs)
        group.set_meta("pins",pins)
        if not actions.is_empty():
            var exposure=preload("res://propeller_exposure.gd").new()
            exposure.bind(actions,1)
            group.set_meta("exposure",exposure)
    group.set_meta("base",item.position)
    return group

func _update_piece(node:Node3D,d:Dictionary)->void:
    var item:Node3D=node.get_child(0)
    item.position=Vector3(node.get_meta("base"))-RIG.vec(d.get("shift",[0,0,0]))
    if d.has("wheelTurn"):
        for wheel in node.get_meta("wheels",[]):
            wheel[0].basis=wheel[1]*Basis(Vector3.RIGHT,-float(d.wheelTurn))
    if d.part<0 and d.has("cells") and item.has_meta("shells") and not item.has_meta("detached_field"):
        RIG.bind_fragment(item,-1)
    if d.has("seatedMask"):
        for anchor in node.get_meta("seats",[]):
            anchor.visible=(int(d.seatedMask)&(1<<int(anchor.get_meta("crew_index"))))!=0
    if d.has("rotor"):
        var rotor:Array=d.rotor
        for hub in node.get_meta("hubs",[]):
            var contra:bool=hub.get_meta("label","")=="propeller" and int(hub.get_meta("slot",0))==1
            hub.rotation.z=PI*.25-rotor[0] if contra else rotor[0]
        if rotor.size()>3 and node.has_meta("exposure"):
            for pin in node.get_meta("pins",[]):
                pin.rotation.x=deg_to_rad(rotor[2])*(-1. if int(pin.get_meta("slot",0))==1 else 1.)
                var tip:=float(rotor[3][int(pin.get_meta("motion").blade)])
                if tip!=float(pin.get_meta("tip_limit",0.)):
                    pin.set_meta("tip_limit",tip)
                    for face in pin.get_children():
                        if face is MeshInstance3D:
                            var paint:Material=face.get_surface_override_material(0)
                            if paint is ShaderMaterial:paint.set_shader_parameter("blade_tip",tip)
            var motor:=[]
            motor.resize(17)
            motor[8]=rotor[1]*60./TAU
            motor[9]=rotor[2]
            motor[16]=rotor[3]
            node.get_meta("exposure").update([motor],.004,{})
    if not item.has_meta("detached_field"):return
    var cells:Array=d.get("cells",[])
    if d.has("panel"):
        var panel:Array=d.panel
        if item.get_meta("panel_rows",[])==panel:return
        item.set_meta("panel_rows",panel)
        var grid:PackedFloat32Array=item.get_meta("surface_data")
        var row:=36+12*((int(d.part)-3)%2)
        for j in 12:
            for i in 50:grid[((row+j)*64+i)*4+3]=1.
        for bits in panel:
            var i:=int(bits)>>12
            if i<0 or i>=50:continue
            for j in 12:
                if int(bits)&(1<<j):grid[((row+j)*64+i)*4+3]=0.
        var tex:ImageTexture=item.get_meta("detached_field")
        tex.update(Image.create_from_data(64,64,false,Image.FORMAT_RGBAF,grid.to_byte_array()))
        return
    if cells==node.get_meta("last_cells",[]):return
    node.set_meta("last_cells",cells)
    var data:PackedFloat32Array=item.get_meta("surface_data")
    var start:=RIG.FRAGMENT_MASK
    if cells.size()==48:
        for i in 3:
            data[start+i]=d.get("cellOrigin",d.pivot)[i]
            data[start+4+i]=d.get("cellHalf",d.half)[i]
        data[start+3]=d.axis
        data[start+7]=1.
        for i in 48:data[start+8+i]=cells[i]
    else:data[start+7]=0.
    var texture:ImageTexture=item.get_meta("detached_field")
    texture.update(Image.create_from_data(64,64,false,Image.FORMAT_RGBAF,data.to_byte_array()))

func _pieces(packet:Dictionary,geo:GEO,collection:Dictionary,mode:int=0) -> void:
    var seen:={}
    for d in packet.debris:
        var key:=int(d.serial)
        if not fragments.has(key):
            fragments[key]=_part(d,collection)
        seen[key]=true
        var node:Node3D=fragments[key]
        _update_piece(node,d)
        if d.part<0 and int(d.get("store",0))>1:
            RIG.inspect_store(node.get_child(0),mode,d.get("recoveryHeat",-1.),d.get("qbar",-1.))
            if mode==5 and d.has("capacityKg"):
                RIG.tank_reading(node.get_child(0),d.fuelKg,d.capacityKg,0.,d.get("leakKgS",0.))
        node.position=geo.local(d.position)
        node.basis=Basis.from_euler(RIG.vec(d.angles))
        if d.has("vent"):
            var id:="loose-%d"%key
            var point:=node.position+node.basis*RIG.vec(d.vent)
            var radius:=_burning_gas(id,d,point,RIG.vec(d.velocity),d.position[2])
            if radius>.0:
                var flame:=flame_level(d,(RIG.vec(d.velocity)-drift).length())
                _sample(id,geo.geo(point),maxf(.1,radius*.65),flame,Color("282524"),4.2,.020)
            elif d.get("mistKg",0.)>.01:
                _sample("mist"+id,geo.geo(point),.23,minf(.37,float(d.mistKg)),Color("c1bdb7"),1.1,.02)
    for key in fragments.keys():
        if not seen.has(key):
            fragments[key].queue_free()
            fragments.erase(key)

var drift:=Vector3.ZERO

func _sample(key:String,start:Array,half:float,strength:float,tint:Color,max_age:float,min_interval:float,
        exhaust_jet:=Vector3.ZERO,relative_speed:=0.,local_wind:=drift) -> void:
    if not tracks.has(key):tracks[key]={"points":[],"life":max_age,"time":-100.}
    var track:Dictionary=tracks[key]
    var points:Array=track.points
    # Preserve the current exit point even when the renderer samples
    # faster than the wake history. Never modify already emitted points.
    if track.get("stopped",false) and not points.is_empty():
        # Ice, spray, smoke and wing sheets all end at the last occupied
        # frame. Leave the old arc to drift, even if flow resumes quickly.
        tracks[key+"@"+str(track.time)]=track
        track={"points":[],"life":max_age,"time":-100.}
        tracks[key]=track
        points=track.points
    track.last=clock
    if clock-track.time<min_interval:
        if clock>track.time:
            track.tip=[start,clock,half,strength,tint,local_wind,exhaust_jet,relative_speed]
        return
    track.erase("tip")
    if clock-track.time>float(track.life):points.clear()
    track.life=max_age
    points.append([start,clock,half,strength,tint,local_wind,exhaust_jet,relative_speed])
    track.time=clock
    if points.size()>450:points.pop_front()

# A short mixing length, independent of the renderer and time scale.
# Carry the initial jet along its outlet direction while entrainment
# slows it to ambient wind. Store the release velocity with every sample.
static func _plume_shift(point:Array,age:float)->Vector3:
    var carried:=Vector3(point[5])*age
    if point.size()<8:return carried
    var jet:Vector3=point[6]
    if jet.is_zero_approx():return carried
    return carried+jet*(.19*(1.-exp(-age/.19)))

# Visual fit: fuel per metre of mixed exhaust. A stationary jet
# entrains a significant amount of air even at zero groundspeed.
static func soot_strength(motor:Array,speed:float,smoky_core:=true)->float:
    if motor.size()<8 or motor[5]<=0. or motor[7]<=0.:return 0.
    var spool:=clampf(float(motor[0]),0.,1.)
    var dry:=1.-smoothstep(.035,.48,float(motor[2]))
    var mixed:=Vector2(speed,.58*(42.+92.*spool)).length()
    var fuel:=float(motor[5])/3600.
    var column:=fuel/mixed
    var richness:=smoothstep(.37,.81,spool)
    # Optical fit only. Use fuel per unit of delivered thrust as a proxy
    # for incomplete combustion. Do not assign an RD-33 smoke signature
    # to every dry jet. Older tapes may lack exhaust temperature.
    var loading:=smoothstep(.014,.038,1000.*fuel/maxf(1.,float(motor[7])))
    var hot:=smoothstep(150.,460.,motor[11]) if motor.size()>11 else 1.
    var source:=.62+.38*loading if smoky_core else .035+.19*loading
    return .45*(1.-exp(-column*96.*source))*richness*dry*hot

static func soot_visibility(age:float,jet_speed:float,speed:float)->float:
    var distance:=speed*age+.19*jet_speed*(1.-exp(-age/.19))
    return smoothstep(9.,42.,distance)*smoothstep(.041,.218,age)

func _finish_trails()->void:
    for path in tracks.values():
        if float(path.get("last",path.time))<clock:path.stopped=true

# Lift is part of the centreline. The tangent and width must use the
# displaced neighbours as well, especially for smoke in still air.
func _trail_point(geo:GEO,point:Array,smoke:bool)->Vector3:
    var age:=maxf(0.,clock-float(point[1]))
    var pos:=geo.local(point[0])+_plume_shift(point,age)
    if smoke:pos.y+=1.15*age*age/(1.+.31*age)
    return pos

func orient_trails(geo:GEO,view:Camera3D)->void:
    ribbons.clear_surfaces()
    # Each cross-section contributes a pair. Repeating the last vertex
    # of one strip and the first of the next keeps winding unchanged.
    # All four connecting triangles have zero area, even across a gap.
    var drawing:=false
    var tail:=Vector3.ZERO
    wake_material.set_shader_parameter("seconds",clock)
    wake_material.set_shader_parameter("daylight",daylight)
    for key in tracks.keys():
        var path:Dictionary=tracks[key]
        var points:Array=path.points
        while points.size()>0 and clock-points[0][1]>path.life:
            points.pop_front()
        if points.is_empty():
            tracks.erase(key)
            continue
        var exhaust:=str(key).begins_with("soot")
        var fire:=str(key).begins_with("fire") or str(key).begins_with("loose-")
        var plume:=str(key).begins_with("object") or exhaust or fire or str(key).begins_with("mist")
        if path.has("tip") and clock-float(path.tip[1])<.045:
            points=points.duplicate()
            points.append(path.tip)
        if points.size()<2:continue
        if drawing:ribbons.surface_add_vertex(tail)
        else:ribbons.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP,wake_material)
        var prior:=Vector3.ZERO
        var tangent:=Vector3.RIGHT
        var following:=_trail_point(geo,points[0],fire)
        for i in points.size():
            var point:Array=points[i]
            var age:float=clock-point[1]
            var t:float=age/path.life
            var pos:=following
            if i+1<points.size():following=_trail_point(geo,points[i+1],fire)
            if i==0:prior=2.*pos-following
            var ray:Vector3=(pos-view.position).normalized()
            var chord:=pos-prior
            var direction:=following-prior
            var across:=direction.normalized().cross(ray)
            var side:=across.normalized()
            if side.length_squared()<.69:side=tangent
            if side.dot(tangent)<0.:side=-side
            tangent=side
            prior=pos
            var radius:float=point[2]*(1.+t*(1.6 if key.begins_with("lift_") else 7.43))
            var color:Color=point[4]
            if plume:
                # Project the optical path through a spreading tube. The
                # axial view sees a longer column than the broadside view.
                # Bound this at shallow angles where curvature limits it.
                var spread:=1.+(1.87 if fire else 2.13 if exhaust else 2.5)*sqrt(age)
                var column:=1./sqrt(.088+across.length_squared())
                radius=point[2]*spread
                if fire:radius*=1.+.13*sin(29.*float(point[1])+age*2.2)
                var tau:float=-log(maxf(.02,1.-float(point[3])))*(1.-t)*(1.-t)*column/sqrt(spread)
                if exhaust and point.size()>=8:
                    var jet:Vector3=point[6]
                    # At rest the exponentially entrained jet eventually
                    # stops separating samples. Fade before that stagnant
                    # tail folds over itself in a crosswind or axial view.
                    var speed:=float(point[7])
                    var dilution:=smoothstep(1.8,10.,speed+jet.length()*exp(-age/.19))
                    tau*=soot_visibility(age,jet.length(),speed)*dilution
                    radius*=.84+.32*smoothstep(.07,1.5,age)
                color.a=1.-exp(-tau*(1.8 if fire else 1.))
                if i==points.size()-1 and chord.length_squared()>.04:
                    # The final taper is measured in metres rather than
                    # taking a complete frame, which can span many metres.
                    var f:=minf(.64,.49/chord.length())
                    for j in 2:
                        ribbons.surface_set_color(color)
                        ribbons.surface_set_uv(Vector2(j,point[1]*7.5))
                        ribbons.surface_add_vertex(pos-chord*f+side*(radius*(2.*j-1.)))
            else:
                color.a=point[3]*(1.-t)*(1.-t)*smoothstep(.006,.092,t+.017)
            # Blend the cut ends into the plume and air. Coarse capture
            # intervals can otherwise put a flat cap across the wake.
            if plume and (i==0 or i==points.size()-1):color.a=0.
            for j in 2:
                ribbons.surface_set_color(color)
                ribbons.surface_set_uv(Vector2(j,point[1]*7.5))
                tail=pos+side*(radius*(2.*j-1.))
                if drawing and i==0 and j==0:ribbons.surface_add_vertex(tail)
                ribbons.surface_add_vertex(tail)
        drawing=true
    if drawing:ribbons.surface_end()

func _pressure_front(actor:RIG,s:Dictionary,pose:Dictionary)->void:
    # Weak-wave angle sin(mu)=1/M. The near-field extent and distortion
    # are visual fits, kept separate from the acoustics arrival solver.
    var speed:=float(s.get("tas",0.))
    var mach:=speed/maxf(1.,s.get("soundMps",340.))
    pressure_sheet.visible=actor.visible and not actor.in_pit and actor.mode==0 and int(pose.end)==0 and not s.wow and mach>.8
    if not pressure_sheet.visible:return
    var flow:=RIG.vec(pose.velocity)-drift
    if flow.length_squared()<1. or absf(flow.normalized().dot(actor.basis.y))>.99:
        pressure_sheet.visible=false
        return
    var radius:=clampf(actor.framing_radius*.73,3.,15.)
    var gradient:=sqrt(maxf(.0,mach*mach-1.)+.14)
    var strength:=smoothstep(.8,1.04,mach)*smoothstep(2000.,36500.,float(s.qbar))
    # The expanding layer starts near the area change ahead of the wing.
    pressure_sheet.transform=Transform3D(Basis.looking_at(flow,actor.basis.y).scaled(Vector3.ONE*radius),
        actor.position-actor.basis.z*(.17*radius))
    pressure_mat.set_shader_parameter("clock",clock)
    pressure_mat.set_shader_parameter("strength",strength)
    pressure_mat.set_shader_parameter("gradient",gradient)

# Droplets per cubic metre, the growth rate of a droplet's area per unit of
# supersaturation [m2/s] and the extra dryness behind the shock, where the
# air is warmer than the free stream. All three are fits.
const NUCLEI:=3.e11
const VAPOUR_TRANSFER:=8.e-11
const RECOVERY_DEFICIT:=.18
# Exposure of an outside camera. Fixed, so that one record is one picture.
const SHUTTER:=1./250.

# Radius [m], extinction [1/m] and drying time [s] of the largest droplets
# after growing for a given time. Growth stops when the water runs out.
static func droplets(grams:float,s:Dictionary,seconds:float)->Vector3:
    if grams<=0. or seconds<=0.:return Vector3.ZERO
    var celsius:=float(s.get("airC",15.))
    var pascal:=float(s.get("staticPa",101325.))
    var humid:=clampf(float(s.get("humidity",.58)),.01,1.)
    var vapour:=humid*611.2*exp(17.67*celsius/(243.5+celsius))
    var surplus:=grams*.001/(.622*vapour/maxf(1.,pascal-vapour))
    var air:=pascal/(287.05*(celsius+273.15))
    var enough:=pow(3.*grams*.001*air/(4.*PI*1000.*NUCLEI),1./3.)
    var area:=minf(enough*enough,2.*VAPOUR_TRANSFER*surplus*seconds)
    return Vector3(sqrt(area),TAU*NUCLEI*area,area/(2.*VAPOUR_TRANSFER*(1.-humid+RECOVERY_DEFICIT)))

# Everything here follows from this record alone. Stepping back or seeking
# to a frame gives the same cloud as playing up to it.
func _condensation(actor:RIG,s:Dictionary,pose:Dictionary,view:Camera3D)->void:
    var tas:=float(s.get("tas",0.))
    var mach:=tas/maxf(1.,s.get("soundMps",340.))
    var flow:=RIG.vec(pose.velocity)-drift
    mist.visible=actor.visible and not actor.in_pit and actor.mode==0 and int(pose.end)==0 and not s.wow and \
        mach>.8 and mach<1.5 and float(s.get("expansionWater",0.))>.0005 and flow.length_squared()>1.
    if not mist.visible:return
    var aft:=-flow.normalized()
    var across:=(actor.basis.x-aft*actor.basis.x.dot(aft)).normalized()
    var size:=clampf(actor.framing_radius*.73,3.,15.)
    # The pocket of fast air ends in a shock that moves aft through Mach 1.
    var shock:=lerpf(-.04,.46,smoothstep(.86,1.04,mach))
    var zone:=Vector2(-.56,shock)
    var sweep:=minf(1.1,sqrt(maxf(0.,mach*mach-1.)))
    var state:=droplets(float(s.expansionWater),s,(zone.y-zone.x)*size/tas)
    var tail:=clampf(tas*state.z,.05*size,3.*size)
    var front:=zone.x*size
    var back:=(shock+.52+sweep*1.2)*size+tail
    var half:=1.5*size
    var middle:=actor.position+aft*(front+back)*.5
    mist.transform=Transform3D(Basis(across*half*2.,aft.cross(across)*half*2.,aft*(back-front)),middle)
    mist_mat.set_shader_parameter("centre",actor.position)
    mist_mat.set_shader_parameter("aft",aft)
    mist_mat.set_shader_parameter("across",across)
    mist_mat.set_shader_parameter("radius",size)
    mist_mat.set_shader_parameter("zone",zone)
    mist_mat.set_shader_parameter("sweep",sweep)
    mist_mat.set_shader_parameter("recovery",lerpf(.52,.06,smoothstep(.88,1.,mach)))
    mist_mat.set_shader_parameter("onset",clampf(float(s.get("expansionOnset",.5)),0.,.98))
    mist_mat.set_shader_parameter("extinction",state.y*smoothstep(.8,.94,mach)*(1.-smoothstep(1.09,1.5,mach)))
    mist_mat.set_shader_parameter("evaporation",tail)
    mist_mat.set_shader_parameter("grain",TAU*state.x/.55e-6)
    mist_mat.set_shader_parameter("sun",sunward)
    mist_mat.set_shader_parameter("speed",tas)
    mist_mat.set_shader_parameter("mixing",.004*tas*size)
    mist_mat.set_shader_parameter("wind",drift)
    var lens:=RIG.vec([view.receiver_velocity.x,view.receiver_velocity.y,view.receiver_velocity.z]) if "receiver_velocity" in view else Vector3.ZERO
    mist_mat.set_shader_parameter("smear",(drift-lens)*SHUTTER)
    mist_mat.set_shader_parameter("daylight",Vector3.ONE*lerpf(.05,1.,clampf(daylight,0.,1.)))

# How far back a wake can still be seen, and how closely to read it there.
# Sheets over the wing last a few hundredths of a second, tip cores up to
# two seconds, ice twelve. [reach, spacing] in seconds.
const RECALL:=[[.2,1./120.],[2.1,.07],[12.,.8]]

# Lay the wakes that were shed before a record, oldest first. A tape opened
# in the middle or stepped backwards has them in its earlier records.
func recall(rows:Array,geo:GEO,actor:RIG)->void:
    var end:float=rows.back().time if not rows.is_empty() else clock
    for row in rows:
        clock=row.time
        _atmosphere(row.state)
        var origin:=geo.local(row.own.position)
        var frame:=RIG.orientation(row.own.angles)
        if int(row.own.end)==0:
            _air(geo,actor,row.state,row.own,origin,frame)
        sea.feed(int(row.own.get("slot",0)),row.own,geo,origin,frame,clock,drift)
        if not row.own.get("damage",[]).is_empty():
            _damage(row.own,geo,origin,frame,RIG.vec(row.own.velocity))
        for entry in row.get("objects",[]):
            if entry.has("jet") and float(entry.power)>0.:
                _motor_wake(entry,geo,geo.local(entry.position),RIG.vec(entry.jetAxis),float(entry.get("aftM",1.5)))
        _finish_trails()
        # Restore only visible effects. Never enqueue historical events
        # on the live sound or damage path.
        for event in row.get("events",[]):
            if event.key in ["direct","proximity","surface","fuel_flash","gun","inert_contact","inert_exit","ricochet"]:
                if end-event_time(event,row)>2.4:continue
                if event.key=="gun" and end-event_time(event,row)>.2:continue
                # Expired particles must not occupy the budget for the
                # destination frame when seeking through a long burst.
                clock=end
                _event(event,row)

func _air(geo:GEO,actor:RIG,s:Dictionary,pose_:Dictionary,origin:Vector3,frame:Basis) -> void:
    if s.has("vapor"):
        for row in s.vapor:
            var local:=RIG.vec(row[2])
            var tint:=Color(.884,.919,.962)
            var density:=1.-exp(-float(row[3])*2.75)
            var tip:=bool(row[4])
            var lifetime:=clampf((.4+1.65*density) if tip else (4.+6.*density)/maxf(60.,s.tas),.035,2.1)
            var key:="lift_%d_%d"%[int(row[0]),int(row[1])]
            var scale_:=.058 if tip else lerpf(.126,.254,density)
            _sample(key,geo.geo(origin+frame*local),scale_,density*(.65 if tip else .25),tint,lifetime,.005)
        for plume in s.get("contrails",[]):
            var tail:=origin+frame*RIG.vec(plume[1])
            _sample("ice%d"%int(plume[0]),geo.geo(tail),1.24,float(plume[2]),Color(.86,.892,.936),12.,.06)
    else:
        _legacy_wake(geo,actor,origin,frame,s,pose_)
    if pose_.get("water",false) or not s.wow:return
    if s.has("tyres"):
        _tyre_trails(geo,origin,frame,s,pose_)
    elif s.brake>.18 and s.cas>26.:
        # Old configurations have no individual contact locations.
        for side in [-1,1]:
            var tire:=origin+frame*Vector3(side*(1.55 if actor.mig else 1.855),-.98*s.agl,.8)
            _sample("brake%d"%side,geo.geo(tire),.256,.47*s.brake,Color(.424,.415,.408),1.95,.024)

func _tyre_trails(geo:GEO,origin:Vector3,frame:Basis,s:Dictionary,p:Dictionary)->void:
    var struts:Array=p.get("strutMotion",[])
    var rates:Array=p.get("wheelRate",[])
    var damp:=1.-exp(-rain_mm_h*.14)
    for leg in mini(s.tyres.size(),mini(struts.size(),rates.size())):
        if struts[leg].size()<4:continue
        var radius:=float(struts[leg][3])
        var rim:=absf(float(rates[leg]))*radius
        for k in s.tyres[leg].size():
            var tyre:Dictionary=s.tyres[leg][k]
            var load_n:=float(tyre.loadN)
            if load_n<=0.:continue
            var speed:=absf(float(tyre.speed))
            # Same slip contribution as the mixer. No smoke from a brake
            # command alone. Spray needs rolling contact and precipitation.
            var rub:=.24*load_n*absf(speed-rim)
            var smoke:=(1.-exp(-rub/65000.))*(1.-damp)
            var spray:=damp*(1.-exp(-speed*load_n/450000.))
            if maxf(smoke,spray)<.015:continue
            var point:=origin+frame*RIG.vec(tyre.point)
            var tint:=Color(.28,.27,.26).lerp(Color(.69,.77,.84),spray/(smoke+spray))
            _sample("tyre%d-%d"%[leg,k],geo.geo(point+Vector3.UP*.035),radius*(.38+.31*spray),
                minf(.68,.44*smoke+.57*spray),tint,lerpf(1.32,.48,damp),.012)

# Legacy tapes did not retain humidity or spanwise pressure.
func _legacy_wake(geo:GEO,actor:RIG,origin:Vector3,frame:Basis,s:Dictionary,pose_:Dictionary)->void:
    var flow:=smoothstep(7.,18.4,absf(s.alpha))*.79+smoothstep(2.23,6.21,absf(s.nz))*.65
    flow*=smoothstep(2200.,8500.,s.qbar)
    var ambient:float=s.get("humidity",.58)
    var local_cloud:=smoothstep(.55,.98,ambient+.084*flow)
    flow*=local_cloud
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

func _volume(key:String)->MeshInstance3D:
    active_fuel[key]=true
    if not fuel_volumes.has(key):
        var item:=MeshInstance3D.new()
        item.name="HotProducts"
        item.mesh=BoxMesh.new()
        item.material_override=blast_gas
        item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        item.ignore_occlusion_culling=true
        add_child(item)
        fuel_volumes[key]=item
    var gas:MeshInstance3D=fuel_volumes[key]
    return gas

# Reach of two neighbouring turbulent envelopes. Fade their connecting
# chord as the envelopes separate. Keep the recorded centre of each
# volume, even when a camera clips one end of the trail.
static func parcel_span(chord:Vector3,radius:float,other:float)->Vector3:
    var separation:=chord.length()/maxf(.001,radius+other)
    return chord*.56*(1.-smoothstep(1.29,1.84,separation))

# Parcel positions, expansion and residual heat belong to the solver, so
# a replay seek can restore a cloud even after its parent has disappeared.
func _fuel_wake(packet:Dictionary,geo:GEO,view:Camera3D)->void:
    var visible_plumes:Array=[]
    # Neighbouring samples from the same outlet delimit the volume
    # entrained in one release interval. Never connect two aircraft or a
    # departing fragment with its parent. No previous video frame needed.
    var previous:={}
    var parcels:Array=packet.get("plumes",[])
    if parcels.is_empty():return
    var planes:=view.get_frustum()
    for plume in parcels:
        var point:=geo.local(plume.position)
        var key:=Vector3i(int(plume.owner),int(plume.part),int(plume.get("source",0)))
        var mass:=float(plume.thermalKg)
        var radius:=minf(float(plume.radius)*1.42,pow(mass*21.*exp(maxf(.0,float(plume.position[2]))/8500.),1./3.))
        if mass<=.0005 or radius<.19:
            previous.erase(key)
            continue
        var row:=[0.,point,radius,plume,Vector3.ZERO]
        if previous.has(key):
            var last:Array=previous[key]
            var half_chord:=parcel_span(point-Vector3(last[1]),radius,float(last[2]))
            row[4]=half_chord
            # Orient the first volume as well. Each volume still carries
            # just its own recorded heat and no new gas is created.
            if Vector3(last[4]).is_zero_approx():last[4]=half_chord
        previous[key]=row
        var screen_area:=radius*radius/maxf(1.,view.global_position.distance_squared_to(point))
        if screen_area<.000002:continue
        var outside:=false
        for plane in planes:
            if plane.distance_to(point)>radius*3.:
                outside=true
                break
        if outside:continue
        row[0]=screen_area
        visible_plumes.append(row)
    visible_plumes.sort_custom(func(a,b):return a[0]>b[0])
    # Limit fill cost for distant tiny parcels, never the physical release.
    for n in mini(visible_plumes.size(),[8,16,28][clampi(quality,0,2)]):
        var row:Array=visible_plumes[n]
        var p:Dictionary=row[3]
        var radius:float=row[2]
        var area:=radius*radius
        var power:=maxf(0.,float(p.burnW))
        # Competing heat release and mixing. Estimate the power to heat
        # entrained air from the solver's radius and slip (airborne_fuel).
        # The stock sets the optical extent. No reaction means only smoke.
        var relative:=RIG.vec(p.velocity)-drift
        var r:=float(p.radius)
        var rho:=1.225*exp(-maxf(0.,float(p.position[2]))/8500.)
        var intake:=rho*PI*r*r*(.33*relative.length()+1.4*sqrt(9.80665*r)+.4)
        var cooling:=float(p.thermalKg)*FUEL_HEAT*3.2+intake*1050.*925.
        var temperature:=power/maxf(1.,power+cooling)
        var gas:=_volume("wake%d"%int(p.id))
        var chord:Vector3=row[4]
        var direction:=chord.normalized()
        var extent:=clampf(1.+chord.length()/radius,1.,3.)
        var width:=radius/sqrt(extent)
        var stretch:=extent*radius/width
        var transform_:=Basis.IDENTITY
        if extent>1.001:
            transform_=Basis.looking_at(direction,Vector3.RIGHT if absf(direction.y)>.97 else Vector3.UP)
        gas.transform=Transform3D(transform_.scaled_local(Vector3(width,width,width*stretch)*2.06),row[1])
        gas.set_instance_shader_parameter("strand",Vector4(direction.x,direction.y,direction.z,stretch))
        radius=width
        var axis:=-relative.normalized()*(1.-exp(-relative.length()*.025))
        var phase:=float(p.age)
        gas.set_instance_shader_parameter("plume",Vector4(phase,radius,temperature,float(int(p.id)%67)*.317))
        gas.set_instance_shader_parameter("jet",Vector4(axis.x,axis.y,axis.z,maxf(.0001,phase)))
        var light:=area*temperature*1.96
        if hazard.light_energy<light:
            hazard.light_energy=light
            hazard.omni_range=radius*3.5
            hazard.position=gas.position

const FUEL_HEAT:=42.8e6

# The current solver measures hot-gas cooling over each actual substep.
# Older frames with both channels can estimate the same power from the
# instantaneous stock. Neither path consults a previous rendered frame.
static func plume_power(hit:Dictionary,speed:float)->float:
    if hit.has("plumeW"):return maxf(.0,float(hit.plumeW))
    var power:=maxf(.0,float(hit.get("burnW",.0)))
    if not hit.has("hotGasKg"):return power
    var gas:=maxf(.0,float(hit.hotGasKg))
    var removal:=1.7+2.5*clampf(speed*.006,.0,3.)
    return .5*(power+gas*removal*FUEL_HEAT)

static func flame_level(hit:Dictionary,speed:float)->float:
    if not hit.has("plumeW") and not hit.has("burnW"):
        return clampf(float(hit.get("fire",.0)),.0,1.)
    return 1.-exp(-2.94*plume_power(hit,speed)/FUEL_HEAT)

# Follow the instantaneous burning mass and hot products recorded on
# each part, including when seeking directly to the middle of a replay.
func _burning_gas(key:String,hit:Dictionary,point:Vector3,velocity:Vector3,altitude:float,history:=false)->float:
    var mass:=maxf(0.,float(hit.get("hotGasKg",0.)))
    var relative:=velocity-drift
    var power:=plume_power(hit,relative.length())
    if mass<=0. or power<=0.:return 0.
    # Older tapes carry no density.
    var density:=maxf(.05,float(hit.get("airDensity",1.225*exp(-maxf(0.,altitude)/8500.))))
    # Thermal expansion of entrained air. An approximate visible shell,
    # cooled and carried downstream as burnt products leave the part.
    var volume:=mass*FUEL_HEAT*.56/(density*1050.*930.)*3.78
    var radius:=pow(.75*volume/PI,1./3.)
    # Shrink the last optically thin gas instead of abruptly removing
    # a bright sphere when a single flow sample crosses a threshold.
    var fade:=smoothstep(.0,.35,radius)
    radius*=fade
    if radius<.001:return 0.
    if history:return radius
    # The core leans into the relative wind. Elongating it preserves
    # ellipsoid volume and keeps the vent inside the upwind end.
    var gas:=_volume(key)
    var vent:=1.-exp(-relative.length()/64.)
    var axis:=(Vector3.UP*sqrt(9.80665*radius)-relative*.36).normalized()
    if axis.is_zero_approx():axis=Vector3.UP
    var stretch:=1.26+2.68*vent
    var width:=radius*pow(stretch,-1./3.)
    var local_frame:=Basis.looking_at(axis,Vector3.RIGHT if absf(axis.y)>.97 else Vector3.UP)
    gas.transform=Transform3D(local_frame.scaled_local(Vector3(width,width,width*stretch)*2.06),
        point+axis*width*stretch*.48)
    var thermal:=fade*clampf(power/(power+9.7e6*radius*radius),.0,1.)
    gas.set_instance_shader_parameter("strand",Vector4(axis.x,axis.y,axis.z,stretch))
    gas.set_instance_shader_parameter("plume",Vector4(.0,width,thermal,float(key.hash()%181)*.0791))
    gas.set_instance_shader_parameter("jet",Vector4(axis.x,axis.y,axis.z,maxf(.0001,clock)))
    var radiance:=thermal*radius*radius*2.5
    if hazard.light_energy<radiance:
        hazard.position=gas.position
        hazard.omni_range=radius*3.35
        hazard.light_energy=radiance
    return radius

func _combustion(subject:RIG,geo:GEO)->void:
    var p:=subject.last_pose
    var frame:=RIG.orientation(p.angles)
    var origin:=geo.local(p.position)
    var velocity:=RIG.vec(p.velocity)
    if not subject.emitters.is_empty():
        # Only attached engines with live fuel flow and thrust emit.
        # A change of airframe status alone cannot ignite or stop a jet.
        var speed:=(velocity-drift).length()
        for jet in subject.emitters:
            var k:int=jet.index
            var trail:="soot%d-%d"%[p.slot,k]
            var part:=7+k if k<2 else 14+k
            if k>=p.motors.size() or subject.broken.has(part) or not jet.frame.is_visible_in_tree():
                if tracks.has(trail):tracks[trail].stopped=true
                continue
            var motor:Array=p.motors[k]
            var opacity:=soot_strength(motor,speed,subject.mig)
            if opacity<.008:
                if tracks.has(trail):tracks[trail].stopped=true
                continue
            var outlet:Node3D=jet.frame
            var emitted:=outlet.global_position+outlet.global_basis.z*.32
            var jet_speed:=42.+92.*clampf(float(motor[0]),0.,1.)
            _sample(trail,geo.geo(emitted),.34+.19*opacity,
                opacity,Color(.034,.036,.04),lerpf(.78,4.7,smoothstep(4.,58.,speed)),.018,
                outlet.global_basis.z.normalized()*jet_speed,speed)
    _damage(p,geo,origin,frame,velocity,subject)

func _damage(p:Dictionary,geo:GEO,origin:Vector3,frame:Basis,velocity:Vector3,subject:RIG=null)->void:
    var airspeed:=(velocity-drift).length()
    for hit in p.damage:
        if hit.detached:continue
        var fire:=flame_level(hit,airspeed)
        var fuel:=float(hit.get("mist",0.))
        if maxf(fire,fuel)<.0001 and hit.get("hotGasKg",.0)<=.0:continue
        var local:=RIG.vec(hit.get("breach",hit.get("center",[0.,0.,0.])))
        var site:=geo.geo(origin+frame*local)
        if fire>.0:
            if hit.has("vent"):site=geo.geo(origin+frame*RIG.vec(hit.vent))
            var idx:=int(hit.id)
            var motor:=idx-7 if idx in [7,8] else (idx-14 if idx>=16 and idx<24 else -1)
            if subject!=null and motor>=0 and hit.get("openedM2",0.)<.0001:
                for jet in subject.emitters:
                    if jet.index!=motor or not jet.frame.is_visible_in_tree():continue
                    var outlet:Node3D=jet.frame
                    site=geo.geo(outlet.global_position+outlet.global_basis.z*.18)
                    jet.lamp.light_energy=maxf(jet.lamp.light_energy,fire*(2.4+.69*sin(clock*31.)))
                    break
        var id:="fire%d-%d"%[p.slot,hit.id]
        var radius:=_burning_gas(id,hit,geo.local(site),velocity,float(site[2]),subject==null)
        if fire>.0001:
            var flow:=plume_power(hit,airspeed)/FUEL_HEAT if hit.has("burnW") else maxf(0.,float(hit.get("burnKgS",fire)))
            var fade:=smoothstep(.0,.018,fire)
            var opacity:=fade*((1.-exp(-2.7*flow))*.77+.21*fire)
            _sample(id,site,maxf(.42+fire*.84,radius*.94),minf(.98,opacity),Color(.012,.011,.013),6.7,.016)
            # Current tapes already resolve the near flame with a gas
            # volume. A second train of bright billboards both overexposed
            # the wake and made its length depend on the render cadence.
            if subject!=null and not hit.has("hotGasKg") and (not tracks[id].has("legacy") or clock-tracks[id].legacy>.02):
                tracks[id].legacy=clock
                _cloud(site,velocity*.74+drift*.26,.5+fire,clampf(3./maxf(1.,airspeed),.05,.42),
                    1.35*sqrt(fire),float(hit.id),clock)
        elif fuel>.04:
            _sample("mist"+id,site,.22+.38*fuel,.48*fuel,Color("c4bab0"),1.25,.018)

# All contact aerosols share one bounded draw. Velocity is in world
# coordinates. Each parcel retains the wind sampled when it was emitted.
func _cloud(center:Array,velocity:Vector3,diameter:float,duration:float,heat:float,seed:float,
        born:float,tint:=Color(.29,.255,.21,.58),droplets_:=false)->void:
    if diameter<=0. or clock-born>=duration or clouds.size()>=visual_limit:return
    clouds.append({"origin":center,"vel":velocity,"wind":drift,"diameter":diameter,"born":born,
        "life":duration,"heat":heat,"seed":seed,"tint":tint,"droplets":droplets_})

# Match audio::pulse_seconds. Only the released gas supplies a pressure
# front. Recorded work delivered to a surface belongs to contact instead.
static func pulse_seconds(joules:float,pa:float,c:float)->float:
    if joules<=0. or pa<=0. or c<=0.:return 0.
    return clampf(pow(joules/pa,1./3.)/c,.001,.085)

func _release(e:Dictionary,instant:float)->void:
    var width:=pulse_seconds(float(e.get("sourceJ",0.)),pressure_pa,sound_mps)
    if width<=0.:return
    var radius:=width*sound_mps
    var life:=clampf(14.*width+.62*sqrt(radius/9.80665),.16,2.4)
    if clock-instant>=life:return
    var flash_only:bool=e.key=="fuel_flash"
    if flash_only and e.get("value",1.)<=0.:return
    var id:=int(e.get("seq",e.tick))
    var offset:=-RIG.vec(e.toSurface) if e.key=="surface" and e.has("toSurface") else Vector3.ZERO
    var pattern:String=e.get("spread","")
    var belt:=.39 if pattern in ["continuous","rods"] else .25 if pattern in ["annular","focused"] else 0.
    bursts.append({"id":id,"p":e.position,"wind":drift,"at":instant,"width":width,
        "radius":radius,"life":life,"flash_only":flash_only,"offset":offset,
        "axis":RIG.vec(e.get("axis",[0.,0.,0.])),"belt":belt})
    if bursts.size()>12:bursts.pop_front()

func _burst_volumes(geo:GEO)->void:
    for i in range(bursts.size()-1,-1,-1):
        var b:Dictionary=bursts[i]
        var age:=clock-float(b.at)
        if age>=float(b.life):
            bursts.remove_at(i)
            continue
        if age<0.:continue
        var t:=age/float(b.life)
        var front:=age/float(b.width)
        var scale_m:=float(b.radius)
        var center:=geo.local(b.p)+Vector3(b.offset)+Vector3(b.wind)*age
        var light:=minf(130.,2.7*scale_m*scale_m)*exp(-front*.94)
        if light>hazard.light_energy:
            hazard.position=center
            hazard.light_energy=light
            hazard.omni_range=4.1*scale_m
        # A fuel flash is already visible in the solver's gas parcels.
        if b.flash_only:continue
        var radius:=scale_m*(.08+.61*(1.-exp(-front*.51))+.42*sqrt(t))
        var gas:=_volume("release%d"%int(b.id))
        gas.position=center+Vector3.UP*scale_m*.58*t*t
        gas.scale=Vector3.ONE*radius*2.06
        var heat:=exp(-5.6*t)
        gas.set_instance_shader_parameter("plume",Vector4(t,radius,heat,float(int(b.id)%67)*.317))
        gas.set_instance_shader_parameter("release_age",t)
        var axis:Vector3=b.axis
        gas.set_instance_shader_parameter("release_axis",Vector4(axis.x,axis.y,axis.z,b.belt))

func _cloud_burst(e:Dictionary,instant:float,rng:RandomNumberGenerator,radius:float,velocity:Vector3,
        speed:float,life:float,tint:Color,heat:=0.)->void:
    var count:=clampi(ceili(radius*3.),2,18)
    for i in count:
        if clouds.size()>=visual_limit:break
        var direction:=Vector3(rng.randf_range(-1.,1.),rng.randf_range(.04,1.),rng.randf_range(-1.,1.))
        _cloud(e.position,velocity+direction*speed,radius*rng.randf_range(.68,1.59),
            life*rng.randf_range(.65,1.22),heat,rng.randf()*5.,instant,tint)

func _surface_ejecta(e:Dictionary,instant:float,rng:RandomNumberGenerator)->void:
    var g:Dictionary=e.ground
    var work:=float(e.get("workJ",0.))
    if work<=0.:return
    var size:=clampf(pow((.18*work+.82*(float(g.normalJ)+float(e.get("burstWorkJ",0.))))/30000.,.29),.12,5.)
    var n:=RIG.vec(g.normal).normalized()
    var u:=n.cross(Vector3.UP if absf(n.y)<.9 else Vector3.RIGHT).normalized()
    var v:=n.cross(u)
    var incoming:=RIG.vec(g.incoming).normalized()
    var slide:=incoming-n*incoming.dot(n)
    var wet:bool=g.material=="water"
    var loose:=float(g.loose)
    var damp:=1.-exp(-.14*float(g.rain))
    var tint:=Color(.44,.432,.387).lerp(Color(.345,.216,.12),loose)
    if g.material=="masonry":tint=Color(.51,.412,.322)
    if g.material=="metal":tint=Color(.33,.375,.42)
    if g.material=="mud":tint=Color(.167,.114,.079)
    tint.a=(.23+.58*sqrt(loose))*(1.-.81*damp)
    if wet:tint=Color(.73,.861,.95,.83).lerp(Color(.487,.435,.32,.78),float(g.silt))
    weapon_sparks.mark(e,instant,size,tint)
    var count:=clampi(ceili(size*(12. if wet else 6.)),4,18)
    var speed:=sqrt(size)*(9. if wet else 5.)
    # An ejected column and a shallow spreading skirt, both measured
    # along the actual face normal, including walls and sloping waves.
    for i in count:
        var az:=TAU*(float(i)+rng.randf()*.53)/count
        var side:=u*cos(az)+v*sin(az)
        var column:=i%3==0
        var velocity:=n*(rng.randf_range(.84,1.54) if column else rng.randf_range(.18,.42))
        velocity+=side*(.14 if column else .72)+slide*.77
        var width:=size*(.245 if wet else .74)*rng.randf_range(.71,1.42)
        _cloud(e.position,velocity*speed,width,(.23+.23*sqrt(size))*(1. if wet else 1.+loose),
            0.,rng.randf()*9.,instant,tint,wet or g.material=="mud")
    if not wet and damp>.02:
        _cloud(e.position,n*speed,size*.84,.31,0.,rng.randf()*4.,instant,Color(.57,.67,.71,.62*damp),true)
    weapon_sparks.emit(e,instant,drift)

func _contact(e:Dictionary,packet:Dictionary,instant:float,rng:RandomNumberGenerator)->void:
    if e.key=="surface" and e.get("ground",{}).has("material"):
        _surface_ejecta(e,instant,rng)
        return
    var ground:bool=e.key in ["impact","scrape","part_impact","structure","bridge","railway","fitting"]
    var wet:bool=e.key in ["water","water_fragment","water_breakup"]
    var fallback:=0.
    if e.key=="impact" and e.actor==packet.get("slot",-1):fallback=packet.state.get("contactEnergy",0.)
    if e.key in ["scrape","part_impact"]:fallback=float(e.value)
    var work:=maxf(0.,float(e.get("workJ",fallback)))
    if work<=0.:return
    var material:Dictionary=e.get("resonator",{})
    var mass:=maxf(.1,float(material.get("massKg",45.))+float(material.get("liquidKg",0.)))
    var speed:=sqrt(2.*work/mass)
    var size:=pow(work/2.e5,1./3.)
    var grains:=1.-exp(-speed/12.)
    if wet:
        var spray:=minf(5.5,size*1.6)
        _cloud_burst(e,instant,rng,spray,drift*.16,minf(17.,speed*.42),.24+.18*spray,
            Color(.69,.81,.88,.67*grains))
    elif ground:
        # A paved surface releases little soil. Rain suppresses loose
        # material and adds a separate, shorter-lived water spray.
        var loose:=clampf(float(e.get("ground",{}).get("loose",.4)),0.,1.)
        var damp:=1.-exp(-rain_mm_h*.14)
        var radius:=minf(6.,size*(.52+loose))
        var opacity:=(.13+.65*loose)*grains*(1.-.86*damp)
        var tint:=Color(.29,.29,.28).lerp(Color(.36,.263,.154),loose)
        tint.a=opacity
        _cloud_burst(e,instant,rng,radius,drift*.12,minf(11.,.18*speed),.18+radius*.43,tint)
        if damp>.01:
            _cloud_burst(e,instant,rng,radius*.76,drift*.18,minf(13.,.28*speed),
                .14+radius*.15,Color(.54,.67,.74,.51*damp*grains))
    else:
        # Airborne fracture haze travels with the struck material at first.
        var area:=float(material.get("openingM2",0.))
        for deposit in e.get("received",[]):area+=float(deposit.get("openingM2",0.))
        var target:=int(e.get("target",-1))
        if target<0:target=int(e.actor)
        var flow:=drift
        if packet.get("own",{}).get("slot",-1)==target and packet.own.has("velocity"):flow=RIG.vec(packet.own.velocity)
        for peer in packet.get("peers",[]):
            if peer.get("slot",-1)==target:
                flow=RIG.vec(peer.velocity)
                break
        var dust:=minf(1.65,.31*size+sqrt(maxf(0.,area)))
        var start:=clouds.size()
        var delay:=.001*float(e.get("firstTransferMs",0.)) if e.key=="proximity" else 0.
        _cloud_burst(e,instant+delay,rng,dust,flow.lerp(drift,.64),minf(14.,speed*.11),
            .1+.094*dust,Color(.41,.44,.47,.23*grains))
        if e.has("toSurface") and e.has("sourceJ"):
            for i in range(start,clouds.size()):clouds[i].offset=RIG.vec(e.toSurface)+flow*delay

static func event_time(e:Dictionary,packet:Dictionary)->float:
    if not e.has("fraction") and e.has("timeMs"):return float(e.timeMs)*.001
    return (e.tick+e.get("fraction",0.))/maxf(30.,packet.get("hz",120.))

func _event(e:Dictionary,packet:Dictionary) -> void:
    var instant:=event_time(e,packet)
    if clock-instant<=.16 and e.has("arc") and e.arc.size()==32:
        var ring:=MeshInstance3D.new()
        ring.mesh=ImmediateMesh.new()
        ring.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        ring.material_override=debris_mat
        add_child(ring)
        rings.append({"node":ring,"pos":e.position,"start":instant,
            "separate":e.get("spread","")=="rods",
            "x":RIG.vec(e.arcStart),"axis":RIG.vec(e.axis),"arc":e.arc,"reach":e.reach,
            "arrival":e.get("arcSeconds",[]),"velocity":RIG.vec(e.get("carrier",[0.,0.,0.]))})
    var rng:=RandomNumberGenerator.new()
    rng.seed=int(e.get("seq",e.tick))*71+int(e.actor)+518
    match e.key:
        "proximity","direct","surface":
            _release(e,instant)
            _contact(e,packet,instant,rng)
        "fuel_flash":_release(e,instant)
        "impact","structure","bridge","railway","fitting","scrape","part_impact","water","water_fragment",\
        "water_breakup","inert_contact","inert_exit","ricochet","collision","separation","shedding":
            _contact(e,packet,instant,rng)
        "touchdown":
            if e.value>.0:
                _cloud_burst(e,instant,rng,minf(1.3,float(e.value)*.24),drift*.25,
                    minf(3.,float(e.value)),.56,Color(.31,.32,.33,.36))
        "eject","canopy_release","seat_release":
            _cloud_burst(e,instant,rng,.53 if e.key=="eject" else .21,Vector3.UP,
                2.,.47,Color(.57,.59,.6,.42))
        "gun":
            if e.has("muzzleJ"):
                weapon_sparks.emit(e,instant,drift)
                var size:=pow(float(e.muzzleJ)/22000.,.33)
                var forward:=RIG.vec(e.axis)
                var speed:=RIG.vec(e.carrier)
                _cloud(e.position,speed+forward*19.,.36*size,.075,1.2,rng.randf()*5.,instant,Color(.49,.46,.41,.57))
                _cloud(e.position,speed.lerp(drift,.32)+forward*5.,.56*size,.18,0.,rng.randf()*5.,instant,Color(.38,.38,.39,.27))
            else:_cloud_burst(e,instant,rng,.29,drift,2.7,.091,Color(.38,.38,.39,.54),1.62)

func _arcs(geo:GEO)->void:
    for i in range(rings.size()-1,-1,-1):
        var ring:Dictionary=rings[i]
        var age:=maxf(0.,clock-ring.start)
        ring.node.visible=clock>=ring.start
        var extent:float=ring.reach
        if age>.16:
            ring.node.queue_free()
            rings.remove_at(i)
            continue
        ring.node.position=geo.local(ring.pos)+Vector3(ring.velocity)*age
        var geometry:ImmediateMesh=ring.node.mesh
        geometry.clear_surfaces()
        var drawing:=false
        var x:Vector3=ring.x
        var axis:Vector3=ring.axis
        var y:=axis.cross(x)
        # Match the 32 recorded sector endpoints. An arc stops at the
        # first skin it encountered instead of passing through the model.
        var radius:=extent*clampf(sqrt(age/.051),.025,1.)
        for j in 32:
            var a:=TAU*j/32.
            var b:=TAU*(j+1)/32.
            var dir0:=x*cos(a)+y*sin(a)
            var dir1:=x*cos(b)+y*sin(b)
            var tail:=dir0*minf(radius,ring.arc[j])
            var tip:=dir1*minf(radius,ring.arc[(j+1)%32])
            if ring.arrival.size()==32:
                var k1:=(j+1)%32
                var t0:=maxf(.000001,ring.arrival[j])
                var t1:=maxf(.000001,ring.arrival[k1])
                # A stopped end cannot pull an indefinitely stretching
                # spoke through the target. Once the sampled sector has
                # arrived, the material glint owns the visible contact.
                if age>=minf(t0,t1):continue
                tail=dir0*float(ring.arc[j])*maxf(age/t0,.001)
                tip=dir1*float(ring.arc[k1])*maxf(age/t1,.001)
            if ring.separate:
                # Separate rod samples retain gaps. Old recordings and the
                # continuous ring connect adjacent recorded endpoints.
                tip=tail.lerp(tip,.6)
            if tail.distance_squared_to(tip)<.000001:continue
            if not drawing:
                geometry.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
                drawing=true
            var tangent:=(tip-tail).normalized()
            var radial:=tangent.cross(axis).normalized()
            var width:=minf(.019,radius*.06)/sqrt(maxf(1.,tail.length()))
            var sides:=[axis*width,radial*width,-axis*width,-radial*width]
            for k in 4:
                var u:Vector3=sides[k]
                var v:Vector3=sides[(k+1)%4]
                for point in [tail+u,tip+u,tip+v,tail+u,tip+v,tail+v]:
                    geometry.surface_set_normal((u+v).normalized())
                    geometry.surface_add_vertex(point)
        if drawing:geometry.surface_end()

static func aerosol_shift(p:Dictionary,age:float)->Vector3:
    # Exponential entrainment. A parcel at rest relative to the air
    # follows the wind exactly without being displaced twice.
    var lag:=(1.-exp(-age*2.4))/2.4
    if p.get("droplets",false):
        return Vector3(p.wind)*age+(Vector3(p.vel)-Vector3(p.wind))*lag+Vector3.DOWN*(9.80665*(age-lag)/2.4)
    return Vector3(p.wind)*age+(Vector3(p.vel)-Vector3(p.wind))*lag+Vector3.UP*(.62+p.heat)*age*age/(1.+age)

func _particles(geo:GEO,view:Camera3D)->void:
    cloud_material.set_shader_parameter("daylight",daylight)
    for p in clouds:
        var pos:=geo.local(p.origin)+Vector3(p.get("offset",Vector3.ZERO))+aerosol_shift(p,maxf(0.,clock-float(p.born)))
        p.pos=pos
        p.depth=(pos-view.global_position).dot(view.global_basis.z)
    clouds.sort_custom(func(a,b):return a.depth<b.depth)
    sprites.visible_instance_count=clouds.size()
    for i in clouds.size():
        var p:Dictionary=clouds[i]
        var age:=maxf(.0,clock-float(p.born))
        var t:=age/float(p.life)
        var diameter:=float(p.diameter)*(.113+.927*sqrt(t)+.43*(1.-exp(-11.*age)))
        sprites.set_instance_transform(i,Transform3D(Basis.IDENTITY,p.pos))
        sprites.set_instance_color(i,p.tint if clock>=p.born else Color.TRANSPARENT)
        sprites.set_instance_custom_data(i,Color(t,diameter,p.heat,p.seed))

func _motor_wake(entry:Dictionary,geo:GEO,center:Vector3,axis:Vector3,aft:float)->void:
    var jet:Array=entry.jet
    if jet.size()<4:return
    var solids:=float(jet[2])
    var ice:=float(jet[3])
    var depth:=float(jet[0])
    # Optical depth drops sharply for a clean motor. Ice has its own
    # lifetime and is supplied by local temperature and humidity.
    var opacity:=1.-exp(-2.35*solids*solids-ice*.87)
    if opacity<.019 or depth<=0.:return
    var wind:=RIG.vec(entry.get("jetWind",[0.,0.,0.]))
    var origin:=center-RIG.vec(entry.axis)*aft+axis*(depth*.29)
    var width:=float(jet[1])*(.36+.23*solids)
    var tint:=Color(.81,.812,.797).lerp(Color(.91,.95,1.),ice)
    _sample("object"+str(int(entry.id)),geo.geo(origin),width,opacity,tint,.46+4.7*solids+3.1*ice,.009,
        axis*depth*4.,(RIG.vec(entry.velocity)-wind).length(),wind)

func _moving(packet:Dictionary,geo:GEO,mode:int)->void:
    var seen:={}
    for entry in packet.objects:
        var id:=int(entry.id)
        var tracer:bool=entry.type==1
        if not sources.has(id):
            var node:=RIG.component(int(entry.type),float(entry.get("boreMm",24.)))
            if tracer:
                var trail:=MeshInstance3D.new()
                var mesh:=CapsuleMesh.new()
                mesh.radius=.014
                mesh.height=1.
                mesh.radial_segments=8
                mesh.rings=2
                mesh.material=bolt_mat
                trail.mesh=mesh
                trail.name="Tracer"
                trail.rotation.x=PI*.5
                node.add_child(trail)
            else:
                var jet:=MeshInstance3D.new()
                jet.name="Burn"
                jet.mesh=BoxMesh.new()
                jet.material_override=motor_material
                jet.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
                node.add_child(jet)
            sources[id]=node
            add_child(node)
        var item:Node3D=sources[id]
        seen[id]=true
        var velocity:=RIG.vec(entry.velocity)
        if entry.has("axis"):
            velocity=RIG.vec(entry.axis)*maxf(2.,velocity.length())
        item.position=geo.local(entry.position)
        if velocity.length()>1.:
            var up:=RIG.vec(entry.up) if entry.has("up") else Vector3.ZERO
            if up.cross(velocity.normalized()).length_squared()>.01:
                item.basis=Basis.looking_at(velocity,up)
            else:
                item.basis=Basis(Quaternion(Vector3.FORWARD,velocity.normalized()))
        RIG.inspect_airborne(item,mode,entry)
        if tracer:
            var streak:Node3D=item.get_node("Tracer")
            streak.visible=mode==0 and entry.get("tracer",true) and float(entry.get("traceLight",1.))>.001
            var bore:=clampf(float(entry.get("boreMm",24.))/24.,.5,1.7)
            var trail:=clampf(velocity.length()*.0018,.05,2.2)
            streak.scale=Vector3(bore,trail,bore)
            streak.position.z=.04*bore+.5*trail
        else:
            var power:=float(entry.get("power",0.))
            var smoke:=float(entry.get("smoke",0.))
            var jet:MeshInstance3D=item.get_node("Burn")
            # The suspension datum isn't always at half length. Use the
            # actual baked aft face, including when playing an older tape.
            var bounds:Array=item.get_meta("extent",[])
            var length_:float=float(bounds[1][2]) if bounds.size()==2 else 1.5
            var pressure:float=entry.get("ambientPa",101325.*exp(-maxf(0.,entry.position[2])/8160.)) # The fallback serves older tapes.
            # Visual articulation is driven only by the change of direction
            # recorded at the physics step. No camera history, free-running
            # actuator clock or extra force is applied to the flight object.
            var stream:=Vector3.BACK
            if item.has_meta("plume_vanes"):
                var rate:=item.basis.transposed()*RIG.vec(entry.get("directionRate",[0.,0.,0.]))
                rate.z=0.
                var offset:Vector3=rate.limit_length(1.)*power
                if entry.has("vane"):offset=item.basis.transposed()*RIG.vec(entry.vane)/.21
                for vane in item.get_meta("plume_vanes"):
                    var hinge:Node3D=vane.get_parent()
                    vane.rotation.y=-.36*offset.dot(hinge.basis.x)
                stream=(Vector3.BACK-offset*.21).normalized()
            if power>.005 and entry.has("jetAxis"):stream=(item.basis.transposed()*RIG.vec(entry.jetAxis)).normalized()
            # New tapes carry the motor's own burn clock. Keep the old
            # scene clock and object seed only for earlier recordings.
            var recorded:bool=entry.has("motorSeconds")
            var phase:=DRIVE.phase_for(int(entry.type) if recorded else id)
            var plume:=DRIVE.apply_sample(jet,length_,stream,power,smoke,pressure,
                float(entry.get("motorSeconds",clock)),phase,mode==0,-1. if recorded else float(id),entry.get("jet",[]))
            var depth:=plume.x
            var expansion:=plume.y
            if entry.has("jet"):
                if power>.005:_motor_wake(entry,geo,item.position,item.basis*stream,length_)
            elif smoke>.01:
                var origin:=item.position+item.basis*(Vector3.BACK*length_+stream*(depth*.17))
                _sample("object"+str(id),geo.geo(origin),(.17+.22*smoke)*expansion,
                    (1.-exp(-smoke*3.06))/sqrt(expansion),Color(.89,.901,.926),2.28+smoke*4.2,.009)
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

func _atmosphere(state:Dictionary)->void:
    var breeze:Array=state.get("wind",[0.,0.,0.])
    drift=Vector3(breeze[1],breeze[2],-breeze[0])
    pressure_pa=float(state.get("staticPa",101325.))
    sound_mps=float(state.get("soundMps",340.))
    rain_mm_h=maxf(.0,float(state.get("atmosphere",{}).get("rain",0.)))

func sync(packet:Dictionary,geo:GEO,aircraft:Dictionary,actor:RIG,view:Camera3D,_dt:float)->void:
    _atmosphere(packet.state)
    var next:float=float(packet.tick)/maxf(30.,float(packet.get("hz",120.)))
    if next<clock:
        last_event=-1
        tracks.clear()
        bursts.clear()
        for ring in rings:ring.node.queue_free()
        rings.clear()
        weapon_sparks.reset()
        sea.reset()
        clouds.clear()
        clock=-1.
    hazard.light_energy=0.
    blast_gas.set_shader_parameter("daylight",daylight)
    clock=next
    for i in range(clouds.size()-1,-1,-1):
        if clock-clouds[i].born>=clouds[i].life:clouds.remove_at(i)
    var newest:=last_event
    for e in packet.events:
        var sequence:=int(e.get("seq",e.tick))
        if sequence>last_event:_event(e,packet)
        newest=maxi(newest,sequence)
    last_event=newest
    active_fuel.clear()
    _burst_volumes(geo)
    weapon_sparks.draw_at(geo,clock,hazard,daylight)
    if actor.mode!=0:weapon_sparks.hide()
    _fuel_wake(packet,geo,view)
    _pieces(packet,geo,aircraft,actor.mode)
    _moving(packet,geo,actor.mode)
    for subject in aircraft.values():
        if not subject.visible or subject.last_pose.is_empty():continue
        _combustion(subject,geo)
        sea.feed(int(subject.last_pose.get("slot",0)),subject.last_pose,geo,subject.position,subject.basis,clock,drift)
    sea.draw_at(geo,clock,daylight,sunward)
    for key in fuel_volumes.keys():
        if active_fuel.has(key):continue
        fuel_volumes[key].queue_free()
        fuel_volumes.erase(key)
    _pressure_front(actor,packet.state,packet.own)
    _condensation(actor,packet.state,packet.own,view)
    if int(packet.own.end)==0:
        _air(geo,actor,packet.state,packet.own,actor.position,actor.basis)
    _finish_trails()
    orient_trails(geo,view)
    _arcs(geo)
    _particles(geo,view)
    _shatter(packet,geo)
