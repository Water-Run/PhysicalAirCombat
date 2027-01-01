# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## State presentation only. This layer has no alternative equations of motion.
const GEO=preload("res://geo.gd")
const ATMOSPHERE=preload("res://atmosphere.gd")
const LAND=preload("res://terrain.gd")
const TOWN=preload("res://city.gd")
const FIELD=preload("res://airfield.gd")
const RIG=preload("res://rig.gd")
const EYE=preload("res://camera.gd")
const SOUND=preload("res://sound.gd")
const VFX=preload("res://effects.gd")
const ESCAPE=preload("res://escape.gd")
var escapes:Dictionary={}
var aircraft: Dictionary={}
var fields: Array=[]
var airports: Array[Node3D]=[]
var struck:Array=[] # signs, lights and wind cones off their places
var geo:=GEO.new()
var tracked:=GEO.new()
var air:=ATMOSPHERE.new()
var ground:=LAND.new()
var city:=TOWN.new()
var camera:=EYE.new()
var mirrors:Node3D
var handlight:=SpotLight3D.new()
var sunshield:=MeshInstance3D.new()
var sound:=SOUND.new()
var fx:=VFX.new()
const METAL=preload("res://round_contacts.gd")
var metal:METAL
var burn_sites:=preload("res://burns.gd").new()
var precipitation:=preload("res://precipitation.gd").new()
var deck_sun:=DirectionalLight3D.new()
var deck_fill:=OmniLight3D.new()
var setup_ok:=false
var slot:=-1
var target:=-1
var inspect_mode:=0
var current_qbar:=0.
var compact:=false
var config:Dictionary={}
var quality:=2
var ownship:RIG
var camera_id:=0
var replay_anchor:Array=[]
var replay_basis:=Basis.IDENTITY
var replay_fov:=64.
var follow_replay:=false
var follow_transform:=Transform3D.IDENTITY

func lock_airframe(enable:bool)->void:
    follow_replay=enable
    if enable:
        follow_transform=ownship.global_transform.affine_inverse()*camera.global_transform
        replay_fov=camera.fov
    else:camera.force_sync=true


func pin_replay(enable:bool)->void:
    if enable:
        replay_anchor=geo.geo(camera.position)
        replay_basis=camera.basis
        replay_fov=camera.fov
    else:
        replay_anchor=[]
        fixed_view=false
        camera.force_sync=true
var observer:=preload("res://observer.gd").new()
const FIELD_BATCH:=12
var map_folder:=""
var data_root:=""
var last_tick:=-1
var physical:RefCounted
var fixed_view:=false
var recorded_fields:Dictionary={}
var reviewing:=false

func open(root:String,packet:Dictionary,options:Dictionary,preferences:Dictionary,decoded:Dictionary={})->bool:
    for step in stages(root,packet,options,preferences,decoded):
        if not step.call():return false
    return true

# The same construction in parts, for a caller that draws between them. Keep
# the scene hidden and not processing until the last part has returned true.
func stages(root:String,packet:Dictionary,options:Dictionary,preferences:Dictionary,decoded:Dictionary={})->Array[Callable]:
    var list:Array[Callable]=[
        _open_frame.bind(root,packet,options,preferences),
        func()->bool:
            if not air.open(root,quality):return false
            air.setup(config)
            return true,
        _open_ground.bind(decoded),
        func()->bool:return city.open(map_folder,air.surface,compact,ground),
        func()->bool:return sound.open(root),
    ]
    var count:int=JSON.parse_string(FileAccess.get_file_as_string(preload("res://components/registry.gd").ground(root)+"/airfields.json")).size()
    for first in range(0,count,FIELD_BATCH):
        list.append(_open_fields.bind(first,mini(first+FIELD_BATCH,count)))
    list.append(func()->bool:
        camera.crew_offset=Vector3.ZERO
        ownship=_prepare(packet.own,true)
        if ownship==null:return false
        install_cockpit()
        return true)
    list.append(_open_finish.bind(preferences))
    return list

