# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Preview packs are opt-in editor data. Never advertise them as terrain for a sortie.
const FILES:=["region/summary.json","region/places.json","region/height.bin","region/water.png","region/coordinates.bin",
    "region/relief.webp","region/shards.json","region/roads.png","districts/index.json","sites.json"]

static func discover(root:String)->Array:
    var found:Array=[]
    var directory:=root+"/development"
    if not OS.has_feature("editor") or not DirAccess.dir_exists_absolute(directory):return found
    for folder in DirAccess.get_directories_at(directory):
        var entry:=describe(directory.path_join(folder))
        if not entry.is_empty():found.append(entry)
    return found

static func describe(path:String)->Dictionary:
    if not FileAccess.file_exists(path+"/map.json"):return {}
    for file in FILES:
        if not FileAccess.file_exists(path+"/"+file):return {}
    var shards:=preload("res://shards.gd").list(path+"/region/roads.bin")
    if shards.is_empty() or not shards.all(func(row):return FileAccess.file_exists(row.path)):return {}
    var about:Variant=JSON.parse_string(FileAccess.get_file_as_string(path+"/map.json"))
    var sites:Variant=JSON.parse_string(FileAccess.get_file_as_string(path+"/sites.json"))
    var info:Variant=JSON.parse_string(FileAccess.get_file_as_string(path+"/region/summary.json"))
    if not about is Dictionary or about.get("id")!=path.get_file() or about.get("format")!="survey-1":return {}
    if not about.has_all(["name","bounds_deg","frame_m"]) or about.get("crs")!="WGS84":return {}
    for box in [about.bounds_deg,about.frame_m]:
        if not box is Dictionary or not box.has_all(["west","south","east","north"]):return {}
        if box.west>=box.east or box.south>=box.north:return {}
    if not sites is Array or sites.is_empty() or not info is Dictionary:return {}
    if not info.has_all(["km","markers","coords","seas","grid","road_pages"]):return {}
    if not info.markers is Dictionary or info.markers.size()!=sites.size():return {}
    for pair in [info.grid,info.coords]:
        if not pair is Array or pair.size()!=2 or pair.min()<2 or pair.max()>16384:return {}
    var seen:={}
    for site in sites:
        if not site is Dictionary or not String(site.get("id","")).is_valid_identifier():return {}
        if not site.has_all(["city","name","lon","lat","height","width","depth","yaw"]):return {}
        if seen.has(site.id) or not info.markers.has(site.id):return {}
        seen[site.id]=true
        for file in ["roads.bin","surface.webp","height.bin","blocks.bin","landmark.bin"]:
            if not FileAccess.file_exists(path+"/districts/"+site.id+"/"+file):return {}
    var fields:Array=[]
    if about.has("airport_catalog"):
        if about.airport_catalog!="airports.json" or not FileAccess.file_exists(path+"/airports.json"):return {}
        var records:Variant=JSON.parse_string(FileAccess.get_file_as_string(path+"/airports.json"))
        if not records is Array:return {}
        for f in records:
            if not f is Dictionary or not f.has_all(["id","name","point","runways"]):return {}
            if not f.point is Array or f.point.size()!=2 or not f.runways is Array or f.runways.is_empty():return {}
            for strip in f.runways:
                if not strip is Array or strip.size()!=2:return {}
                for end in strip:
                    if not end is Array or end.size()!=2:return {}
        fields=records
    about.merge({"chart":info.get("chart_bounds_deg",about.bounds_deg),"root":path,"sites":sites,
        "summary":info,"preview_only":true,"airports":fields,"regions":sites.size()},true)
    return about
