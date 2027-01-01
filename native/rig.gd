# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Single airframe, local origin at the reference mass centre. All dimensions
## are metres. Every instance may pose and damage its own material surfaces.

const PLUME = preload("res://shaders/plume.gdshader")
const REAR_VIEW = preload("res://mirrors.gd")
const PILOT_VIEW = preload("res://panel.gd")
const GLASS=preload("res://shaders/glass.gdshader")
const SKIN=preload("res://shaders/skin.gdshader")
const TAIL_PROFILES=preload("res://tail_profiles.gd")
const TYRE=preload("res://tyre_shape.gd")
const STATIC_MODES:=[0,5,6,4]
const STATIC_ICONS:=["color-palette","layers","pressure","windy"]
const WIKI_MODES:=[0,5,1,2]
const HANGAR_MODES:=[0,1,2,3,4,5,6]
const MODE_ICONS:=["color-palette","cube","grid","temperature","windy","layers","pressure"]
const MODES:=["标准","白模","几何面","热分布","气动载荷","透明结构","材料应力"]
static var transparent_skin:Shader
static var components:Dictionary={}
static var transparent_store:StandardMaterial3D
const DAMAGED_RACK:=4
const NO_READING:=[]
const CORNERS:=[&"c0",&"c1",&"c2",&"c3",&"c4",&"c5",&"c6",&"c7"]
const DOOR_PANELS:=["hinged door","inner leaf","forward leaf","sliding door","door plate","meeting strip"]
const HARDWARE:=["gear swing","strut door","oleo","upright fork","wheel","bogie hinge","torque link","hub",
    "trunnion mount","landing fixture","actuator","hood stay","brake cylinder","brake piston","brake linkage",
    "engine core","compressor","front fan","propeller","blade pitch","flameholder","nozzle liner",
    "station","dry adapter","tank adapter","tank latch","crew member","seated crew","ejection seat",
    "pilot tub","crew compartment","pressure tub","antenna","antenna drive","radar"]

static var round_meshes:Dictionary={}
static var shot_light:ShaderMaterial

static func component(number:int,bore_mm:=24.)->Node3D:
    if number==1:
        var round_:=Node3D.new()
        var body:=MeshInstance3D.new()
        # Instances have their own transform and diagnostic override.
        # The immutable mesh is shared by the whole feed, including on seek.
        var diameter:=clampf(bore_mm,10.,40.)
        if not round_meshes.has(diameter):
            var slug:=CapsuleMesh.new()
            slug.radius=.0005*diameter
            slug.height=slug.radius*(.08/.012)
            slug.radial_segments=12
            slug.rings=3
            var coat:=StandardMaterial3D.new()
            coat.albedo_color=Color("a17853")
            coat.metallic=.67
            slug.material=coat
            round_meshes[diameter]=slug
        body.mesh=round_meshes[diameter]
        body.rotation.x=PI*.5
        round_.add_child(body)
        round_.set_meta("shells",[body])
        return round_
    if number<2:return Node3D.new()
    if not components.has(number):
        var path:=preload("res://components/registry.gd").store(number)
        if path.is_empty():return Node3D.new()
        components[number]=load(path)
    var packed:PackedScene=components[number]
    var sample:Node3D=packed.instantiate() if packed!=null else Node3D.new()
    # Cache only the original shells, before adding internal groups, glow
    # or the tracer. Never mutate a shared PackedScene material.
    sample.set_meta("shells",sample.find_children("*","MeshInstance3D",true,false))
    if number==5:sample.set_meta("plume_vanes",sample.find_children("*_plume_vane","Node3D",true,false))
    return sample

static var bare_store:ShaderMaterial

static func tank_reading(item:Node3D,kg:float,capacity:float,flow:float,leak:float)->void:
    if capacity<=0.:return
    var inset:=item.get_node_or_null("FunctionalGroups")
    if inset!=null and inset.has_method("set_fuel_fraction"):
        inset.call("set_fuel_fraction",clampf(kg/capacity,0.,1.),flow,leak)

# A released store has the same three structural intervals as it did on
# the rail. The inspection shader receives model-space lengths, including
# on an asymmetric shell. Older snapshots have no damage field.
static func inspect_airborne(item:Node3D,which:int,entry:Dictionary)->void:
    if which==0 and entry.get("type",0)==1:
        var tracer:=item.get_node_or_null("Tracer") as MeshInstance3D
        if tracer!=null:
            if shot_light==null:
                shot_light=ShaderMaterial.new()
                shot_light.shader=preload("res://shaders/round_wake.gdshader")
            if tracer.material_override!=shot_light:tracer.material_override=shot_light
            var energy:=maxf(0.,float(entry.get("kineticJ",15000.)))
            tracer.set_instance_shader_parameter("brightness",float(entry.get("traceLight",sqrt(energy/(energy+6000.)))))
    var q:=float(entry.get("qbar",-1.))
    var strain:=Vector4.ZERO
    if which==6 and entry.has("storeStrain"):
        var bounds:Array=item.get_meta("extent",[])
        var values:Array=entry.storeStrain
        if bounds.size()==2 and values.size()==3:
            var low:=float(bounds[0][2])
            var high:=float(bounds[1][2])
            strain=Vector4(values[0],values[1],values[2],.5*(high-low))
            q=.5*(high+low)
    inspect_store(item,which,entry.get("recoveryHeat",-1.),q,-1.,strain)
    if which==5:
        var core:=item.get_node_or_null("FunctionalGroups")
        if core!=null:core.snapshot(entry)

static func inspect_store(item:Node3D,which:int,thermal:=-1.,qbar:=-1.,mount_load:=-1.,strain:=Vector4.ZERO)->void:
    # A removed section must never display a new, full-length cutaway.
    if which==5 and item.has_meta("store_slice"):which=0
    var previous:=int(item.get_meta("diagnostic_mode",0))
    if previous==which and which in [0,1,2,5]:return
    item.set_meta("diagnostic_mode",which)
    if which==5:
        show_core(item,true)
        return
    if previous==5:show_core(item,false)
    var value:=Vector4(which,thermal,qbar,mount_load)
    for mesh:MeshInstance3D in item.get_meta("shells",[]):
        if previous!=which:
            var material:=mesh.mesh.surface_get_material(0)
            if not material is ShaderMaterial or material.shader!=SKIN:
                if bare_store==null:
                    bare_store=ShaderMaterial.new()
                    bare_store.shader=SKIN
                mesh.material_override=bare_store if which!=0 else null
        mesh.set_instance_shader_parameter("store_field",value)
        if which==6:mesh.set_instance_shader_parameter("store_damage",strain)

# This is a colour-coded illustration of the functional groups used in
# the simulator. The generated cores are restricted to inspection views.
static func show_core(item:Node3D,enabled:bool)->void:
    var inset:=item.get_node_or_null("FunctionalGroups") as Node3D
    if enabled and inset==null:
        var extent:Array=item.get_meta("extent",[])
        if extent.size()!=2:return
        var kind:=str(item.get_meta("type","")).trim_prefix("store-").to_int()
        var cutaway:=preload("res://store_cutaway.gd").new()
        cutaway.build(kind,extent)
        item.add_child(cutaway)
        inset=cutaway
    if inset==null:return
    inset.visible=enabled
    if enabled and transparent_store==null:
        transparent_store=StandardMaterial3D.new()
        transparent_store.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
        transparent_store.albedo_color=Color(.56,.79,.96,.16)
        transparent_store.roughness=.34
    for shell:MeshInstance3D in item.get_meta("shells",[]):
        shell.material_override=transparent_store if enabled else null

func _fit_store(node:Node3D,number:int)->void:
    if int(node.get_meta("installed",0))==number:return
    node.set_meta("installed",number)
    for old in node.get_children():
        node.remove_child(old)
        old.queue_free()
    if number>1:
        var store:=component(number)
        node.add_child(store)
        if mode!=0:inspect_store(store,mode)

var id := ""
var mig := false
var eye := Vector3.ZERO
var asset: Node3D
var parts: Array = []
var actuators: Array[Dictionary] = []
var wing_surfaces := [[],[]]
var propeller_exposure:RefCounted
var shutter_seconds:=.004
var rib_stations:Array=[]
var seam:=0
var displacements:=PackedFloat32Array()
var field:ImageTexture
var rails_live:=false
var load_view:MeshInstance3D
var overhead:Array=[]
var masks:Node3D
var skeleton:ImageTexture
var materials:Array[ShaderMaterial]=[]
var shells:Array[MeshInstance3D]=[]
var shell_coats:Array[ShaderMaterial]=[]
var rain_sample:Image
var rain_field:ImageTexture
var last_rain:=Color(0.,0.,0.,0.)
var livery:=0
var factory_paint:Dictionary[ShaderMaterial,Texture2D]={}
var internal:Array[Node3D]=[]
# Each entry is a set of independent, per-instance materials. An outer
# panel and a centre section can share fuel without sharing a carrier.
var tank_coats:Array=[[],[],[]]
var tank_readings:Array=[]

static func bay_tag(label:String)->String:
    var key:=label.left(5)
    if key in ["tank1","tank2","tank3"] and label in [key+" bay",key+" bay outer"]:return key
    return ""

static func wall_number(label:String)->int:
    if label.begins_with("fuel wall "):return label.trim_prefix("fuel wall ").to_int()
    if label.begins_with("wing wall "):return -2-label.trim_prefix("wing wall ").to_int()
    return -1