func _open_frame(root:String,packet:Dictionary,options:Dictionary,preferences:Dictionary)->bool:
    data_root=root
    config=options
    quality=int(preferences.get("quality",2))
    compact=quality==0
    tracked.set_origin(packet.own.position)
    geo.anchor_cell(packet.own.position)
    map_folder=preload("res://components/registry.gd").ground(root)
    fields=JSON.parse_string(FileAccess.get_file_as_string(map_folder+"/airfields.json"))
    FIELD.install_approaches(map_folder)
    slot=int(packet.slot)
    add_child(air)
    add_child(ground)
    add_child(city)
    add_child(camera)
    add_child(observer.carrier)
    add_child(sound)
    add_child(fx)
    _deck_lighting()
    _equipment()
    return true

func _open_ground(decoded:Dictionary)->bool:
    var field_index:=int(config.get("runway",0))
    if not ground.setup(map_folder,geo,fields[field_index],air.surface,air.weather_map,compact,decoded):return false
    ground.prepare_sea(air.sea_plan)
    camera.atlas=ground.provider
    camera.runway=fields[field_index]
    return true

func _open_fields(first:int,last:int)->bool:
    var field_index:=int(config.get("runway",0))
    for i in range(first,last):
        var airport:=FIELD.new()
        add_child(airport)
        airport.open(fields[i],air.surface,i==field_index,int(config.get("weather",1)))
        airports.append(airport)
    return true

func _open_finish(preferences:Dictionary)->bool:
    ground.settle_sea()
    fx.open(air.surface,quality,air.volume)
    add_child(precipitation)
    precipitation.surface=ground.provider.elevation
    add_child(burn_sites)
    burn_sites.setup(air.volume,ground.ground_material,quality)
    settings(preferences)
    camera.switch(int(preferences.get("view",0)))
    setup_ok=true
    return true

func select_field(which:int)->void:
    # The region, weather volume, lighting and other runways are reusable.
    # Rebuild only the two fields whose signs and approach lights changed.
    var old:=int(config.get("runway",0))
    if old==which:return
    for i in [old,which]:
        var prior:=airports[i]
        remove_child(prior)
        prior.queue_free()
        var next:=FIELD.new()
        add_child(next)
        next.open(fields[i],air.surface,i==which)
        airports[i]=next
    ground.field=fields[which]
    camera.runway=fields[which]

func _deck_lighting()->void:
    # A separate short cascade is needed for knobs and gauge bezels. Sharing
    # the kilometre-scale shadow map loses millimetric cockpit features.
    deck_sun.name="Deck sun"
    deck_sun.light_cull_mask=4
    deck_sun.shadow_enabled=quality>=1
    deck_sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
    deck_sun.directional_shadow_max_distance=2.7
    deck_sun.shadow_bias=.021
    deck_sun.shadow_normal_bias=1.1
    add_child(deck_sun)
    deck_fill.name="Panel bounce"
    deck_fill.light_cull_mask=4
    deck_fill.omni_range=1.63
    deck_fill.omni_attenuation=1.237
    add_child(deck_fill)

func _equipment()->void:
    handlight.name="Cockpit flashlight"
    handlight.light_color=Color("ffe9c0")
    handlight.spot_range=2.6
    handlight.spot_angle=21.
    handlight.spot_angle_attenuation=1.84
    handlight.light_energy=.52
    handlight.position=Vector3(.04,-.015,0.)
    handlight.light_cull_mask=4
    handlight.visible=false
    camera.add_child(handlight)
    sunshield.name="Visor"
    var pane:=QuadMesh.new()
    pane.size=Vector2(.74,.5)
    var tint:=StandardMaterial3D.new()
    tint.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    tint.albedo_color=Color(.047,.062,.055,.392)
    tint.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
    tint.render_priority=56
    pane.material=tint
    sunshield.mesh=pane
    sunshield.position.z=-.039
    sunshield.layers=4
    sunshield.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    sunshield.visible=false
    camera.add_child(sunshield)

