# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Choose a real flight still once per sortie. The flight seed, control
## history, private room state and the operating system RNG are untouched.
const ALBUM=preload("res://flight_album.gd")
const NAMES=preload("res://designations.gd")
const SKY=preload("res://ephemeris.gd")
const HISTORY:="user://flight-gallery.cfg"
const MAX_RECENT:=24
var rng:=RandomNumberGenerator.new()
var seen:Dictionary={}
var recent:Array=[]
var last_subject:=""
var last_scene:=""
var loaded:=false
var light:=-1
var weather:=-1
var solar_classes:Dictionary={}

func _init()->void:
    rng.randomize()

# Use the seat's actual starting packet. A preset may have been edited,
# an opponent omitted from this mission, or a tank left on the ground.
static func subjects(frame:Dictionary,field:Dictionary)->Dictionary:
    var result:Dictionary={}
    # Only the local seat's geographic origin is relevant. The menu tour,
    # another team's spawn and the player's desktop location are unrelated.
    var point:Array=frame.get("own",{}).get("position",[])
    if point.size()>=2 and is_finite(float(point[0])) and is_finite(float(point[1])):
        var east:=111320.*cos(deg_to_rad(float(point[0])))
        var nearest:=INF
        var place:=""
        for key in ALBUM.REGIONS:
            for area in ALBUM.REGIONS[key][1]:
                var dy:=absf(float(area[0])-float(point[0]))*110790.
                var dx:=absf(float(area[1])-float(point[1]))*east
                var d:=dx*dx+dy*dy
                if dy<=float(area[2]) and dx<=float(area[3]) and d<nearest:
                    nearest=d
                    place=key
        if not place.is_empty():result["map:"+place]=true
        if field.has("id") and field.has("lat") and field.has("lon"):
            var delta:=Vector2((float(point[1])-float(field.lon))*east,(float(point[0])-float(field.lat))*110790.)
            # Normal starts include approaches and offsets from the threshold.
            if delta.length()<=maxf(11000.,float(field.get("length",0.))*3.):
                result["field:"+str(field.id)]=true
    var aircraft:Array=[frame.get("own",{})]
    aircraft.append_array(frame.get("peers",[]))
    for craft in aircraft:
        var code:=str(craft.get("id",""))
        if code.is_empty():continue
        result["air:"+code]=true
        for m in craft.get("mounts",[]):
            if m.size()<2 or int(m[1]) not in [0,1] or int(m[0])<2:continue
            result["store:"+str(int(m[0]))]=true
            result[code+":"+str(int(m[0]))]=true
        var tanks:Array=[craft.get("centerTank",0)]
        tanks.append_array(craft.get("wingTanks",[]))
        for tank in tanks:
            if int(tank)>1:
                result["store:"+str(int(tank))]=true
                result[code+":"+str(int(tank))]=true
    for obj in frame.get("objects",[]):
        if int(obj.get("type",0))>1:result["store:"+str(int(obj.type))]=true
    return result

static func eligible(pool:Array,actors:Dictionary)->Array:
    var matches:Array=[]
    for photo in pool:
        if not actors.has(photo.subject):continue
        if photo.has("requires") and not actors.has(photo.requires):continue
        matches.append(photo)
    return matches

func restore(path:String)->void:
    loaded=true
    var file:=ConfigFile.new()
    if not FileAccess.file_exists(path) or file.load(path)!=OK:return
    var values:Variant=file.get_value("album","seen",[])
    var history:Variant=file.get_value("album","recent",[])
    var valid:Dictionary={}
    for photo in ALBUM.PHOTOS:valid[photo.id]=photo
    if values is Array:
        for key in values:
            if key is String and valid.has(key):seen[key]=true
    if history is Array:
        for key in history:
            if key is String and valid.has(key) and not recent.has(key):
                recent.append(key)
                if recent.size()>=MAX_RECENT:break
    if not recent.is_empty():
        var last:Dictionary=valid[recent[0]]
        last_subject=last.subject
        last_scene=last.scene

func save(path:String)->Error:
    var file:=ConfigFile.new()
    file.set_value("album","seen",seen.keys())
    file.set_value("album","recent",recent)
    return file.save(path)

static func phase(day:int,hour:float,lat:float,lon:float)->int:
    var y:float=SKY.solve(day,hour,lat,lon).sun.y
    if y<-.105:return 0
    if y>.24:return 2
    return 1 if hour<12. else 3