static func fuel_ink(coat:ShaderMaterial,reading:Dictionary,body:bool,chamber:=-1)->void:
    # Old tapes and remote aircraft without instrument data stay unpainted.
    var fill:=float(reading.get("fill",-1.))
    var plane:Array=reading.get("bodySurface",[]) if body else []
    var chambers:Array=reading.get("chambers",[])
    if chamber>=0 and chamber<chambers.size():
        plane=chambers[chamber].get("surface",[])
        # A charged standpipe and accumulator contribute to the mass
        # reading. The visible free surface only bounds the mobile pool.
        fill=float(chambers[chamber].get("mobileFill",chambers[chamber].get("fill",fill)))
    elif chamber<=-2 and reading.has("panelFill"):
        fill=reading.panelFill
        var d:Array=reading.get("panelDown",[])
        var levels:Array=reading.get("panelLevels",[])
        var index:=-2-chamber
        var individual:Array=reading.get("panelFills",[])
        if index<individual.size():fill=float(individual[index])
        if d.size()==3 and index<levels.size() and fill>0. and fill<1. and vec(d).length_squared()>.5:
            plane=[d[0],d[1],d[2],levels[index]]
    elif not body and reading.has("rootFill"):
        fill=reading.rootFill
    coat.set_shader_parameter("fuel_fraction",fill)
    coat.set_shader_parameter("fuel_plane",Vector4(plane[0],plane[1],plane[2],plane[3]) if plane.size()==4 else Vector4.ZERO)

func _show_fuel()->void:
    for i in tank_coats.size():
        var reading:Dictionary=tank_readings[i] if i<tank_readings.size() else {}
        for entry in tank_coats[i]:fuel_ink(entry[0],reading,entry[1],entry[2])
var active_field:=false
var remote_cuts:Array=[]
var mode:=0
var last_lattice:=PackedFloat32Array()
var crew_index:=0
var framing_points:=PackedVector3Array()
var framing_center:=Vector3.ZERO
var framing_radius:=0.
var surfaces: Dictionary = {}
var emitters: Array[Dictionary]=[]
var landing_beams:Array[SpotLight3D]=[]
var nozzles: Array[Dictionary]=[]
var broken: Dictionary={}
var damaged_surfaces:Dictionary={}
var finish_age:=-1.
var flight_deck: Node3D
var hide_for_pit: Array[Node3D]=[]
var centre_front:=INF
var reflected_shell:Dictionary[MeshInstance3D,int]={}
var in_pit := false
var last_pose: Dictionary={}

static func vec(v: Array) -> Vector3:
    return Vector3(v[0],v[1],v[2])

static func orientation(v: Array) -> Basis:
    return Basis.from_euler(Vector3(deg_to_rad(v[1]),-deg_to_rad(v[2]),-deg_to_rad(v[0])))

# A complete exterior that is switched off can still be shown.
var source:=""

func open(model: String, pilot := false) -> bool:
    id=model
    mig=id=="MiG-29A"
    var filename:=source if not source.is_empty() else preload("res://components/registry.gd").exterior(id)
    if filename.is_empty():
        push_error("Missing native aircraft asset "+id)
        return false
    var packed: PackedScene=load(filename)
    asset=packed.instantiate()
    add_child(asset)
    skeleton=ImageTexture.create_from_image(Image.create_empty(64,64,false,Image.FORMAT_RGBAF))
    eye=asset.get_meta("eye",Vector3.ZERO)
    var plan:Dictionary=asset.get_meta("plan",{})
    if not plan.is_empty():
        rib_stations=plan.ribs
        seam=int(plan.division)
        displacements.resize(11*4*4)
        field=ImageTexture.create_from_image(_field_map())
    # Legacy damage IDs are stable. The two wet wing supports and the
    # centreline extend the existing eight rails through member 34.
    parts.resize(35)
    for node in asset.get_children():
        var section:=int(node.get_meta("part",-1))
        if section>=0:
            if section>=parts.size():parts.resize(section+1)
            parts[section]=node
            if section in [0,1]:
                hide_for_pit.append(node)
    # Fixed liners belong to the airframe even when the wheel departs.
    # Older baked scenes parented them to the retracting leg assembly.
    if parts[13]!=null and parts[1]!=null:
        for child in parts[13].get_children():
            if child.get_meta("label","") in ["nose wheel well","bay lining","gear bay","wheel well"]:
                child.reparent(parts[1],false)
                child.set_meta("part",1)
                for surface in child.find_children("*","Node3D",true,false):
                    surface.set_meta("part",1)
    # A 737 engine assembly is authored in aircraft coordinates, with its
    # origin at the fuselage. Its fan axis gives the actual pylon station.
    if id=="B737-800" and rib_stations.size()>1:
        for member in [7,8]:
            var pod:Node3D=parts[member]
            if pod==null or pod.get_meta("followsWing",false):continue
            for child in pod.get_children():
                if child.get_meta("label","")!="front fan":continue
                pod.set_meta("followsWing",true)
                pod.set_meta("pylon_station",child.position.x)
                break
    _index(asset)
    var bounds:Array=asset.get_meta("extent",[])
    if bounds.size()==2:
        var low:=vec(bounds[0])
        var high:=vec(bounds[1])
        framing_center=(high+low)*.5
        framing_radius=(high-low).length()*.5
        # The actual planform supplies the silhouette of the swept
        # panels. An axis-aligned span box adds large empty corners.
        for rib in rib_stations:
            for sign_ in [-1.,1.]:
                for edge in [1,2]:
                    for height_ in [-.5,.5]:
                        framing_points.append(Vector3(sign_*rib[0],rib[3]+height_*rib[4],rib[edge]))
        if framing_points.is_empty():
            for i in 8:framing_points.append(AABB(low,high-low).get_endpoint(i))
        for point in framing_points:framing_radius=maxf(framing_radius,(point-framing_center).length())
    for member in internal:member.visible=false
    if pilot and not preload("res://components/registry.gd").ai_only(id):
        # A centre barrel entirely aft of the pilot is also the roof
        # over the engines. Keep that real surface in both views. Some
        # older keels enclose the pilot, so their exterior still needs
        # the cutaway. Allow for head travel and the camera near plane.
        if is_finite(centre_front) and centre_front>eye.z+.18:
            hide_for_pit.erase(parts[0])
        if REAR_VIEW.fitted(id):
            for section in hide_for_pit:
                for surface:MeshInstance3D in section.find_children("*","MeshInstance3D",true,false):
                    reflected_shell[surface]=surface.layers
        flight_deck=PILOT_VIEW.new()
        add_child(flight_deck)
        flight_deck.position=eye
        flight_deck.open(id)
        flight_deck.visible=false
    return true

func set_livery(index:int)->void:
    if index==livery:return
    var sheets:=preload("res://liveries.gd").sheets(id,index)
    if sheets.is_empty():index=0
    if index==livery:return
    # Cache the original materials only on demand. Paint and grain
    # have distinct resources. Preserve hinges, damage and finish data.
    if factory_paint.is_empty():
        for coat in materials:
            if coat.shader!=SKIN and coat.shader!=transparent_skin:continue
            var tex:=coat.get_shader_parameter("paint") as Texture2D
            if tex!=null:factory_paint[coat]=tex
    var replacements:Dictionary[ShaderMaterial,Texture2D]={}
    var matched:Dictionary={}
    for coat in factory_paint:
        var original:=factory_paint[coat]
        var key:=original.resource_name
        var replacement:=sheets.get(key) as Texture2D
        if replacement!=null:
            matched[key]=true
            replacements[coat]=replacement
    # A paint pack for another bake must not leave half an old
    # registration or emblem on the airframe.
    if matched.size()!=sheets.size():
        replacements.clear()
        index=0
    for coat in factory_paint:
        coat.set_shader_parameter("paint",replacements.get(coat,factory_paint[coat]))
    livery=index

func prepare_exposure(quality:int)->void:
    if RenderingServer.get_current_rendering_method()!="forward_plus":return
    if not actuators.any(func(a:Dictionary):return a.label=="propeller"):return
    propeller_exposure=preload("res://propeller_exposure.gd").new()
    propeller_exposure.bind(actuators,quality)