# Initial setup, switching the selected aircraft and loading a replay
# all construct their own rig. Bind the observation hardware to that rig.
func install_cockpit()->void:
    camera.crew_offset=Vector3.ZERO
    if ownship==null:return
    camera.pilot_pitch=-.318 if ownship.id=="B737-800" else -.236 if ownship.id=="B-52H" else -.186
    mirrors=null
    if ownship.flight_deck!=null:
        if ownship.flight_deck.has_node("Mirrors"):
            mirrors=ownship.flight_deck.get_node("Mirrors")
            return
        mirrors=preload("res://mirrors.gd").new()
        mirrors.name="Mirrors"
        ownship.flight_deck.add_child(mirrors)
        mirrors.open(ownship.id)

func cockpit_control(key:String)->void:
    if ownship==null or ownship.flight_deck==null:return
    if key in ["mirrors","reset_mirror"]:
        if not is_instance_valid(mirrors) or mirrors.panels.is_empty():return
        if key=="mirrors":mirrors.set_folded(not mirrors.folded)
        else:mirrors.reset()
    if key=="visor":sunshield.visible=not sunshield.visible
    if key=="lamp":handlight.visible=not handlight.visible

func settings(preferences:Dictionary) -> void:
    observer.config=preferences
    sound.cockpit_feedback=preferences.get("external_cabin",false)
    camera.dynamic=preferences.get("head_motion",true)
    camera.baseline_fov=float(preferences.get("fov",64.))
    if camera.view==0:camera.fov_target=camera.baseline_fov
    camera.fov=camera.fov_target
    sound.set_level(float(preferences.get("volume",.79)))
    preload("res://upscaling.gd").apply(get_viewport(),preferences,quality)

# Only the planner can retain inactive display models. A sortie gets
# a clean slot registry. Hidden models never participate in flight or replay.
var _display_pool:Dictionary={}

func release_previews()->void:
    for item in _display_pool.values():item.queue_free()
    _display_pool.clear()

func _prepare(p:Dictionary,pilot:bool=false,planner:=false) -> RIG:
    var index:=int(p.slot)
    var selected:=preload("res://liveries.gd").selected(p,config)
    if planner and index==slot and aircraft.has(index) and aircraft[index].id!=p.id:
        var old:RIG=aircraft[index]
        old.hide()
        old.process_mode=Node.PROCESS_MODE_DISABLED
        _display_pool[old.id]=old
        aircraft.erase(index)
        if _display_pool.has(p.id):
            var cached:RIG=_display_pool[p.id]
            _display_pool.erase(p.id)
            cached.process_mode=Node.PROCESS_MODE_INHERIT
            aircraft[index]=cached
        # Bound GPU and scene memory even when scanning the whole fleet.
        while _display_pool.size()>2:
            var victim:String=_display_pool.keys()[0]
            _display_pool[victim].queue_free()
            _display_pool.erase(victim)
    if aircraft.has(index) and aircraft[index].id==p.id:
        var old:RIG=aircraft[index]
        if int(old.get_meta("requested_livery",0))!=selected:
            old.set_livery(selected)
            old.set_meta("requested_livery",selected)
        return old
    if aircraft.has(index):
        aircraft[index].visible=false
        aircraft[index].queue_free()
        aircraft.erase(index)
    var rig:=RIG.new()
    rig.name="Flight_%02d"%index
    add_child(rig)
    if not rig.open(p.id,pilot and not preload("res://components/registry.gd").cockpit(p.id).is_empty()):
        rig.queue_free()
        return null
    rig.set_livery(selected)
    rig.set_meta("requested_livery",selected)
    if quality>=2:rig.prepare_exposure(quality)
    aircraft[index]=rig
    return rig

