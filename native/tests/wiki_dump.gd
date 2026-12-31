# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Lists what the installed game can show in the manual and writes it as
## JSON for tools/catalog_gaps.py. It reads the same inventory, article
## builder, photo index and exhibits as the manual. Nothing is typed in here.
##   godot --headless --path native -s res://tests/wiki_dump.gd -- --out=<file>
const IDS=preload("res://aircraft_inventory.gd")
const N=preload("res://designations.gd")
const PERF=preload("res://performance.gd")
const GUIDE=preload("res://aircraft_guide.gd")
const PHOTO=preload("res://handbook_photo.gd")
const ARCHIVE=preload("res://wiki_history.gd")
const STORES=preload("res://store_manual.gd")
const STORIES=preload("res://equipment_stories.gd")
const RIG=preload("res://rig.gd")
const FORM=preload("res://handbook_model.gd")
const ENGINE=preload("res://engine_exhibit.gd")
const UI=preload("res://ui_language.gd")
const HOME=preload("res://home.gd")
var sim:RefCounted

func _initialize()->void:
    call_deferred("run")

func _meshes(node:Node)->Array:
    # Visible surfaces and their overall size. An empty exhibit reads 0.
    var count:=0
    var box:=AABB()
    for part in node.find_children("*","MeshInstance3D",true,false):
        if part.mesh==null or part.mesh.get_surface_count()==0:continue
        var here:Transform3D=part.transform
        var up:Node=part.get_parent()
        while up!=null and up!=node:
            if up is Node3D:here=up.transform*here
            up=up.get_parent()
        var piece:AABB=here*part.mesh.get_aabb()
        box=piece if count==0 else box.merge(piece)
        count+=1
    return [count,snappedf(box.size.x,.001),snappedf(box.size.y,.001),snappedf(box.size.z,.001)]

func _photo(key:String)->Dictionary:
    var data:=PHOTO.description(key)
    if data.is_empty():return {}
    return {"path":data.get("path",""),"caption":data.get("caption",""),"caption_en":data.get("caption_en",""),
        "related":data.get("related",false),"license":data.get("license",""),"credit":data.get("credit",""),
        "source":data.get("source",""),"loads":PHOTO.texture(key)!=null}

func _rows(rows:Array)->Array:
    return rows.map(func(row):return [str(row[0]),str(row[1])])

func _translated(value:String)->bool:
    # English mode falls back to the stored Chinese when no text exists.
    N.locale="en"
    UI.install("en")
    var shown:=UI.text(value)
    UI.install("zh_CN")
    N.locale="zh_CN"
    return shown!=value

func run()->void:
    var target:=""
    for item in OS.get_cmdline_user_args():
        if item.begins_with("--out="):target=item.trim_prefix("--out=")
    var root_:=ProjectSettings.globalize_path("res://../")
    var data:=root_+"data"
    sim=ClassDB.instantiate("FlightRuntime")
    if target.is_empty() or sim==null or not sim.open(data):
        push_error("Needs --out=<file> and the flight library")
        quit(2)
        return
    N.locale="zh_CN"
    var info:Dictionary=JSON.parse_string(sim.exchange('{"op":"info"}'))
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var inventory:=IDS.scan(info.aircraft,profiles,data)
    PERF.install(data)
    var out:={"format":1,"registered":info.aircraft.map(func(row):return row.id),"models":inventory.models,"pilots":inventory.pilots,
        "weather":HOME.WEATHER,"aircraft":{},"stores":{},"articles":{},"engines":{}}
    var catalog:=preload("res://wiki_catalog.gd").new()
    catalog.build(profiles,inventory.models)
    for code in profiles:
        var profile:Dictionary=profiles[code]
        var path:="res://generated/%s.scn"%code
        var row:={"name":profile.name,"role":profile.role,"shown":N.full_name(code,profile.name),"installed":code in inventory.models,
            "scene":ResourceLoader.exists(path),"story":GUIDE.MODELS.has(code),"text":GUIDE.description(code,profile).map(str),
            "form":FORM.FORM.get(code,[]).map(str),"history":{},"photo":_photo(code),"engines":profile.engines.map(func(e):return e.id)}
        for tag in ["zh_CN","zh_TW","en"]:
            var archive:Dictionary=ARCHIVE.AIR if tag=="zh_CN" else ARCHIVE.AIR_TW if tag=="zh_TW" else ARCHIVE.AIR_EN
            row.history[tag]=_rows(archive.get(code,[]))
        if row.scene and row.installed:
            var scene:=(load(path) as PackedScene).instantiate()
            row["meshes"]=_meshes(scene)
            scene.free()
        out.aircraft[code]=row
    for code in STORES.CANDIDATES:
        var key:="store-%d"%code
        var row:={"title":N.store_title(code),"installed":code in STORES.TYPES,"notes":STORES.NOTES.get(code,[]).map(str),"photo":_photo(key),
            "tank":code in N.TANK_TYPES,"history":_rows(STORIES.history(key,"zh_CN")),"history_en":_rows(STORIES.history(key,"en")),
            "intro":STORIES.intro(key,"zh_CN",""),"intro_en":STORIES.intro(key,"en","")}
        if row.installed:
            var piece:=RIG.component(code)
            row["meshes"]=_meshes(piece)
            piece.free()
        out.stores[str(code)]=row
    for id in catalog.articles:
        var a:Dictionary=catalog.articles[id]
        var row:={"group":a.group,"title":catalog.title_for(id),"term":a.term,"lead":a.lead,"principle":a.principle,"observe":a.observe,
            "limits":a.limits,"links":a.links,"figure":a.figure,"aircraft":a.aircraft,"model":a.get("model",""),"bench":a.has("bench"),
            "concept":ARCHIVE.concept(id),"photo":_photo(id),"english":_translated(a.lead),
            "history":_rows(ARCHIVE.equipment(id,"zh_CN")),"history_en":_rows(ARCHIVE.equipment(id,"en")),
            "intro_en":STORIES.fit_text(id,"en","") if a.has("model") else ""}
        if a.group=="发动机" and id.begins_with("engine-"):
            var key:String=id.trim_prefix("engine-")
            row["form"]=ENGINE.FORMS.has(key)
            row["table"]=PERF.maps.has(key)
            if row.form:
                var bench:=ENGINE.new()
                bench.build(key)
                row["meshes"]=_meshes(bench)
                bench.free()
        out.articles[id]=row
    # Engines named by any profile, including airframes without a model yet.
    for code in profiles:
        for engine in profiles[code].engines:
            var id:=str(engine.id)
            if not out.engines.has(id):
                out.engines[id]={"article":catalog.articles.has("engine-"+id),"form":ENGINE.FORMS.has(id),"table":PERF.maps.has(id),"aircraft":[]}
            if code not in out.engines[id].aircraft:out.engines[id].aircraft.append(code)
    var file:=FileAccess.open(target,FileAccess.WRITE)
    if file==null:
        push_error("Cannot write "+target)
        quit(3)
        return
    file.store_string(JSON.stringify(out,"\t",false))
    file.close()
    print("wiki inventory  models %d  profiles %d  articles %d  stores %d"%[inventory.models.size(),profiles.size(),out.articles.size(),out.stores.size()])
    quit(0)
