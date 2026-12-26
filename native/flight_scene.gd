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
var aircraft: Dictionary={}
var fields: Array=[]
var airports: Array[Node3D]=[]
var geo:=GEO.new()
var air:=ATMOSPHERE.new()
var ground:=LAND.new()
var city:=TOWN.new()
var camera:=EYE.new()
var sound:=SOUND.new()
var fx:=VFX.new()
var deck_sun:=DirectionalLight3D.new()
var deck_fill:=OmniLight3D.new()
var setup_ok:=false
var slot:=-1
var target:=-1
var compact:=false
var config:Dictionary={}
var quality:=2
var ownship:RIG
var camera_id:=0
var data_root:=""
var last_tick:=-1

func open(root:String,packet:Dictionary,options:Dictionary,preferences:Dictionary)->bool:
    data_root=root
    config=options
    quality=int(preferences.get("quality",2))
    compact=quality==0
    geo.set_origin(packet.own.position)
    fields=JSON.parse_string(FileAccess.get_file_as_string(root+"/airfields.json"))
    slot=int(packet.slot)
    add_child(air)
    add_child(ground)
    add_child(city)
    add_child(camera)
    add_child(sound)
    add_child(fx)
    _deck_lighting()
    if not air.open(root,quality):return false
    air.setup(config)
    var field_index:=int(config.get("runway",0))
    if not ground.setup(root,geo,fields[field_index],air.surface,air.weather_map,compact):return false
    if not city.open(root,air.surface,compact):return false
    if not sound.open(root):return false
    for i in fields.size():
        var airport:=FIELD.new()
        add_child(airport)
        airport.open(fields[i],air.surface,i==field_index,int(config.get("weather",1)))
        airports.append(airport)
    ownship=_prepare(packet.own,true)
    if ownship==null:return false
    fx.open(air.surface,quality)
    settings(preferences)
    camera.switch(int(preferences.get("view",0)))
    setup_ok=true
    return true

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

func settings(preferences:Dictionary) -> void:
    camera.dynamic=preferences.get("head_motion",true)
    camera.baseline_fov=float(preferences.get("fov",64.))
    if camera.view==0:camera.fov_target=camera.baseline_fov
    camera.fov=camera.fov_target
    sound.set_level(float(preferences.get("volume",.79)))
    get_viewport().use_taa=quality>=1 and preferences.get("taa",true)
    get_viewport().scaling_3d_scale=clampf(preferences.get("resolution",1.),.55,1.25)

func _prepare(p:Dictionary,pilot:bool=false) -> RIG:
    var index:=int(p.slot)
    if aircraft.has(index) and aircraft[index].id==p.id:
        return aircraft[index]
    if aircraft.has(index):
        aircraft[index].visible=false
        aircraft[index].queue_free()
        aircraft.erase(index)
    var rig:=RIG.new()
    rig.name="Flight_%02d"%index
    add_child(rig)
    if not rig.open(p.id,pilot and ResourceLoader.exists("res://generated/"+p.id+".pit.scn")):
        rig.queue_free()
        return null
    aircraft[index]=rig
    return rig

func _airplane(p:Dictionary,s:Dictionary,time:float) -> RIG:
    var rig:=_prepare(p,int(p.slot)==slot)
    if rig==null:return null
    rig.visible=true
    rig.position=geo.local(p.position)
    rig.basis=RIG.orientation(p.angles)
    rig.pose(p,time,s)
    return rig

func switch(view:int)->void:
    if not setup_ok:return
    target=-1
    camera.switch(view)
    ownship.inside(camera.inside())

func cycle() -> void:
    if not setup_ok:return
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

func present(frame:Dictionary,seconds:float,packet:String,enable_audio:=true)->void:
    if not setup_ok:return
    var p:Dictionary=frame.own
    var s:Dictionary=frame.state
    var time:float=frame.tick/120.
    var dt:=maxf(0.,minf(seconds,.1))
    geo.set_origin(p.position)
    air.sync(geo,time)
    ground.sync(geo,time,air.parameters)
    city.sync(geo,air.parameters)
    for airport in airports:airport.sync(geo,air.parameters)
    var discontinuity:bool=last_tick<0 or frame.tick<last_tick or frame.tick-last_tick>300
    if int(p.end)!=0 and camera.inside():switch(1)
    ownship.inside(camera.inside())
    _airplane(p,s,time)
    var seen:={}
    for peer in frame.peers:
        _airplane(peer,{},time)
        seen[int(peer.slot)]=true
    for k in aircraft:
        if k!=slot and not seen.has(k):
            aircraft[k].visible=false
    if target>=0 and not seen.has(target):target=-1
    var focus:RIG=aircraft[target] if target>=0 else ownship
    camera.place(geo,focus,s,focus.last_pose,dt,discontinuity)
    deck_sun.visible=camera.inside()
    deck_fill.visible=camera.inside()
    if camera.inside():
        deck_sun.basis=air.sun.basis
        deck_sun.light_color=air.sun.light_color
        deck_sun.light_energy=air.sun.light_energy*.763
        deck_fill.position=camera.optics_origin+ownship.basis*Vector3(-.089,.025,.027)
        deck_fill.light_color=Color("edede3") if air.day>.3 else Color("faa360")
        deck_fill.light_energy=.267*air.day+.042*float(s.powered)
    fx.sync(frame,geo,aircraft,ownship,camera,dt)
    if enable_audio and not packet.is_empty():
        sound.submit(packet,camera.position,camera.basis.x,camera.receiver_velocity,camera.inside())
    last_tick=int(frame.tick)

func pause(value:bool) -> void:
    sound.stream_paused=value

func close() -> void:
    setup_ok=false
    sound.reset()
    camera.current=false
    queue_free()