func _airplane(p:Dictionary,s:Dictionary,time:float) -> RIG:
    var rig:=_prepare(p,int(p.slot)==slot)
    if rig==null:return null
    rig.visible=int(p.end)!=6
    rig.position=geo.local(p.position)
    rig.basis=RIG.orientation(p.angles)
    if reviewing:
        rig.load_field(recorded_fields.get(int(p.slot),PackedFloat32Array()))
    elif physical!=null and (int(p.slot)==slot or int(p.slot)==target or
            observer.current.get_slice("/",0)=="a"+str(int(p.slot)) or
            not p.damage.is_empty() or rig.position.distance_squared_to(ownship.position)<480.*480.):
        # The recorder has already copied this exact material field before
        # the next physics tick. A stand or an unrecorded frame still reads
        # the live simulator. Preserve the same eligibility for distant peers.
        var index:=int(p.slot)
        rig.load_field(recorded_fields[index] if recorded_fields.has(index) else physical.skin_field(index))
    elif rig.active_field:rig.load_field(PackedFloat32Array())
    if rig.mode!=inspect_mode:rig.inspect(inspect_mode)
    rig.pose(p,time,s)
    var escape:Dictionary=p.get("escape",{})
    if escape.get("hoodAway",false) and not escapes.has(rig):
        var assembly:=ESCAPE.new()
        add_child(assembly)
        assembly.open(rig)
        escapes[rig]=assembly
    if escapes.has(rig):escapes[rig].present(escape,geo)
    return rig

func switch(view:int)->void:
    if not setup_ok or fixed_view:return
    if view in [0,4] and ownship!=null and ownship.flight_deck==null:view=1
    target=-1
    observer.current="own"
    observer.photo=false
    camera.switch(view)
    if not camera.inside():
        sunshield.visible=false
        handlight.visible=false
    ownship.inside(camera.inside())

func cycle() -> void:
    if not setup_ok or fixed_view:return
    var list:=[]
    for k in aircraft:
        if k!=slot and aircraft[k].visible:list.append(k)
    if list.is_empty():
        switch(1)
        return
    var i:=list.find(target)
    target=int(list[(i+1)%list.size()])
    camera.switch(2)
    ownship.inside(false)

func reset_camera()->void:
    observer.reset()
    fixed_view=false
    camera.accident=false
    last_tick=-1

func _settle_view(p:Dictionary,s:Dictionary)->void:
    if fixed_view:
        camera.inspect_site(geo,s.agl)
        return
    switch(1)
    var path:=RIG.vec(p.entry)
    path.y=0.
    if path.length_squared()<1.:path=Vector3.FORWARD
    path=path.normalized()
    var right:=path.cross(Vector3.UP)
    var strike:=ownship.position+ownship.basis*RIG.vec(p.impact)
    var wide:=clampf(42.+4.15*sqrt(float(p.crush)),43.,86.)
    var height:=maxf(9.,wide*.286-float(s.agl))
    camera.position=strike+right*wide-path*wide*.46+Vector3.UP*height
    camera.fix_site(camera.position,strike+path*wide*.236+Vector3.UP*wide*.123)
    camera.inspect_site(geo,s.agl)
    fixed_view=true

func clear_escapes()->void:
    for assembly in escapes.values():
        assembly.hide()
        assembly.queue_free()
    escapes.clear()

func _follow_crew(person:ESCAPE)->void:
    if camera.inside() or fixed_view:
        reset_camera()
        switch(1)
    var tilt:=clampf(-camera.elevation,-1.49,1.49)
    var arm:=Vector3(sin(camera.azimuth)*cos(tilt),sin(tilt),cos(camera.azimuth)*cos(tilt))
    camera.look_at_from_position(person.target+arm*maxf(5.4,camera.distance),person.target,Vector3.UP)
    camera.near=.076
    camera.fov=clampf(camera.fov_target,26.,95.)

func reset_effects()->void:
    clear_escapes()
    fx.hide()
    fx.queue_free()
    fx=VFX.new()
    add_child(fx)
    fx.open(air.surface,quality,air.volume)
    for rig in aircraft.values():rig.restore_structure()
    fixed_view=false
    last_tick=-1