func _fit(photo:Dictionary)->int:
    if light<0:return 0
    if not solar_classes.has(photo.id):
        solar_classes[photo.id]=phase(photo.day,photo.hour,photo.lat,photo.lon)
    var illumination:=int(solar_classes[photo.id])
    var sky:=int(photo.weather)
    var same_sky:=sky==weather
    var related:=(sky<=1 and weather<=1) or (sky>=3 and weather>=3)
    var same_light:=illumination==light
    # Preserve variety when the exact light and weather combination is
    # absent. Matching both has first priority within the unused subjects.
    return (5 if same_light else 1 if illumination%2==1 and light%2==1 else 0)+(4 if same_sky else 2 if related else 0)

func draw(matches:Array)->Dictionary:
    if matches.is_empty():return {}
    # Complete a shuffled cycle even if one subject owns many more pictures.
    # Clear only this sortie's eligible entries at the boundary. Do not reset
    # other aircraft or airfields when changing a loadout and coming back.
    var fresh:Array=[]
    for photo in matches:
        if not seen.has(photo.id):fresh.append(photo)
    if fresh.is_empty():
        for photo in matches:seen.erase(photo.id)
        fresh=matches.duplicate()
    # Enforce a rolling cooldown over cycle boundaries. As the available
    # pool shrinks relax the oldest exclusion first, never the newest.
    var cooldown:=mini(recent.size(),mini(MAX_RECENT,matches.size()>>1))
    var candidates:Array=[]
    while cooldown>=0:
        for photo in fresh:
            var offset:=recent.find(photo.id)
            if offset<0 or offset>=cooldown:candidates.append(photo)
        if not candidates.is_empty():break
        cooldown-=1
    var different_scene:=candidates.filter(func(p):return p.scene!=last_scene)
    if not different_scene.is_empty():candidates=different_scene
    var subjects_:Dictionary={}
    for photo in candidates:
        if not subjects_.has(photo.subject):subjects_[photo.subject]=[]
        subjects_[photo.subject].append(photo)
    if subjects_.size()>1:subjects_.erase(last_subject)
    var weights:=PackedFloat32Array()
    for options in subjects_.values():
        var best:=0
        for photo in options:best=maxi(best,_fit(photo))
        weights.append(1.+best*best*.13)
    var subject:String=subjects_.keys()[rng.rand_weighted(weights)]
    var choices:Array=subjects_[subject]
    weights.clear()
    for photo in choices:
        var score:=_fit(photo)
        weights.append(1.+score*score*.22)
    return choices[rng.rand_weighted(weights)]

func remember(photo:Dictionary)->void:
    seen[photo.id]=true
    recent.erase(photo.id)
    recent.push_front(photo.id)
    if recent.size()>MAX_RECENT:recent.pop_back()
    last_subject=photo.subject
    last_scene=photo.scene

func choose(frame:Dictionary,field:Dictionary,config:Dictionary,persist:=true)->Dictionary:
    if persist and not loaded:restore(HISTORY)
    var point:Array=frame.get("own",{}).get("position",[])
    weather=int(config.get("weather",-1))
    light=-1
    if point.size()>=2 and config.has("hour"):
        light=phase(int(config.get("day",SKY.today())),float(config.hour),point[0],point[1])
    var matches:=eligible(ALBUM.PHOTOS,subjects(frame,field))
    while not matches.is_empty():
        var photo:=draw(matches)
        var path:="res://gallery/"+str(photo.id)+".webp"
        # Runtime lookup keeps the full collection out of resident memory.
        if ResourceLoader.exists(path):
            var picture:=load(path) as Texture2D
            if picture!=null:
                remember(photo)
                if persist and save(HISTORY)!=OK:push_warning("Cannot save recent loading pictures")
                var choice:=photo.duplicate()
                choice.image=picture
                return choice
        matches.erase(photo)
    return {}

static func title(photo:Dictionary,field:Dictionary,naming:int)->String:
    var tag:String=photo.subject
    var code:=tag.get_slice(":",1)
    match tag.get_slice(":",0):
        "air":return NAMES.title(code,naming)
        "store":return NAMES.store_title(int(code))
        "field":return str(field.name)+"  "+code
        "map":return str(ALBUM.REGIONS[code][0])
    return NAMES.STRAIT_TITLE