func _index(node: Node3D,in_duct:=false,occupant:=false,mechanism:=false) -> void:
    var label:=str(node.get_meta("label",""))
    var part:=int(node.get_meta("part",-1))
    var engine:=int(node.get_meta("engine",1 if part==8 else (2+part-16 if part>=16 and part<24 else 0)))
    in_duct=in_duct or label in ["intake duct","front fan","intake collar","bypass vent","intake ramp"] or (id=="F-15C" and part in [7,8])
    # Pilot and chair belong to their own assembly. A hole in the
    # pressure shell must not apply a second cut through a living pilot.
    if label in ["crew member","seated crew"]:
        node.set_meta("crew_index",crew_index)
        crew_index+=1
    elif label=="ejection seat":node.set_meta("crew_index",0)
    occupant=occupant or node.has_meta("crew_index")
    # Resolve function once while walking the assembly. A fairing or
    # removable door can belong to the same numbered part as the gear.
    if part>=0 and part<parts.size() and node==parts[part]:
        mechanism=part in [13,14,15] or part>=35
    if label in DOOR_PANELS or label in ["gear fairing","wheel fairing","axle fairing","well lining","bay lining"]:
        mechanism=false
    elif occupant or label in HARDWARE or node.has_meta("pylon"):
        mechanism=true
    if label=="oxygen station":overhead.append(node)
    if node.has_meta("pylon"):parts[part]=node
    # A panel cut from a wing belongs to the gear for release and damage,
    # but its contour shares the bending field of the surrounding skin.
    if label in ["hinged door","forward leaf","inner leaf"] and part in [14,15] and rib_stations.size()>1:
        var fitting:Dictionary=node.get_meta("motion",{})
        var on_wing:=absf(node.position.x)>=float(rib_stations[0][0]) or bool(fitting.get("spans_root",false))
        if fitting.has("door_axis") and on_wing and not parts[part].get_meta("followsWing",false):
            fitting=fitting.duplicate()
            fitting.wing_pin=[node.position.x,float(fitting.get("closed_y",node.position.y)),node.position.z]
            node.set_meta("motion",fitting)
            node.set_meta("wing_gate",true)
            parts[part].set_meta("wing_recess",true)
    # A leg can turn in the wing while its wheel cover hangs on the fuselage.
    if label=="gear swing" and part in [14,15] and rib_stations.size()>1 and node.get_meta("motion",{}).get("wing_bearing",false):
        parts[part].set_meta("wing_recess",true)
    if node.get_meta("internals",false):internal.append(node)
    var side:=int(node.get_meta("side",-1 if part in [3,5,7,9,11,14] or (part>=24 and part%2==0) else 1))
    if node is MeshInstance3D:
        # Navigation lamps have no path through the opaque intake walls.
        if in_duct:node.layers=16
        if not surfaces.has(part):
            surfaces[part]=[]
        surfaces[part].append(node)
        var current:Material=node.mesh.surface_get_material(0)
        if current is ShaderMaterial and current.shader==GLASS and part>=0 and part<=2:
            var pane:ShaderMaterial=current.duplicate()
            var local:=Transform3D.IDENTITY
            var parent:Node3D=node
            while parent!=asset:
                local=parent.transform*local
                parent=parent.get_parent()
            pane.set_shader_parameter("reference",Projection(local))
            pane.set_shader_parameter("skeleton",skeleton)
            pane.set_shader_parameter("member",part)
            materials.append(pane)
            node.set_surface_override_material(0,pane)
        if current is ShaderMaterial and current.shader==SKIN:
            var coat:ShaderMaterial=current.duplicate()
            # Older packed resources lost their origin on import. Read the
            # unanimated material transform at bind time, before any pose.
            var rest:=Transform3D.IDENTITY
            var link:Node3D=node
            while link!=asset:
                rest=link.transform*rest
                link=link.get_parent()
            if not node.get_meta("inside_part",false) and not node.get_meta("spar",false) and part<24:
                var bounds:AABB=node.get_aabb()
                if part==0:centre_front=minf(centre_front,(rest*bounds).position.z)
                for i in 8:framing_points.append(rest*bounds.get_endpoint(i))
            if node.get_parent().get_meta("wing_gate",false):
                # The hangar mesh is baked gear-down. Resample the same
                # wing points the door was cut from, in the shut pose.
                var gate:Node3D=node.get_parent()
                var pin:=vec(gate.get_meta("motion").wing_pin)
                var outer:=rest*node.transform.affine_inverse()*gate.transform.affine_inverse()
                rest=outer*Transform3D(Basis.IDENTITY,pin)*node.transform
                var table:=PackedVector4Array()
                table.resize(10)
                for k in rib_stations.size():
                    var rib:Array=rib_stations[k]
                    table[k]=Vector4(rib[0],rib[1],rib[2],rib[3])
                coat.set_shader_parameter("ribs",table)
                coat.set_shader_parameter("rib_count",rib_stations.size())
                coat.set_shader_parameter("spar",Vector3(rib_stations[0][0],rib_stations[seam][0],rib_stations.back()[0]))
                node.set_meta("spar",true)
            coat.set_shader_parameter("reference",Projection(rest))
            var collar:Node3D=node.get_parent()
            var bay:=bay_tag(str(collar.get_meta("label","")))
            if not bay.is_empty():
                var index:=wall_number(label)
                tank_coats[int(bay.right(1))-1].append([coat,part in [0,1,2],index])
            if collar.get_meta("label","")=="variable nozzle":
                var origin:Vector3=collar.get_parent().position
                coat.set_shader_parameter("outlet",Vector4(origin.x,origin.y,origin.z,float(collar.get_meta("extension",.7))))
            if node.get_meta("spar",false):
                var channel:=["flap","aileron","leading edge"].find(str(node.get_meta("joint","")))
                if channel>=0:wing_surfaces[0 if side<0 else 1].append([node,channel])
                coat.set_shader_parameter("rails",field)
            # The rigid tip caps and suspended loads already follow their
            # carrier's local frame. Only apply the pylon-relative strain.
            if occupant:node.set_meta("seat_assembly",true)
            coat.set_shader_parameter("member",-1 if occupant or node.get_meta("supported",false) else part)
            # Rotating meshes are rigid in the bearing. Elastic displacement
            # belongs to the trunnion, never to a point on the rolling tyre.
            if (part>=13 and part<=15) or part>=35:
                coat.set_shader_parameter("rigid_link",true)
            coat.set_shader_parameter("under_skin",node.get_meta("inside_part",false))
            if part>=9 and part<=12:TAIL_PROFILES.bind(coat,id,part)
            coat.set_shader_parameter("skeleton",skeleton)
            materials.append(coat)
            node.set_surface_override_material(0,coat)
            if not node.get_meta("inside_part",false) and not mechanism:
                shells.append(node)
                shell_coats.append(coat)
        var coating:=str(node.get_meta("surface",""))
        if coating in ["exhaust","hot ring"]:
            # Previous baked standby poses included a constant blue
            # emitter. Thermal glow belongs to this instance's live EGT
            # and afterburner state, including when loading older scenes.
            var pipe_material:=node.get_surface_override_material(0) as ShaderMaterial
            if pipe_material and pipe_material.shader==SKIN:
                pipe_material.set_shader_parameter("lamp",Vector3.ZERO)
            nozzles.append({"node":node,"index":engine,"ring":coating=="hot ring"})
    if label in ["runway lens","fixed landing light"]:
        var beam:=SpotLight3D.new()
        var taxi:=mig and part==13
        beam.name="Runway beam"
        beam.light_color=Color("fff1d4")
        beam.light_energy=4.7 if taxi else 11.2
        beam.spot_range=78. if taxi else 188.
        beam.spot_angle=18. if taxi else 10.4
        beam.spot_angle_attenuation=1.47
        beam.spot_attenuation=.78
        beam.light_specular=.16
        # The projector starts just ahead of the actual optical glass.
        beam.position.z=-.035
        beam.light_cull_mask=0xfffff & ~(4|16|REAR_VIEW.DUCT_LAYER)
        beam.light_volumetric_fog_energy=.27
        beam.distance_fade_enabled=true
        beam.distance_fade_begin=370.
        beam.distance_fade_length=125.
        node.add_child(beam)
        landing_beams.append(beam)
        node.visible=false
    # Centreline anti-collision lamps have no port/starboard side.
    var fuselage_beacon:=label=="lamp" and part in [0,1,2]
    if fuselage_beacon:label="beacon"
    if label in ["lamp","beacon"]:
        var lamp:=OmniLight3D.new()
        lamp.light_color=Color("ff2715") if fuselage_beacon else Color("fff1e1") if label=="beacon" else (Color("ff2715") if side<0 else Color("15ee68"))
        lamp.omni_range=2.4 if label=="beacon" else 1.19
        lamp.omni_attenuation=1.74
        lamp.light_energy=1.12 if label=="beacon" else .49
        lamp.position=Vector3(0.,-.038 if fuselage_beacon and node.position.y<0. else .038,0.)
        lamp.light_cull_mask=0xfffff & ~(4|16|REAR_VIEW.DUCT_LAYER)
        lamp.distance_fade_enabled=true
        lamp.distance_fade_begin=85.
        lamp.distance_fade_length=47.
        node.add_child(lamp)
    if label=="plume":
        _jet(node,engine)
        return
    # A separate elevator is hinged to a flexible carrier. Apply the
    # vertical mode once, to the carrier bearing both fixed skin and flap.
    if part in [11,12] and node.get_meta("motion",{}).get("tail_mount",false):
        label="tail carrier"
    if part in [9,10] and node==parts[part]:
        for child in node.get_children():
            if child.get_meta("label","") in ["elevator journal","foreplane journal"]:
                label="tail carrier"
                node.set_meta("carries_elevator",true)
                break
    if label in ["gear swing","hinged door","oleo","upright fork","bogie hinge","torque link","wheel","forward leaf","inner leaf","runway lens","canopy hinge","ejection seat","crew member","seated crew","antenna","tracking head","flap","leading edge",
            "aileron","stabilator","tail carrier","rudder","airbrake","dorsal brake","roll spoiler","brake cylinder","brake piston","inlet cowl","intake ramp","louvre",
            "lamp","beacon","station","dry adapter","tank adapter","tank latch","store","sliding door","door carriage","variable nozzle","sweep hinge","propeller","front fan","intake cone",
            "droop nose","engine gauge","hood stay","windshield wiper","blade pitch","linked yoke","linked column","turboprop lever","fixed landing light","landing lamp","yoke grip"] or node.get_meta("followsWing",false):
        var axis: Vector3=vec(node.get_meta("axis",[1,0,0]))
        actuators.append({"tyres":[],"node":node,"label":label,"part":part,"side":side,"axis":axis.normalized(),
            "engine":engine,"slot":int(node.get_meta("slot",0)),"base":node.transform,
            "leg":int(node.get_meta("leg",part-32 if part>=35 else part-13)),
            "follow":node.get_meta("followsWing",false),"extension":float(node.get_meta("extension",0.))})
    var wheel:Dictionary=actuators.back() if label=="wheel" else {}
    for child in node.get_children():
        if child is Node3D:
            _index(child,in_duct,occupant,mechanism)
    if label=="wheel" and node.has_meta("casing"):
        # The baker measured bead and outer radius. The coats exist only now.
        for face in node.find_children("*","MeshInstance3D",true,false):
            if not face.get_meta("rubber",false):continue
            var coat:=face.get_surface_override_material(0) as ShaderMaterial
            if coat==null:continue
            var axle:Vector3=TYRE.frame(node,face).affine_inverse().origin
            var rim:Array=node.get_meta("casing")
            coat.set_shader_parameter("casing",Vector4(axle.y,axle.z,rim[0],rim[1]))
            coat.set_meta("axle",axle.x)
            wheel.tyres.append(coat)

# One texel per aircraft. Do not upload one uniform per panel per frame.
func set_rain_flux(flux:Vector3,speed:float)->void:
    var sample_:=Color(flux.x,flux.y,flux.z,speed)
    if sample_==last_rain:return
    last_rain=sample_
    if rain_sample==null:
        rain_sample=Image.create_empty(1,1,false,Image.FORMAT_RGBAF)
        rain_sample.set_pixel(0,0,sample_)
        rain_field=ImageTexture.create_from_image(rain_sample)
        for coat in shell_coats:coat.set_shader_parameter("rain_flux",rain_field)
    else:
        rain_sample.set_pixel(0,0,sample_)
        rain_field.update(rain_sample)