static func cockpit_available(p:Dictionary,s:Dictionary,station:=0)->bool:
    if int(p.end)==6 or p.get("escape",{}).get("launched",false):return false
    for item in p.get("damage",[]):
        if int(item.id)==1 and (item.detached or item.get("health",1.)<=.01):return false
    var crew:Array=s.get("crew",[])
    return (crew.is_empty() and station==0) or (station>=0 and station<crew.size() and
        not crew[station].get("lost",false) and not crew[station].get("ejected",false))

func landscape(seconds:float,time:float,solar_time:float)->void:
    air.adapt(seconds)
    air.city_lighting(ground,geo)
    air.ground_below=ground.ground_below(tracked if tracked!=null else geo)
    air.sync(geo,solar_time,tracked)
    ground.sync(geo,time,air.parameters)
    city.sync(geo,air.parameters)
    var eye:=camera.get_camera_transform().origin
    var location:=geo.geo(eye,false)
    # The plan that the weather on the screen was set up with, and its clock.
    var plan:=air.sea_plan.merged({"cover":air.weather_cover})
    for name_ in ["hour","temperature","pressure_msl"]:
        if config.has(name_):plan[name_]=config[name_]
    for airport in airports:
        airport.sync(geo,air.parameters,ground,eye,location)
        airport.blow(air.physics,plan,air.weather_time,eye)
        airport.knock(struck)

func present_camera(frame:Dictionary,wall:float,dt:=0.,discontinuity:=false)->void:
    if not setup_ok or frame.is_empty():return
    var p:Dictionary=frame.own
    var s:Dictionary=frame.state
    if reviewing and not replay_anchor.is_empty():
        camera.position=geo.local(replay_anchor)
        camera.basis=replay_basis
        camera.fov=replay_fov
        camera.receiver_velocity=Vector3.ZERO
    elif reviewing and follow_replay:
        camera.global_transform=ownship.global_transform*follow_transform
        camera.fov=replay_fov
        camera.receiver_velocity=Vector3(p.velocity[0],p.velocity[1],p.velocity[2])
    elif not observer.photo:
        var focus:Node3D=aircraft[target] if target>=0 else observer.focus(self,frame)
        var pilot_id:=observer.current.substr(5).to_int() if observer.current.begins_with("pilot") else -1
        var source=aircraft.get(pilot_id)
        if source!=null and escapes.has(source) and escapes[source].tracking and camera.view in [1,2]:
            _follow_crew(escapes[source])
        elif int(p.end)==6 and focus==ownship:_settle_view(p,s)
        else:camera.place(geo,focus,s,focus.last_pose,dt,discontinuity,wall)
    # Paused replay can rotate the camera without advancing the clock.
    # Update view-facing strips only, without emitting another sample.
    if dt==0. and last_tick==int(frame.tick):
        if not fx.tracks.is_empty():fx.orient_trails(geo,camera)
        if not fx.clouds.is_empty():fx._particles(geo,camera)
        if not frame.get("lightning",[]).is_empty() or precipitation.active or air.preset>=3:
            precipitation.update_weather(frame,geo,camera,air)

