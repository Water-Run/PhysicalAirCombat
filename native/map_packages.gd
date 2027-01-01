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

# Area between the chart parallels on the WGS84 ellipsoid, including water.
# A projected map carries the integral over its actual boundary with the survey.
static func _strip(latitude:float)->float:
    const A_KM:=6378.137
    const E2:=.0066943799901413165
    var e:=sqrt(E2)
    var s:=sin(deg_to_rad(latitude))
    return .5*A_KM*A_KM*(1.-E2)*(s/(1.-E2*s*s)+atanh(e*s)/e)

static func area_km2(map:Dictionary)->float:
    var area:Variant=map.get("area_km2")
    if area==null and map.get("summary") is Dictionary:area=map.summary.get("area_km2")
    if (area is float or area is int) and is_finite(area) and area>0.:return area
    if map.has("frame_m"):
        var frame:Dictionary=map.frame_m
        return (frame.east-frame.west)*(frame.north-frame.south)/1e6
    var box:Dictionary=map.get("chart",map.get("chart_bounds_deg",map.get("bounds_deg",{})))
    if not box.has_all(["west","east","south","north"]):return 0.
    var arc:float=box.east-box.west
    if arc<0.:arc+=360.
    if box.north>90. or box.south< -90. or box.south>=box.north or arc<=0. or arc>360.:return 0.
    return deg_to_rad(arc)*(_strip(box.north)-_strip(box.south))

static func extent(map:Dictionary)->String:
    if map.has("frame_m"):
        var f:Dictionary=map.frame_m
        return "%.0f × %.0f km"%[(f.east-f.west)/1000.,(f.north-f.south)/1000.]
    var b:Dictionary=map.chart
    return _range(b.south,b.north,"N","S")+"  "+_range(b.west,b.east,"E","W")

static func _range(lo:float,hi:float,positive:String,negative:String)->String:
    if lo>=0. and hi>=0.:return _degrees(lo)+"–"+_degrees(hi)+"°"+positive
    if lo<=0. and hi<=0.:return _degrees(-lo)+"–"+_degrees(-hi)+"°"+negative
    return _degrees(absf(lo))+"°"+(negative if lo<0. else positive)+"–"+_degrees(absf(hi))+"°"+(negative if hi<0. else positive)

static func _degrees(value:Variant)->String:
    return ("%.2f"%float(value)).rstrip("0").rstrip(".")
