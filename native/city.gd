# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
const GEO=preload("res://geo.gd")
const DISTRICT=preload("res://district.gd")
const ROAD=preload("res://shaders/road.gdshader")
var road:=ShaderMaterial.new()
var locations:Array=[]
var neighbours:Dictionary={}
var districts:Dictionary={}
var path:=""
var noise_tex:Texture2D
var compact:=false
var first:=true
var terrain:MeshInstance3D
var railway:=preload("res://railways.gd").new()
var decks:=preload("res://bridges.gd").new()
var islands:=preload("res://islets.gd").new()
var landmarks:=preload("res://landmarks.gd").new()

func open(root:String,detail:Texture2D,low:bool,land:MeshInstance3D=null)->bool:
    path=root
    noise_tex=detail
    compact=low
    terrain=land
    road.shader=ROAD
    road.set_shader_parameter("grain",detail)
    road.set_shader_parameter("range_m",4510. if low else 11660.)
    add_child(landmarks)
    if not landmarks.open(root,detail,low,land):return false
    add_child(railway)
    if not railway.open(root,low):return false
    add_child(decks)
    if not decks.open(root,compact):return false
    add_child(islands)
    if not islands.open(root,compact,detail):return false
    var places:=root+"/city/districts.json"
    if FileAccess.file_exists(places):
        locations=JSON.parse_string(FileAccess.get_file_as_string(places))
    else:
        locations=JSON.parse_string(FileAccess.get_file_as_string(root+"/city/regions.json"))
        locations.push_front({"key":"fuzhou","lat":26.057,"lon":119.31,"width":32000.,"height":24000.})
    for entry in locations:
        entry["radius"]=Vector2(entry.width,entry.height).length()*.5
        # Keep a margin for local curvature and the hysteresis of loaded
        # districts. Do not stat every file or project the whole map per frame.
        var r:float=entry.radius+26000.
        var dx:=r/95500.
        var dy:=r/110000.
        for i in range(floori((entry.lon-dx)*4.),floori((entry.lon+dx)*4.)+1):
            for j in range(floori((entry.lat-dy)*4.),floori((entry.lat+dy)*4.)+1):
                var key:=Vector2i(i,j)
                if not neighbours.has(key):neighbours[key]=[]
                neighbours[key].append(entry)
    return not locations.is_empty() and FileAccess.file_exists(root+"/city/"+locations[0].key+".roads")

func sync(geo:GEO,air:Dictionary) -> void:
    if terrain==null:return
    landmarks.sync(geo,air)
    decks.sync(geo,air)
    islands.sync(geo,air)
    railway.sync(geo,air,terrain)
    var batch_budget:=82 if first else (5 if compact else 14)
    var budget:=13 if first else 1 if compact else 3
    var candidates:=[]
    var retained:={}
    for entry in neighbours.get(Vector2i(floori(geo.lon*4.),floori(geo.lat*4.)),[]):
        var cost:=geo.delta(entry.lat,entry.lon,geo.alt,false).length()-float(entry.radius)
        if cost<(12600. if compact else 23600.):
            candidates.append([cost,entry.key])
        if cost<=(15800. if compact else 25800.):retained[entry.key]=true
    for key in districts.keys():
        districts[key].visible=false
        if not retained.has(key):
            districts[key].queue_free()
            districts.erase(key)
    candidates.sort_custom(func(a,b):return a[0]<b[0])
    var birth:=1
    for v in candidates:
        var key:String=v[1]
        if not districts.has(key) and birth>0:
            var region:=DISTRICT.new()
            region.rail_clearance=railway.clearance.get(key,{})
            region.replaced=landmarks.replacements.get(key,{})
            add_child(region)
            if region.open(path,noise_tex,compact,key,road,terrain.provider):
                districts[key]=region
            else:
                region.queue_free()
                push_error("District page failed "+key)
            birth-=1
        if not districts.has(key):continue
        var zone:DISTRICT=districts[key]
        zone.sync(geo,air)
        batch_budget-=zone.buildings(batch_budget)
        budget-=zone.stream(Vector3.ZERO,budget)
    if not candidates.is_empty():
        road.set_shader_parameter("detailed",terrain.detailed)
        road.set_shader_parameter("rim",float(terrain.size_m))
        road.set_shader_parameter("stride",16. if compact else 8.)
        road.set_shader_parameter("phase",geo.phase(65536.))
        road.set_shader_parameter("patch",Vector2(geo.lon-terrain.origin.x,geo.lat-terrain.origin.y))
        road.set_shader_parameter("scales",Vector2(geo.east_scale,geo.north_scale))
        road.set_shader_parameter("latitude_factor",tan(deg_to_rad(geo.lat))*.5*PI/180.)
        for key in ["night","extinction","haze"]:road.set_shader_parameter(key,air[key])
    first=false