func load_field(values:PackedFloat32Array)->void:
    var valid:=values.size()==64*64*4
    if valid:
        last_lattice=values
        skeleton.update(Image.create_from_data(64,64,false,Image.FORMAT_RGBAF,values.to_byte_array()))
    if valid!=active_field:
        active_field=valid
        for m in materials:m.set_shader_parameter("structure_active",valid)

func inspect(which:int)->void:
    var choice:=clampi(which,0,MODES.size()-1)
    if choice==mode:return
    var shell_change:=(mode==5)!=(choice==5)
    mode=choice
    if mode==5 and transparent_skin==null:
        transparent_skin=Shader.new()
        var original:=SKIN.code
        var cut:=original.rfind("}")
        transparent_skin.code=original.substr(0,cut)+"\n    ALPHA=.158;\n}"
    for item in internal:item.visible=mode in [3,5,6]
    for action in actuators:
        if action.label=="store" and action.node.get_child_count()>0:
            inspect_store(action.node.get_child(0),mode)
    if shell_change:
        # The shaders have exactly the same uniforms. Godot keeps their
        # values on the same material when switching the render pass.
        var target:Shader=transparent_skin if mode==5 else SKIN
        for coat in shell_coats:coat.shader=target
    for m in materials:m.set_shader_parameter("inspection",choice)
    if choice==5:_show_fuel()

static func exhaust_volume(r:float,depth:float,variation:float)->MeshInstance3D:
    var plume:=MeshInstance3D.new()
    var hull:=BoxMesh.new()
    hull.size=Vector3(r*2.42,r*2.42,depth)
    var surface:=ShaderMaterial.new()
    surface.shader=PLUME
    surface.set_shader_parameter("radius",r)
    surface.set_shader_parameter("length_m",depth)
    surface.set_shader_parameter("seed",variation)
    # Shift the volume front to the nozzle and collapse only its optical
    # density at idle. Ray marching is confined to the local exhaust box.
    var geometry:=hull.get_mesh_arrays()
    var vertices:PackedVector3Array=geometry[Mesh.ARRAY_VERTEX]
    for i in vertices.size():
        vertices[i].z+=depth*.5
    geometry[Mesh.ARRAY_VERTEX]=vertices
    var box:=ArrayMesh.new()
    box.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,geometry)
    box.surface_set_material(0,surface)
    plume.mesh=box
    plume.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    return plume

func _jet(frame: Node3D,index: int) -> void:
    if asset.get_meta("role","") in ["liner","bomber"] or id in ["B737-800","Trident-1E","A340-313"]:return
    var r:=.579 if id=="F-15C" else .499 if mig else (.435 if id=="F-20" else .335 if id=="J-7G" else .282 if id=="F-5A" else .313)
    if frame.has_meta("extension"):
        r=float(frame.get_meta("extension"))
    var depth:=4.15 if id=="F-15C" else 3.81 if mig else 3.52 if id=="F-20" else 2.95 if id=="J-7G" else 2.55
    var plume:=exhaust_volume(r,depth,index*1.748)
    frame.basis=Basis.IDENTITY
    frame.add_child(plume)
    var glow:=OmniLight3D.new()
    glow.light_color=Color("ff9a46")
    glow.omni_range=3.3
    glow.light_energy=0.
    glow.position.z=.32
    glow.shadow_enabled=false
    frame.add_child(glow)
    emitters.append({"node":plume,"lamp":glow,"index":index,"frame":frame,
        "exit_m":float(frame.get_meta("motion",{}).get("exit_m",0.))})

func inside(enable: bool) -> void:
    if flight_deck==null or in_pit==enable:
        return
    in_pit=enable
    flight_deck.visible=enable
    if mig:
        for index in [3,4,7,8]:
            for mesh in surfaces.get(index,[]):
                mesh.set_instance_shader_parameter("cabin_cut",Vector4(eye.x,eye.y,eye.z,float(enable)))
    # Visibility on a common parent would remove the nose and spine
    # from the mirrors too. Reassign the existing geometry only on F1
    # transitions. Structural failure can still hide the entire member.
    if reflected_shell.is_empty():
        for p in hide_for_pit:
            p.visible=not enable and not broken.has(int(p.get_meta("part",-1)))
    else:
        for surface in reflected_shell:
            var original:int=reflected_shell[surface]
            surface.layers=(REAR_VIEW.DUCT_LAYER if original==16 else REAR_VIEW.HULL_LAYER) if enable else original

func _field_map() -> Image:
    return Image.create_from_data(11,4,false,Image.FORMAT_RGBAF,displacements.to_byte_array())

func _rails(rails:Array,servos:Array,ailerons:Array) -> void:
    if field==null:return
    var update:bool=rails.size()==2 and rails[0].size()==66 and rails[1].size()==66
    if update:
        for side in 2:
            var values:Array=rails[side]
            for i in 11:
                for edge in 2:
                    var first:=6*i+3*edge
                    var dest:=4*(i+11*(side*2+edge))
                    for k in 3:
                        displacements[dest+k]=float(values[first+k])*.0001
        field.update(_field_map())
    elif rails_live:
        displacements.fill(0.)
        field.update(_field_map())
    rails_live=update
    if servos.size()!=2:return
    for side in 2:
        for surface in wing_surfaces[side]:
            var angle:float=servos[side][int(surface[1])]
            # A wing with several roll surfaces sends the ends and the angle of
            # each. The model may have fewer, so each follows the nearest.
            if surface[1]==1 and ailerons.size()==2 and not ailerons[side].is_empty():
                var row:Array=ailerons[side]
                if surface.size()<3:
                    var middle:=_station(surface[0])
                    var best:=0
                    for k in range(0,row.size(),3):
                        if absf(row[k]+row[k+1]-2.*middle)<absf(row[best]+row[best+1]-2.*middle):best=k
                    surface.append(best+2)
                angle=row[surface[2]]
            surface[0].set_instance_shader_parameter("modal",Vector3(angle,0.,0.))

func _point(i:int,frozen:Variant=null) -> Vector3:
    if frozen!=null:
        var station:=(i>>2)%22
        var j:=6*(station%11)+(3 if station>=11 else 0)
        return Vector3(frozen[j],frozen[j+1],frozen[j+2])*.0001
    return Vector3(displacements[i],displacements[i+1],displacements[i+2])

# The tail bends about its root rib, which stays on the fuselage. The surface
# and its elevator turn as one piece through the slope of the chord line from
# the root to the tip. Older recordings carry one travel for both sides.
func _tail_bend(p:Dictionary,side:int)->Transform3D:
    var root:=TAIL_PROFILES.root_rib(id)
    if root.is_empty():return Transform3D.IDENTITY
    var travel:=float(p.tailBend[0 if side<0 else 1]) if p.has("tailBend") else float(p.get("tailFlex",0.))
    var turn:=Basis(Vector3.BACK,side*atan2(travel,root[2]))
    var pin:=Vector3(side*root[0],root[1],0.)
    return Transform3D(turn,pin-turn*pin)

func _support(node:Node3D,base:Transform3D,frozen:Variant=null) -> void:
    if not rails_live and frozen==null:
        node.transform=base
        return
    var fitting:Dictionary=node.get_meta("motion",{})
    var fixed_bearing:=fitting.has("wing_pin")
    var p:=vec(fitting.wing_pin) if fixed_bearing else base.origin
    var pylon:=node.has_meta("pylon_station")
    if pylon:p.x=node.get_meta("pylon_station")
    var start:=float(rib_stations[0][0])
    var divide:=float(rib_stations[seam][0])
    var end:=float(rib_stations.back()[0])
    var x:=clampf(absf(p.x),start,end)
    var pitch:=.2*((divide-start) if x<divide else (end-divide))
    var index:=(x-start)/pitch if x<divide else 5.+(x-divide)/pitch
    var first:=clampi(int(index),0,9)
    var off:=4*(first+(0 if p.x<0. else 22))
    var a:=_point(off,frozen)
    var b:=_point(off+4,frozen)
    var c:=_point(off+44,frozen)
    var d:=_point(off+48,frozen)
    var t:=index-first
    var front:=a.lerp(b,t)
    var back:=c.lerp(d,t)
    var j:=1
    while j<rib_stations.size()-1 and x>float(rib_stations[j][0]):
        j+=1
    var lo:Array=rib_stations[j-1]
    var hi:Array=rib_stations[j]
    var scale:=1./float(hi[0]-lo[0])
    var fraction:=(x-float(lo[0]))*scale
    var leading:=lerpf(lo[1],hi[1],fraction)
    var trailing:=lerpf(lo[2],hi[2],fraction)
    if pylon:
        # Refer the rigid assembly to the front spar, including the
        # lever from the bearing to the fan. Never integrate frame deltas.
        p.z=lerpf(leading,trailing,.18)
        p.y=lerpf(lo[3],hi[3],fraction)
    var v:=clampf((p.z-leading)/(trailing-leading),-.28,1.28)
    if fixed_bearing:
        # Align the pod, all four door leaves, stops and leg at the same
        # material station used for wheel and fairing contact in the core.
        node.transform=Transform3D(base.basis,base.origin+front.lerp(back,v))
        return
    if not pylon and frozen==null and active_field and int(node.get_meta("part",-1))<24:
        var sx:=clampi(int(index*5.),0,49)
        var sy:=(36 if p.x<0. else 48)+clampi(int(v*12.),0,11)
        var attached:=false
        for n in range(maxi(0,sx-1),mini(50,sx+2)):
            if last_lattice[(sy*64+n)*4+3]<.999:attached=true
        node.visible=attached and not broken.has(int(node.get_meta("part",-1)))
    var dz:=(back-front)/(trailing-leading)
    var axis_slope:=lerpf(hi[1]-lo[1],hi[2]-lo[2],v)*scale
    var dx:=signf(p.x)*((b-a).lerp(d-c,v)/pitch-dz*axis_slope)
    var lateral:=(Vector3.RIGHT+dx).normalized()
    var up:=(Vector3.BACK+dz).cross(lateral).normalized()
    var rotation:=Basis(lateral,up,lateral.cross(up))
    node.transform=Transform3D(rotation*base.basis,p+front.lerp(back,v)+rotation*(base.origin-p))