func present(frame:Dictionary,seconds:float,packet:String,enable_audio:=true,wall:float=-1.,stationary_preview:=false,live_fields:Dictionary={})->void:
    if not setup_ok:return
    reviewing=frame.has("recorded_fields")
    struck=frame.get("fittings",[])
    recorded_fields=frame.get("recorded_fields",live_fields)
    var p:Dictionary=frame.own
    var s:Dictionary=frame.state
    current_qbar=float(s.get("qbar",0.))
    var time:float=float(frame.tick)/maxf(30.,float(frame.get("hz",120.)))
    var dt:=maxf(0.,minf(seconds,.1))
    var input_dt:=dt if wall<0. else clampf(wall,0.,.1)
    var was_out:bool=observer.last_packet.get("own",{}).get("escape",{}).get("launched",false)
    observer.last_packet=frame
    if observer.photo:
        observer.move(self,input_dt)
        tracked.set_origin(observer.anchor)
    else:
        tracked.set_origin(p.position)
        # A fixed replay eye can be several terrain pages behind the
        # aircraft. Anchor the clipmap there without changing any poses.
        if reviewing and not replay_anchor.is_empty():
            geo.anchor_cell(replay_anchor)
        elif camera.view==10 and not camera.runway.is_empty():
            var field:=camera.runway
            geo.anchor_cell(GEO.field_location(field,field.length*.5,220.,31.1))
        else:geo.anchor_cell(p.position)
    var discontinuity:bool=last_tick<0 or frame.tick<last_tick or frame.tick-last_tick>300
    if int(p.end)!=6 and fixed_view:reset_camera()
    if camera.inside() and not cockpit_available(p,s,observer.station):
        if cockpit_available(p,s):
            observer.station=0
            camera.crew_offset=Vector3.ZERO
        else:switch(1)
    ownship.inside(camera.inside())
    _airplane(p,s,time)
    var seen:={}
    for peer in frame.peers:
        _airplane(peer,{},time)
        seen[int(peer.slot)]=true
    for k in aircraft:
        if k!=slot and not seen.has(k):
            aircraft[k].visible=false
            if escapes.has(aircraft[k]):escapes[aircraft[k]].hide()
    # Only transfer once at separation. Manual subject selection must
    # survive all subsequent frames, including the parachute landing.
    if p.get("escape",{}).get("launched",false) and not was_out and observer.current=="own" and target<0 and not observer.photo and not fixed_view and not follow_replay and replay_anchor.is_empty():
        observer.choose(self,2 if camera.view==2 else 1,"pilot"+str(int(p.slot)))
    if target>=0 and not seen.has(target):target=-1
    present_camera(frame,input_dt,dt,discontinuity)
    landscape(seconds,time,s.get("environmentTime",time))
    if is_instance_valid(mirrors):mirrors.sync(camera,input_dt if input_dt>0. else dt)
    deck_sun.visible=camera.inside()
    deck_fill.visible=camera.inside()
    if camera.inside():
        deck_sun.basis=air.sun.basis
        deck_sun.light_color=air.sun.light_color
        deck_sun.light_energy=air.sun.light_energy*.763
        deck_fill.position=camera.optics_origin+ownship.basis*Vector3(-.089,.025,.027)
        deck_fill.light_color=Color("edede3") if air.day>.3 else Color("faa360")
        deck_fill.light_energy=.123*air.day+.021*float(p.get("panelLights",s.powered))
    # Stand previews have airspeed but never translate through the air.
    # Accumulating time samples here piles a flight trail onto a single spot.
    fx.visible=not stationary_preview
    fx.daylight=air.day
    fx.sunward=air.sun.basis.z
    if not stationary_preview:fx.sync(frame,geo,aircraft,ownship,camera,dt)
    if not stationary_preview and frame.has("metal") and not is_instance_valid(metal):
        metal=METAL.new()
        add_child(metal)
    if is_instance_valid(metal):
        if stationary_preview or ownship.mode!=0 or not frame.has("metal"):metal.hide()
        else:metal.sync(frame.metal,geo,s.get("wind",[0.,0.,0.]),aircraft)
    burn_sites.sync(frame,geo)
    precipitation.update_weather(frame,geo,camera,air,aircraft)
    if enable_audio and not packet.is_empty():
        sound.submit(packet,camera.position-ownship.position,camera.basis.x,camera.receiver_velocity,
            camera.inside(),precipitation.eye_rain,precipitation.eye_surface_m)
    last_tick=int(frame.tick)

func pause(value:bool) -> void:
    sound.stream_paused=value

func close() -> void:
    observer.reset()
    setup_ok=false
    sound.reset()
    sound.stream=null
    camera.current=false
    queue_free()
