# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Maps that this installation can load. A map needs its own description and
## the matching elevation atlas. Airports and named sites inside a map are
## contents of that map and never count as maps of their own.
static var folder:=""
static var listed:Array=[]
static var survey_folder:=""
static var previews:Array=[]

# Only the component browser includes development data. Never mutate the installed cache.
static func browse(root:String,core:String)->Array:
    if core!=survey_folder:
        survey_folder=core
        previews=preload("res://survey/catalog.gd").discover(core)
    return installed(root)+previews

static func installed(root:String)->Array:
    if root==folder:return listed
    folder=root
    listed=[]
    for file in DirAccess.get_files_at(root+"/terrain"):
        if file.get_extension()!="acd":continue
        var id:=file.get_basename()
        var path:=root+"/"+id+".json"
        if not FileAccess.file_exists(path):continue
        var about:Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
        if about is Dictionary and about.get("id","")==id and about.get("bounds_deg") is Dictionary:
            var entry:Dictionary=about.duplicate(true)
            entry["chart"]=about.get("chart_bounds_deg",about.bounds_deg)
            entry["regions"]=_regions(root)
            listed.append(entry)
    return listed

static func _regions(root:String)->int:
    # Detailed districts are optional content. Report only what is present.
    var path:=root+"/city/districts.json"
    if not FileAccess.file_exists(path):return 0
    var rows:Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
    return rows.size() if rows is Array else 0

static func contains(map:Dictionary,latitude:float,longitude:float)->bool:
    var b:Dictionary=map.chart
    return latitude>=float(b.south) and latitude<=float(b.north) and longitude>=float(b.west) and longitude<=float(b.east)

# One row per airport. The value keeps the first runway index, which is what
# the tour and the flight plan use to name a strip.
static func airports(map:Dictionary,fields:Array)->Array:
    var rows:Array=[]
    var seen:Dictionary={}
    for i in fields.size():
        var f:Dictionary=fields[i]
        if not contains(map,float(f.lat),float(f.lon)):continue
        if seen.has(f.id):rows[seen[f.id]].runways+=1
        else:
            seen[f.id]=rows.size()
            rows.append({"id":f.id,"runway":i,"runways":1})
    return rows

static func extent(map:Dictionary)->String:
    if map.get("preview_only",false):
        var f:Dictionary=map.frame_m
        return "%.0f × %.0f 公里    ·    开发预览"%[(f.east-f.west)/1000.,(f.north-f.south)/1000.]
    var b:Dictionary=map.chart
    return "%s–%s° N    %s–%s° E"%[_degrees(b.south),_degrees(b.north),_degrees(b.west),_degrees(b.east)]

static func _degrees(value:Variant)->String:
    return ("%.2f"%float(value)).rstrip("0").rstrip(".")