func restore_structure()->void:
    for part in broken:
        if parts[part]!=null:parts[part].visible=not (in_pit and reflected_shell.is_empty() and parts[part] in hide_for_pit)
    broken.clear()
    if damaged_surfaces.is_empty():return
    for item in internal:item.visible=mode in [3,5,6]
    for part in damaged_surfaces:
        var offsets:bool=damaged_surfaces[part]
        for skin:MeshInstance3D in surfaces[part]:
            skin.set_instance_shader_parameter("failure",Vector4.ZERO)
            if offsets and not skin.get_meta("spar",false):
                for name_ in CORNERS:skin.set_instance_shader_parameter(name_,Vector3.ZERO)
    damaged_surfaces.clear()

# A room snapshot carries only the holes. Marking an otherwise empty
# texture as a structural field would overwrite real wing and strut poses.
func _remote_openings(damage:Array)->void:
    var sparse:=[]
    if not active_field:
        for row in damage:
            if not row.has("openings") or not row.has("skinOrigin"):continue
            var id:=int(row.id)
            if id>=0 and id<24:sparse.append([id,row.skinOrigin,row.openings])
    if sparse==remote_cuts:return
    if not sparse.is_empty():
        var pixels:=PackedFloat32Array()
        pixels.resize(64*64*4)
        for entry in sparse:
            var id:=int(entry[0])
            var count:=mini(14,entry[2].size())
            pixels[(id*64+27)*4+3]=count
            for k in 3:pixels[id*256+k]=entry[1][k]
            for j in count:
                for k in 4:pixels[((id+36)*64+50+j)*4+k]=entry[2][j][k]
        last_lattice=pixels
        skeleton.update(Image.create_from_data(64,64,false,Image.FORMAT_RGBAF,pixels.to_byte_array()))
    elif not active_field:last_lattice.clear()
    if sparse.is_empty()!=remote_cuts.is_empty():
        for m in materials:m.set_shader_parameter("openings_only",not sparse.is_empty())
    remote_cuts=sparse

func _wear(damage: Array) -> void:
    _remote_openings(damage)
    for state in damage:
        var part:=int(state.id)
        if part<0 or part>=parts.size() or parts[part]==null:
            continue
        var section:Node3D=parts[part]
        if state.detached:
            if not broken.has(part):
                broken[part]=true
                section.visible=false
            continue
        if not surfaces.has(part):
            continue
        damaged_surfaces[part]=state.has("offsets") or damaged_surfaces.get(part,false)
        if state.get("lostSkin",0.)>.00001 or state.get("openedM2",0.)>0.:
            for item in internal:
                if int(item.get_meta("part",-1))==part:item.visible=true
        var center:=vec(state.get("center",[0,0,0]))
        var half:=vec(state.get("half",[1,1,1]))
        # Reduced load capacity by itself cannot tear visible paint.
        var marked:bool=state.get("lostSkin",0.)>0. or state.get("openedM2",0.)>0. or state.get("plastic",0.)>0. or state.fire>.0
        var value:=Vector4(center.x,center.y,center.z,clampf(1.0-state.health+state.fire*.33,.0001,1.0) if marked else .0)
        for mesh in surfaces[part]:
            if mesh.get_meta("seat_assembly",false):continue
            mesh.set_instance_shader_parameter("failure",value)
            mesh.set_instance_shader_parameter("extent",half)
            if state.has("offsets") and not mesh.get_meta("spar",false):
                for corner in 8:
                    mesh.set_instance_shader_parameter(CORNERS[corner],vec(state.offsets[corner]))

func _tip_attached(side:int)->bool:
    if not active_field:return true
    var row:=36 if side<0 else 48
    var support:=0
    for j in 12:
        if last_lattice[4*((row+j)*64+49)+3]<.999:support+=1
    return support>=3

# A door can be exported parked. The release stroke is measured from
# the closed seam, so both the strut leaves and the returning wheel
# leaves can use the same offset linkage without a second time source.
func _seat_door(node:Node3D,guide:Dictionary,angle:float,frozen:Variant=null)->void:
    # Always start at the undeformed pin, including after an arbitrary
    # seek or several partial open/close cycles in the same render frame.
    if guide.has("wing_pin"):node.position=vec(guide.wing_pin)
    var ratio:=clampf(absf(angle)/float(guide.open_rad),0.,1.)
    node.position.y=float(guide.closed_y)-float(guide.unseat_m)*minf(1.,ratio/.14)
    # A fixed journal has no release carriage. Carry the measured angle
    # straight through, including the first part of a partial reversal.
    var sweep:=angle if is_zero_approx(guide.unseat_m) else signf(angle)*float(guide.open_rad)*maxf(0.,(ratio-.14)/.86)
    if guide.has("door_axis"):
        node.basis=Basis(vec(guide.door_axis).normalized(),sweep)
    else:node.rotation.z=sweep
    if guide.has("wing_pin"):
        # Keep the measured hinge in material coordinates like the skin.
        # Add the displaced axis to the same vertex field as the door,
        # so the local angle stays valid even after a high-load seek.
        var correction:=Vector3.ZERO
        if (rails_live or frozen!=null) and not is_zero_approx(sweep):
            var opened:=node.transform
            _support(node,Transform3D.IDENTITY,frozen)
            correction=opened.basis.transposed()*node.position-node.position
            node.transform=opened
        if node.get_meta("bearing_shift",Vector3.ZERO)!=correction:
            node.set_meta("bearing_shift",correction)
            for surface in node.get_children():
                if surface is MeshInstance3D and surface.get_meta("spar",false):
                    surface.set_instance_shader_parameter("modal",correction)

func _grip(node:Node3D,side:int,controls:Array)->void:
    var link:Dictionary=node.get_meta("motion")
    var shoulder:=vec(link.shoulder)
    var post:=Basis(Vector3.RIGHT,.185*float(controls[2]))
    var wheel:=Basis(Vector3.BACK,-1.05*float(controls[1]))
    var hand:=Vector3(0.,-1.05,-.362)+post*(Vector3(0.,.667,-.05)+wheel*vec(link.grip))
    if int(link.segment)==2:
        node.transform=Transform3D(post*wheel,hand)
        return
    var d:=shoulder.distance_to(hand)
    var axis:=shoulder.direction_to(hand)
    var a:=float(link.lengths[0])
    var b:=float(link.lengths[1])
    var reach:=(d*d+a*a-b*b)/maxf(.001,2.*d)
    # Lowering the wrist also swings the elbow forward over the cushion.
    var low:=smoothstep(.372,.478,-hand.y)
    var out:=Vector3(side*1.46,-.52+.491*low,.06-.21*low).slide(axis).normalized()
    var elbow:=shoulder+axis*reach+out*sqrt(maxf(0.,a*a-reach*reach))
    var direction:=shoulder.direction_to(elbow) if int(link.segment)==0 else elbow.direction_to(hand)
    node.transform=Transform3D(Basis(Quaternion(Vector3.UP,direction)),shoulder if int(link.segment)==0 else elbow)

func pose(p: Dictionary,time: float,telemetry: Dictionary={}) -> void:
    last_pose=p
    tank_readings=telemetry.get("tanks",[])
    if mode==5:_show_fuel()
    var age:=clampf(float(p.get("finishAge",0.)),0.,1.)
    if finish_age!=age:
        finish_age=age
        for surface in materials:surface.set_shader_parameter("finish_age",age)
    var gear:=float(p.gear)
    var a:Array=p.surfaces
    var motors:Array=p.motors
    var servos:Array=p.get("servos",[])
    var legs:Array=p.get("legs",[gear,gear,gear])
    var spin:Array=p.get("wheel",[])
    var compression:Array=p.get("compression",[])
    var suspension:Array=p.get("strutMotion",[])
    # A simple ground spring measures travel relative to the rigid body.
    # Its visible bearing may follow a bent wing. Instrumented struts carry
    # true local travel already. Do not mutate shared flight/replay data.
    var local_strokes:=false
    var body_datum:bool=suspension.is_empty() or p.get("strutDatum","")=="body"
    var steering:Array=p.get("legSteer",[])
    var mechanism:Array=p.get("mechanism",[])
    # A detached assembly can first appear on a reverse seek. Restore
    # only its own linkage, without re-enabling a parent wheel contact.
    var releases:Dictionary={}
    if p.has("releasedGear"):
        spin=spin.duplicate()
        steering=steering.duplicate()
        compression=compression.duplicate()
        suspension=suspension.duplicate(true)
        local_strokes=true
        for sample in p.releasedGear:
            var index:=int(sample.leg)
            if index<0 or index>=mini(spin.size(),mini(steering.size(),compression.size())):continue
            spin[index]=sample.phase
            steering[index]=sample.steer
            compression[index]=sample.compression
            releases[int(sample.part)]=sample
    var escape:Dictionary=p.get("escape",{})
    _rails(p.get("rails",[]),servos,p.get("ailerons",[]))
    _wear(p.damage)
    for action in actuators:
        var node: Node3D=action.node
        var side: int=action.side
        var part: int=action.part
        var detached:bool=not releases.is_empty() and releases.has(part)
        if not detached and broken.has(part) and action.label in ["gear swing","hinged door","inner leaf","forward leaf","sliding door","runway lens"]:
            # Legacy tapes had no hand-off sample. Keep the last pose.
            continue
        var power: Array=motors[mini(action.engine,motors.size()-1)] if motors.size()>0 else [0,1,0]
        var base: Transform3D=action.base
        var leg:int=action.leg
        var travel_parts:Array=suspension[leg] if leg>=0 and leg<suspension.size() else NO_READING
        var travel:=float(legs[leg]) if leg>=0 and leg<legs.size() else gear
        var k:Array=mechanism[leg] if leg>=0 and leg<mechanism.size() else NO_READING
        var frozen:Variant=null
        if detached:
            var release:Dictionary=releases[part]
            travel=release.travel
            travel_parts=release.strut
            k=release.mechanism
            if release.rails.size()==66:frozen=release.rails
        var lift:=1.-smoothstep(.105,.901,travel)
        if action.follow:
            _support(node,base,frozen)
            if body_datum and leg>=0 and leg<compression.size() and travel>.995 and \
                    compression[leg]>.0001 and node==parts[part] and node.get_meta("motion",{}).has("wing_pin"):
                if not local_strokes:
                    compression=compression.duplicate()
                    suspension=suspension.duplicate(true)
                    local_strokes=true
                var rise:=node.position.y-base.origin.y
                compression[leg]=maxf(0.,float(compression[leg])-rise)
                if leg<suspension.size() and suspension[leg].size()==4:suspension[leg][0]=maxf(0.,float(suspension[leg][0])-rise)
        var servo:Array=servos[0 if side<0 else 1] if servos.size()==2 else []
        match action.label:
            "station":
                var on_airframe:=not broken.has(part)
                if part>=24:
                    # Keep empty but attached rails after a release. A
                    # lost fitting may arrive before the damage packet.
                    var slot:=part-24
                    on_airframe=on_airframe and slot<p.mounts.size() and int(p.mounts[slot][0])>0 and int(p.mounts[slot][1])!=DAMAGED_RACK
                node.visible=on_airframe
            "tank adapter","dry adapter","tank latch":
                if action.slot>=p.mounts.size():
                    node.hide()
                    continue
                var fitting:Array=p.mounts[action.slot]
                var tank:=fitting.size()>9 and float(fitting[9])>0.
                node.visible=tank if action.label!="dry adapter" else not tank
                if action.label=="tank latch":
                    var open:=int(fitting[1]) in [2,3]
                    node.basis=base.basis*Basis(Vector3.RIGHT,side*.86 if open else 0.)
            "tip":
                node.visible=not broken.has(part) and _tip_attached(side)
            "gear swing":
                node.visible=true
                node.position=base.origin
                var pitch:=float(k[0]) if not k.is_empty() else lift*((-1.55 if mig else 1.53) if part==13 else (1.54 if mig else .28))
                var roll:=float(k[1]) if not k.is_empty() else (0. if mig or part==13 else -side*lift*1.4)
                node.basis=Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,roll)
                if (rails_live or frozen!=null) and travel<.999 and parts[part].get_meta("wing_recess",false):
                    # The retracted wheel belongs inside the same bent bay.
                    var spin_frame:=node.transform
                    _support(node,base,frozen)
                    var carrier:=node.transform
                    var weight:=1.-smoothstep(.0,1.,travel)
                    node.position=spin_frame.origin+(carrier.origin-base.origin)*weight
                    node.basis=Basis.IDENTITY.slerp(carrier.basis*base.basis.inverse(),weight)*spin_frame.basis
            "hinged door":
                node.visible=true
                var door_angle:float=float(k[4]) if not k.is_empty() else (-1. if part==13 else side)*1.46*smoothstep(0.,.104,travel)
                node.rotation.z=-side*door_angle if id=="B737-800" and part==13 and node.has_meta("side") else door_angle
                if node.has_meta("motion"):
                    var guide_:Dictionary=node.get_meta("motion")
                    node.rotation.z*=float(guide_.get("door_sign",1.))
                    if guide_.has("sill_slope"):
                        var pin_axis:=Vector3(0.,float(guide_.sill_slope),1.).normalized()
                        node.basis=Basis(pin_axis,door_angle*float(guide_.get("door_sign",1.)))
                    if guide_.has("unseat_m"):
                        _seat_door(node,guide_,door_angle*float(guide_.get("door_sign",1.)),frozen)
            "inner leaf","forward leaf":
                var leaf:=float(k[5]) if not k.is_empty() else 1.41*smoothstep(0.,.154,travel)*smoothstep(0.,.143,1.-travel)
                var guide:Dictionary=node.get_meta("motion",{})
                if guide.has("door_ratio") and not k.is_empty():
                    leaf=absf(float(k[4]))*float(guide.door_ratio)
                var angle:=leaf*side*(-1. if action.label=="inner leaf" else 1.)
                if guide.has("unseat_m"):_seat_door(node,guide,angle,frozen)
                else:node.rotation.z=angle
                node.visible=true
            "door carriage":
                node.basis=node.get_parent_node_3d().basis.transposed()
            "sliding door":
                node.visible=true
                # Linkage travel comes from the same hydraulic actuator as
                # the outer bay. Unseat the seal before withdrawing the panel.
                var guide:Array=node.get_meta("motion")
                var stroke:=clampf(absf(float(k[5]))/float(guide[0]),0.,1.) if k.size()>5 else 0.
                # A common guide stays open while any wheel still occupies
                # its passage, including a single jammed hydraulic leg.
                if node.has_meta("guide"):
                    for linked in node.get_meta("guide"):
                        if int(linked)<mechanism.size():
                            stroke=maxf(stroke,clampf(absf(float(mechanism[int(linked)][4]))/float(guide[0]),0.,1.))
                node.position=base.origin+Vector3(0.,-float(guide[1])*minf(1.,stroke/.14),
                    float(guide[2])*maxf(0.,(stroke-.14)/.86))
            "landing lamp":
                # Local extension is absolute. The carrier follows wing flex.
                # Accumulating the angle here makes the lamp turn on pause.
                node.basis=base.basis*Basis(Vector3.RIGHT,float(p.get("lampAngle",0.)))
            "runway lens","fixed landing light":
                var taxi:=mig and part==13
                var exposed:bool=action.label=="fixed landing light" or travel>=.998
                if id=="Su-15TM":exposed=gear>.99 and travel>=.998 and float(p.get("lampAngle",0.))>.52
                var taxi_fitted:=part==13 or id=="Su-15TM"
                node.visible=mode==0 and exposed and not broken.has(part) and (p.get("landing",false) or (taxi_fitted and p.get("taxi",false)))
                if node.visible:
                    var projector:SpotLight3D=node.get_child(-1)
                    var aim:=Vector3(-5.9,0.,0.)
                    if mig:aim=Vector3.ZERO if taxi else Vector3(-8.,14.,0.) if side<0 else Vector3(-10.,12.,0.)
                    projector.basis=node.global_basis.orthonormalized().inverse()*global_basis.orthonormalized()*Basis.from_euler(aim*(PI/180.))
                    if id=="Su-15TM":projector.basis=Basis.IDENTITY
                    if not mig:projector.light_energy=11.2 if p.get("landing",false) else 3.7
            "oleo":
                var shorten:=float(k[3]) if not k.is_empty() else (.36*lift if mig and part==13 else 0.)
                # A negative shortening is a telescoping extension commanded
                # by the mechanical linkage during retraction.
                # The end stop sits in the cylinder. Past the stroke the axle
                # keeps moving in it, and the bearings stay in their mounts.
                var piston:=float(travel_parts[0])+float(travel_parts[2]) if travel_parts.size()==4 else (float(compression[leg]) if leg>=0 and leg<compression.size() else 0.)
                node.position.y=-action.extension+clampf(piston+shorten,minf(shorten,0.),action.extension*.54)
                var steer:=float(steering[leg]) if leg>=0 and leg<steering.size() else (float(p.get("noseSteer",a[0]*.52*(1.-lift))) if part==13 else 0.)
                var swivel:=float(k[2]) if not k.is_empty() else side*lift*PI*.5 if mig and part!=13 else 0.
                node.rotation.y=swivel-steer
                # The swivel is about the axle centre. Without this
                # compensation the offset fork sweeps the tyre through
                # the bay liner while the contact solver keeps it fixed.
                if mig and part!=13:
                    var offset:=float(node.get_meta("origin",[side*.406*.68*.64])[0])
                    node.position.x=base.origin.x+offset*(1.-cos(node.rotation.y))
                    node.position.z=base.origin.z+offset*sin(node.rotation.y)
            "upright fork":
                # The axle carrier counter-rotates about the oleo's end pin.
                node.rotation.z=-float(k[1]) if not k.is_empty() else side*lift*PI*.5
            "bogie hinge":
                node.rotation.x=float(k[7]) if k.size()>7 else 0.
            "torque link":
                var linkage:Dictionary=node.get_meta("motion")
                var shorten:float=float(k[3]) if k.size()>3 else 0.
                var piston:=float(travel_parts[0])+float(travel_parts[2]) if travel_parts.size()==4 else float(compression[leg])
                var height:float=float(linkage.gap)-piston-shorten
                node.rotation.x=float(linkage.role)*acos(clampf(height/(2.*action.extension),-1.,1.))
            "wheel":
                var turn:float=-(spin[leg] if leg>=0 and leg<spin.size() else 0.)
                if travel_parts.size()==4 or parts.size()>35 or node.has_meta("leg"):
                    # Only the rubber yields. The ground stays below the axle
                    # while the tread turns. Older poses have no deflection.
                    node.basis=Basis(Vector3.RIGHT,turn)
                    var loaded:=travel_parts.size()==4 and float(travel_parts[3])>0. and float(travel_parts[1])>0.
                    # Compression is measured along the body axis. The ground is
                    # level whatever the attitude, so the tread takes its slope.
                    var frame:=node.global_basis.orthonormalized()
                    var height:=(float(travel_parts[3])-float(travel_parts[1]))*global_basis.orthonormalized().y.y if loaded else 0.
                    for coat in action.tyres:
                        coat.set_shader_parameter("footprint",TYRE.ground(frame.inverse()*Vector3.DOWN,height,coat.get_meta("axle",0.)))
                else:node.rotation.x=turn
            "canopy hinge":PILOT_VIEW.cover_pose(node,base,p)
            "windshield wiper":PILOT_VIEW.wipe(node,base,p)
            "hood stay":
                # The guide and cap have already moved. Express the fixed
                # anchor point in the moving frame to retain both bearings.
                var stay:Dictionary=node.get_meta("motion")
                var root_pin:Vector3=node.get_parent().transform.affine_inverse()*vec(stay.foot)
                var socket:=vec(stay.eye)
                node.position=root_pin if stay.sleeve else socket
                node.basis=Basis(Quaternion(Vector3.UP,socket.direction_to(root_pin)))
            "ejection seat","crew member","seated crew":
                var occupied:=int(p.get("seatedMask",-2 if escape.get("launched",false) else -1))
                node.visible=(occupied & (1<<int(node.get_meta("crew_index",0))))!=0
            "antenna":
                # Recorded angles also apply when the motor stopped or
                # when seeking directly to a frame without cockpit data.
                if p.has("sensorAngles"):
                    node.rotation.y=-deg_to_rad(float(p.sensorAngles[0]))
                elif telemetry.get("radar",false) and telemetry.get("powered",false):
                    node.rotation.y=-deg_to_rad(telemetry.get("scanAngle",0.))
            "tracking head":
                if p.has("sensorAngles"):
                    node.rotation.y=-deg_to_rad(float(p.sensorAngles[1]))
                elif telemetry.get("irst",false) and telemetry.get("powered",false):
                    node.rotation.y=-deg_to_rad(telemetry.get("scanAngle",0.))*.7
            "flap","leading edge","aileron":node.transform=base
            "tail carrier":
                var pivot_data:Dictionary=node.get_meta("motion",{})
                var pivot:=vec(pivot_data.get("trim_pivot",[0,0,0]))
                var incidence:=Basis(Vector3.RIGHT,float(p.get("tailIncidence",0.)) if pivot_data.has("trim_pivot") else 0.)
                node.transform=_tail_bend(p,side)*Transform3D(incidence*base.basis,pivot+incidence*(base.origin-pivot))
            "stabilator":
                node.transform=Transform3D(Basis(action.axis,servo[3] if not servo.is_empty() else 0.)*base.basis,base.origin)
                if not node.get_parent().get_meta("carries_elevator",false):node.transform=_tail_bend(p,side)*node.transform
            "rudder": node.basis=Basis(action.axis,servo[4] if not servo.is_empty() else 0.)*base.basis
            "airbrake": node.rotation.x=.91*a[5]
            "roll spoiler":
                # A panel is raised or flush. Recordings without panels moved
                # all of them with the aileron drive.
                var up:=_raised(action,p)
                if up<0.:up=-minf(0.,float(servo[1])) if servo.size()>1 else 0.
                node.basis=Basis(action.axis,-side*up)*base.basis
            "dorsal brake":
                var sweep:float=action.extension if action.extension>0. else .935
                var up:=_raised(action,p)
                node.basis=Basis(action.axis,-side*(up if up>=0. else sweep*a[5]))*base.basis
            "brake cylinder","brake piston":
                var motion:Dictionary=node.get_meta("motion")
                var pivot:=vec(motion.base)
                var eye_end:=vec(motion.eye).rotated(action.axis,-motion.stroke*a[5])
                var axis:=pivot.direction_to(eye_end)
                node.position=pivot if action.label=="brake cylinder" else eye_end
                node.basis=Basis(Quaternion(Vector3.UP,axis))
            "inlet cowl":
                var angle:float=action.extension*float(p.intake[action.engine][0]) if p.has("intake") else 0.
                if id=="Su-15TM":
                    var flap:float=p.intake[action.engine][3][0] if p.has("intake") else 0.
                    node.basis=Basis(action.axis,-side*flap)*base.basis
                elif id=="J-8I":node.basis=Basis(action.axis,-side*angle)*base.basis
                else:node.rotation.x=-angle
            "intake ramp":
                var ramp:float=p.intake[action.engine][0] if p.has("intake") else (.96 if gear>.95 and power[0]>.39 else .0)
                if id=="Su-15TM":
                    var spans:Array=node.get_meta("motion").lengths
                    var extension:=float(action.extension)*ramp
                    var slide:=sqrt(maxf(0.,float(spans[0])*float(spans[0])-extension*extension))-float(spans[0])
                    var piece:=int(action.slot)
                    var angle:=asin(extension*side/float(spans[0])) if piece==0 else 0. if piece==1 else -asin(extension*side/float(spans[2]))
                    node.position=base.origin+(Vector3(side*extension,0.,slide) if piece>0 else Vector3.ZERO)
                    node.basis=Basis(action.axis,angle)*base.basis
                else:node.rotation.x=lerpf(.025,action.extension,ramp)
            "louvre":
                node.rotation.x=p.intake[action.engine][3][action.slot] if p.has("intake") else (power[0]*.65 if gear>.95 else 0.)
            "engine gauge":
                # The exterior F.6 gauges are driven by this aircraft, including
                # when it is a companion or a replay is scrubbed backwards.
                var gauge:Dictionary=node.get_meta("motion")
                var value:=0.
                match int(gauge.kind):
                    0:value=float(power[0])*100.
                    1:value=float(power[11]) if power.size()>11 else 0.
                    2:value=float(power[5])*.0022046226 if power.size()>5 else 0.
                    3:value=sqrt(maxf(0.,2.*float(p.get("qbar",0.))/1.225))*1.943844
                    4:value=float(p.position[2])/304.8
                    5:value=Vector2(p.velocity[0],p.velocity[2]).length()*1.943844
                    6:value=float(power[8]) if power.size()>8 else 0.
                    7:value=float(power[5]) if power.size()>5 else 0.
                    8:value=sqrt(maxf(0.,2.*float(p.get("qbar",0.))/1.225))*3.6
                    9:value=float(p.position[2])
                    10:
                        # A remote airframe has its own engine packet even
                        # when the pilot's indicated channels are not sent.
                        var minor:bool=gauge.minor
                        match gauge.reading:
                            "ias":value=sqrt(maxf(0.,2.*float(p.get("qbar",0.))/1.225))*.036
                            "alt":value=5.+float(p.position[2])*(.001 if minor else .01)
                            "rpm0","rpm1":value=100.*float(power[0 if minor else 3])
                            "egtPair":value=float(power[11])*.01
                            "flaps":value=rad_to_deg(float(servos[1 if minor else 0][0]))
                            "cabinAlt":value=44.33*(1.-pow(maxf(.001,float(p.cabinPa)/101325.),.190263))
                        var turn:=value/float(gauge.full)
                        turn=fposmod(turn,1.) if gauge.cyclic else clampf(turn,0.,1.)
                        node.rotation.z=deg_to_rad(float(gauge.sweep))*(.5-turn)
                        continue
                node.rotation.z=lerpf(.75*PI,-.75*PI,clampf(value/float(gauge.full),0.,1.))
            "variable nozzle":
                # Keep the fixed end of the petals seated on the duct. The
                # shader rotates the outlet edges about this attachment ring.
                var opening:=clampf(power[1],0.,1.)
                node.scale=Vector3.ONE
                for flap in node.get_children():
                    if flap is MeshInstance3D:flap.set_instance_shader_parameter("modal",Vector3(opening,0.,0.))
            "store":
                if action.slot>=p.mounts.size():
                    node.hide()
                    continue
                var mount: Array=p.mounts[action.slot]
                _fit_store(node,int(mount[0]) if mount[1]<2 else 0)
                node.visible=int(mount[0])>0 and mount[1]<2
                if node.visible and mode==5 and mount.size()>=12 and float(mount[9])>0. and node.get_child_count()>0:
                    tank_reading(node.get_child(0),mount[8],mount[9],mount[10],mount[11])
                if node.visible and mode in [3,4,6] and node.get_child_count()>0:
                    var q:=float(p.get("qbar",telemetry.get("qbar",-1.)))
                    var heat:=float(p.get("recoveryHeat",-1.))
                    var strain:=Vector4.ZERO
                    if mode==6:
                        for row in p.get("storeDamage",[]):
                            if row[0]==action.slot:
                                var bounds:Array=node.get_child(0).get_meta("extent",[])
                                if bounds.size()==2:
                                    var low:=float(bounds[0][2])
                                    var high:=float(bounds[1][2])
                                    strain=Vector4(row[1],row[2],row[3],.5*(high-low))
                                    q=.5*(high+low) # spare display channel in the structural view
                                break
                    inspect_store(node.get_child(0),mode,heat,q,float(mount[3]) if mount.size()>3 else -1.,strain)
                node.position.z=base.origin.z-(.083*mount[2] if int(mount[1])==1 else 0.)
            "lamp": node.visible=mode==0 and p.lamps and _tip_attached(side)
            "beacon": node.visible=mode==0 and p.lamps and fmod(time,1.25)<.095
            "sweep hinge": node.transform=base
            "propeller":
                var phase:=float(power[10]) if power.size()>10 else 0.
                node.rotation.z=PI*.25-phase if action.slot==1 else phase
            "blade pitch":
                var setting:=float(power[9]) if power.size()>9 else 8.
                node.rotation.x=deg_to_rad(-setting if action.slot==1 else setting)
                # Replay seeks can cross the instant of a blade fracture.
                # Restore a full span when going back to an intact recording.
                var tip:=0.
                if power.size()>16:
                    var flange:Dictionary=node.get_meta("motion")
                    tip=float(power[16][int(flange.blade)])
                if tip!=float(node.get_meta("tip_limit",0.)):
                    node.set_meta("tip_limit",tip)
                    for face in node.get_children():
                        if face is MeshInstance3D:
                            var coat:ShaderMaterial=face.get_surface_override_material(0)
                            if coat!=null:coat.set_shader_parameter("blade_tip",tip)
            "linked column": node.rotation.x=.185*float(a[2])
            "linked yoke": node.rotation.z=-1.05*float(a[1])
            "yoke grip": _grip(node,side,a)
            "turboprop lever": node.rotation.x=.511-float(power[15]) if power.size()>15 else .511
            "front fan":
                # New frames carry integrated rotor phase even on replay seeks.
                # Preserve the original approximation for older recordings.
                node.rotation.z=float(power[14]) if power.size()>14 else side*fmod(time*maxf(0.,power[0])*87.,TAU)
                if p.has("coreAngles") and int(node.get_meta("motion",{}).get("shaft",1))==2:
                    node.rotation.z=float(p.coreAngles[action.engine])
            "intake cone":
                if action.extension>0. and p.get("intake",[]).size()>=2:
                    node.position.z=base.origin.z-action.extension*float(p.intake[0 if side<0 else 1][0])
                elif id=="J-7G" and p.get("inletFlow",[]).size()>0:
                    # The jack position from the simulator, 0.24 m of travel.
                    node.position.z=base.origin.z-.24*float(p.intake[0][0])
                else:
                    # Every aircraft reports its own Mach number. Only the
                    # pilot's instruments were recorded in older tapes.
                    var mach_val:=float(p.get("mach",telemetry.get("mach",0.)))
                    node.position.z=base.origin.z-clampf((mach_val-1.0)*.16,0.,.24)
            "droop nose": node.rotation.x=-.196*gear
    for entry in nozzles:
        if entry.index>=motors.size():
            continue
        var engine:Array=motors[entry.index]
        var rpm: float=engine[0]
        var wet: float=engine[2]
        var temperature:=float(engine[11]) if engine.size()>11 else 580.*rpm
        var glow:=smoothstep(430.,930.,temperature)
        var burn:=Vector4(.145*glow+wet*2.9,.019*glow+wet*1.08,.002*glow+wet*.43,0.)
        entry.node.set_instance_shader_parameter("hot",burn*(.83 if entry.ring else 1.4))
    if propeller_exposure!=null:
        # Maintenance views stay sharp. Live and recorded flight use the
        # same 1/250 s exposure computed entirely from the current frame.
        propeller_exposure.update(motors,shutter_seconds if mode==0 else 0.,broken)
    for jet in emitters:
        var part:int=7+jet.index if jet.index<2 else 14+jet.index
        if jet.index>=motors.size() or broken.has(part) or not jet.frame.is_visible_in_tree():
            jet.node.visible=false
            jet.lamp.light_energy=0.
            continue
        var e:Array=motors[jet.index]
        jet.node.visible=mode==0 and e[2]>.005
        if jet.node.visible:
            jet.node.set_instance_shader_parameter("level",float(e[2]))
            jet.node.set_instance_shader_parameter("clock_s",time)
            jet.node.set_instance_shader_parameter("rotor",float(e[0]))
            if jet.exit_m>0.:
                # Same outlet displacement as the last ring of petals.
                var travel:=lerpf(-.117,.012,clampf(float(e[1]),0.,1.))
                jet.frame.position.z=jet.exit_m*(1.-.24*travel*travel)-.004
                jet.node.set_instance_shader_parameter("aperture",1.+travel)
        jet.lamp.light_energy=e[2]*2.44 if mode==0 else 0.
    if not overhead.is_empty() and p.get("oxygenMasks",false) and masks==null:
        masks=preload("res://cabin_masks.gd").new()
        add_child(masks)
        masks.setup(overhead)
    if masks!=null:masks.update(p,last_lattice if active_field else PackedFloat32Array(),broken)
    if mode in [4,6] and active_field and not in_pit:
        if load_view==null:
            load_view=preload("res://load_view.gd").new()
            add_child(load_view)
        load_view.paint(last_lattice,mode,time,framing_radius)
    elif load_view!=null:load_view.hide()
    if in_pit and not telemetry.is_empty():
        flight_deck.pose(telemetry,p)

func fragment(index: int,panel:Array=[],rails:Array=[],carried:int=0) -> Node3D:
    if index<0 or index>=parts.size() or parts[index]==null:
        return null
    var clone:Node3D
    var frozen_rails:ImageTexture
    if panel.is_empty():
        clone=parts[index].duplicate(0)
        if index in [14,15] or index>=35:
            for leg in last_pose.get("releasedGear",[]):
                if int(leg.part)==index and leg.rails.size()==66:
                    frozen_rails=_freeze_rails(leg.rails)
        if index>=24 and index<35:
            # A seek can load a broken carrier before its attached frame.
            # Restore its payload from the debris record, never the current
            # active station (which is already empty).
            for child in clone.get_children():
                if child.get_meta("label","")!="store":continue
                child.set_meta("installed",-1)
                _fit_store(child,carried if carried>1 else 0)
                child.visible=carried>1
    else:
        # A connected sheet may cross the mesh seam. Duplicate only the
        # contributing wing meshes, with one mask and one transform.
        clone=Node3D.new()
        var side:=(index-3)%2
        var used:={}
        for bits in panel:
            var source:=3+side+(2 if int(bits)>>12>=25 else 0)
            if used.has(source) or parts[source]==null:continue
            var layer:Node3D=parts[source].duplicate(0)
            layer.visible=true
            used[source]=true
            clone.add_child(layer)
        if rails.size()==66:frozen_rails=_freeze_rails(rails,side)
    clone.visible=true
    # Private snapshot. Keep the actual holes and deformation after
    # separation without continuing to follow the parent's changing skin.
    if frozen_rails==null and field!=null and index in [3,4,5,6]:frozen_rails=ImageTexture.create_from_image(field.get_image())
    bind_fragment(clone,index,last_lattice.duplicate(),frozen_rails,not panel.is_empty())
    return clone

# Distance of the middle of a mesh from the plane of symmetry, metres.
func _station(face:MeshInstance3D)->float:
    var at:Vector3=face.get_aabb().get_center()
    var step:Node=face
    while step is Node3D and step!=self:
        at=step.transform*at
        step=step.get_parent()
    return absf(at.x)

# Angle of a panel on the upper surface of the wing, negative for any other
# part. The core lists the middle of each panel along the span and its angle,
# the model may show fewer panels than it has.
func _raised(action:Dictionary,p:Dictionary)->float:
    var wings:Array=p.get("spoilers",[])
    if wings.size()!=2 or int(action.part) not in [3,4,5,6]:return -1.
    var row:Array=wings[(int(action.part)+1)%2]
    if row.is_empty():return -1.
    if not action.has("panel"):
        var middle:=0.
        for face in action.node.find_children("*","MeshInstance3D",true,false):middle=maxf(middle,_station(face))
        var best:=0
        for k in range(0,row.size(),2):
            if absf(float(row[k])-middle)<absf(float(row[best])-middle):best=k
        action["panel"]=best+1
    return float(row[action.panel])

static func _freeze_rails(rails:Array,side:=-1)->ImageTexture:
    var values:=PackedFloat32Array()
    values.resize(11*4*4)
    # A detached wheel assembly uses just one side. Its separate door
    # meshes may address either row of the usual two-wing texture.
    for wing in 2:
        if side>=0 and side!=wing:continue
        for i in 11:
            for edge in 2:
                for k in 3:values[4*(i+11*(wing*2+edge))+k]=float(rails[6*i+3*edge+k])*.0001
    return ImageTexture.create_from_image(Image.create_from_data(11,4,false,Image.FORMAT_RGBAF,values.to_byte_array()))

# Last 16 columns of the scorch row are reserved for a detached object's
# local erosion mask. Its copy of the parent keeps pylon rows 61..63.
const FRAGMENT_MASK:=(60*64+48)*4

static func bind_fragment(clone:Node3D,index:int,surface_data:=PackedFloat32Array(),frozen_rails:ImageTexture=null,panel:=false)->void:
    if surface_data.size()!=64*64*4:surface_data.resize(64*64*4)
    surface_data[FRAGMENT_MASK+7]=0.
    var tex:=ImageTexture.create_from_image(Image.create_from_data(64,64,false,Image.FORMAT_RGBAF,surface_data.to_byte_array()))
    clone.set_meta("detached_field",tex)
    clone.set_meta("surface_data",surface_data)
    _strip_detached(clone,index,tex,frozen_rails,panel)

static func _strip_detached(node:Node3D,index:int,tex:ImageTexture=null,rails:ImageTexture=null,panel:bool=false)->void:
    for child in node.get_children():
        if not child is Node3D:continue
        var label:=str(child.get_meta("label",""))
        if child is Light3D or label in ["plume","lamp","beacon"] or (child.has_meta("pylon") and int(child.get_meta("part",-1))!=index):
            child.free()
        else:
            _strip_detached(child,index,tex,rails,panel)
    if node is MeshInstance3D:
        # Fragments leave the cockpit's cut-away even if copied in F1.
        if node.layers==REAR_VIEW.HULL_LAYER:node.layers=1
        elif node.layers==REAR_VIEW.DUCT_LAYER:node.layers=16
        if panel and (not node.get_meta("spar",false) or node.get_meta("inside_part",false)):
            node.visible=false
            return
        var material:Material=node.get_active_material(0)
        if material is ShaderMaterial and material.shader==GLASS:
            var pane:ShaderMaterial=material.duplicate()
            if tex!=null:pane.set_shader_parameter("skeleton",tex)
            pane.set_shader_parameter("member",-1)
            pane.set_shader_parameter("detached_piece",true)
            node.set_surface_override_material(0,pane)
        if material is ShaderMaterial and (material.shader==SKIN or material.shader==transparent_skin):
            node.set_instance_shader_parameter("hot",Vector4.ZERO)
            node.set_instance_shader_parameter("cabin_cut",Vector4.ZERO)
            # Do not sample next frame's parent-body displacement texture
            # on a separated motor, canopy or pylon.
            var frozen:ShaderMaterial=material.duplicate()
            if tex!=null:frozen.set_shader_parameter("skeleton",tex)
            frozen.set_shader_parameter("detached_piece",tex!=null)
            frozen.set_shader_parameter("structure_active",tex!=null)
            if tex==null:frozen.set_shader_parameter("member",-1)
            frozen.set_shader_parameter("panel_only",panel)
            if node.get_meta("spar",false) and rails!=null:
                frozen.set_shader_parameter("rails",rails)
            node.set_surface_override_material(0,frozen)
