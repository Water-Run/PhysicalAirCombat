# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Read the installed catalogue, including text-only powerplants. Do not
## infer coverage from the number of files in the photograph directory.
const C=preload("res://carbon.gd")
const ARCHIVE=preload("res://wiki_history.gd")
const ARTICLE=preload("res://handbook_model.gd")
const TOPICS=preload("res://wiki_landmarks.gd")
const PHOTO=preload("res://handbook_photo.gd")
const IDS=preload("res://aircraft_inventory.gd")
const MANUAL=preload("res://store_manual.gd")
const DEVICE=preload("res://equipment_manual.gd")
const READER=preload("res://wiki_page.gd")
const N=preload("res://designations.gd")
const LANGS=["zh_CN","zh_TW","en"]
var failures:=0
var plates:Dictionary={}
var studies:Dictionary={}
var concepts:Dictionary={}
var views:=0
var with_notes:=0
var annotations:=0
var unmarked:Array[String]=[]
var data:=ProjectSettings.globalize_path("res://../data")

func _initialize()->void:
    create_timer(210.).timeout.connect(quit.bind(4))
    call_deferred("run")

func check(ok:bool,why:String)->void:
    if not ok:
        failures+=1
        push_error(why)

func photo(id:String)->void:
    if id.is_empty() or plates.has(id):return
    var info:=PHOTO.description(id)
    if info.has("sha256") and FileAccess.file_exists(info.path):
        check(FileAccess.get_sha256(info.path)==info.sha256,"image digest "+id)
    check(PHOTO.texture(id)!=null and info.get("source","").begins_with("https://")
        and info.get("license_url","").begins_with("https://") and not info.get("credit","").is_empty()
        and not info.get("caption","").is_empty() and not info.get("caption_en","").is_empty(),"photo "+id)
    plates[id]=true

func verify_entry(id:String,air:=false)->void:
    if not PHOTO.description(id).is_empty():photo(id)
    var refs:Array=ARTICLE.REFERENCES.SOURCES.get(id,[])
    check(not refs.is_empty() or id in ["store-8","store-9"],"missing bibliography "+id)
    for ref in refs:check(ref[1].begins_with("https://") and ref[0]!="","bad source "+id)
    for lang in LANGS:
        var study:=ARTICLE.STUDIES.study(id,lang)
        if study.is_empty():
            check(false,"missing study "+id)
            return
        check(study[1].length()>36 and study[0]!="","short passage "+id)
        check(study[2]!=id,"repeated main image "+id)
        photo(study[2])
        var history:=ARCHIVE.aircraft(id,lang) if air else ARCHIVE.equipment(id,lang)
        check(history.size()>=2 and history.back()[0] in ["资料","資料","Sources"],"source row "+lang+id)
        if lang=="en":
            check(history.back()[0]=="Sources","translation "+id)
            for row in history.slice(0,-1):
                for ch in row[1]:check(ch<"一" or ch>"鿿","unexpected fallback "+id)
        for n in ARTICLE.PLATES.get(id,{}):
            check(n<history.size()-1,"unreachable photo "+id)
            photo(ARTICLE.PLATES[id][n])
    studies[id]=true

func check_layout(page:Control,id:String)->void:
    var figures:Dictionary=page.sheet.get_meta("figures",{})
    var numbers:=[]
    for label in page.heights:
        if str(label.name).ends_with("Caption"):
            for n in range(1,figures.size()+1):
                if label.text.begins_with(PHOTO.legend(n,"")):numbers.append(n)
    check(numbers==range(1,figures.size()+1),"unordered or missing figure captions "+id+" "+str(numbers))
    if not page.notes.items.is_empty():with_notes+=1
    else:unmarked.append(id)
    for i in page.notes.items.size():
        var note:Dictionary=page.notes.items[i]
        annotations+=1
        check(note.button.size.x>10 and note.button.size.y>10 and note.body.length()>20,"marker "+id)
        check(note.line.text[note.pos]==page.notes.SUPERSCRIPT[i],"number "+id)
        for source in note.sources:check(source[1].begins_with("https://"),"note source "+id)
    if id in ["engine-CFM56-7B26","turbofan"]:
        check(page.notes.items.any(func(item):return item.title=="737 NG"),"missing NG note "+id)
    var seen:Array[Rect2]=[]
    for label in page.heights:
        var r:Rect2=label.get_rect()
        check(r.position.x>=-.5 and r.end.x<=page.sheet.size.x+1 and r.end.y<=page.sheet.size.y+1,
            "outside article "+id+" "+str(label.name))
        for other in seen:check(not r.intersects(other),"overlap "+id+" "+str(label.name))
        seen.append(r)
    views+=1

func exercise(page:Control,id:String)->void:
    check(page.article.sheet==null,"article eagerly built "+id)
    page.return_book.pressed.emit()
    var item:ARTICLE=page.article
    await process_frame
    await process_frame
    check_layout(item,id)
    check(item.visible and item.sheet.has_node("StudyText") and item.sheet.has_node("Chronology"),"article "+id)
    item.index.item_selected.emit(item.index.item_count-1)
    check(item.scroll.scroll_vertical>0 and item.sheet.size.y<=item.scroll.scroll_vertical+item.scroll.size.y+2,"last source "+id)
    item.index.item_selected.emit(0)
    check(item.scroll.scroll_vertical==0 and page.step_back(),"return "+id)
    page.free()

func run()->void:
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if not sim or not sim.open(data):quit(2);return
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var info:Dictionary=JSON.parse_string(sim.exchange('{"op":"info"}'))
    var inventory:=IDS.scan(info.aircraft,profiles,data)
    preload("res://performance.gd").install(data)
    var cat:=preload("res://wiki_catalog.gd").new()
    cat.build(profiles,inventory.models)
    for id in inventory.models:verify_entry(id,true)
    for id in cat.articles:
        var record:Dictionary=cat.articles[id]
        if id.begins_with("engine-") or record.has("model"):verify_entry(id)
        else:
            check(TOPICS.sources(id).size()>0,"topic source "+id)
            if id!="airExercises":
                check(cat.ENGLISH.TOPICS.has(id) and cat.ENGLISH.TOPICS[id].size()==5,"English copy "+id)
            for lang in LANGS:
                var text:=ARCHIVE.concept(id,lang)
                check(text.length()>40 and not concepts.has(text+lang),"missing or repeated topic "+id)
                concepts[text+lang]=true
        if READER.PLATES.has(id):photo(READER.PLATES[id])
        if not record.has("model") and not record.figure.is_empty():
            for lang in LANGS:
                check(not READER.FIGURE.explanation(record.figure,lang).is_empty(),"diagram caption "+id)
    for code in MANUAL.TYPES:verify_entry("store-"+str(code))
    check(cat.rows().any(func(row):return row[0]=="wiki/engine-RD-33" and "Two separate flow paths" in row[3]),"article search")
    check(cat.rows().any(func(row):return row[0]=="wiki/weatherRadar" and "KNQA" in row[3]),"concept search")
    for lang in LANGS:
        N.configure({"language":lang})
        C.apply_palette(lang=="en",0)
        var sz:=Vector2(600. if lang=="zh_TW" else 1100.,710.)
        for id in cat.articles:
            if cat.articles[id].has("model"):
                var page:=DEVICE.new()
                root.add_child(page)
                page.size=sz
                page.theme=C.theme()
                page.setup(cat,id,sim,false,data)
                await exercise(page,id)
            else:
                var page:=READER.new()
                root.add_child(page)
                page.size=sz
                page.theme=C.theme()
                page.setup(cat,id,false)
                await process_frame
                await process_frame
                check_layout(page,id)
                page.free()
        for code in MANUAL.TYPES:
            var page:=MANUAL.new()
            root.add_child(page)
            page.size=sz
            page.theme=C.theme()
            page.setup(MANUAL.TYPES.find(code),[],false)
            check(page.titles.count("演示")==1,"demo "+str(code))
            page.show_section(page.titles.find("演示"))
            if not page.lab.enabled:
                page.panel.get_node("ExhibitOrbit").value=90.
                check(is_equal_approx(page.yaw,PI*.5) and page.plate==null,"geometry "+str(code))
                page._reset_view()
                check(absf(page.demo_orbit.value-rad_to_deg(page.yaw))<=.51,"orbit reset "+str(code))
            else:check(page.plate!=null,"lab "+str(code))
            await exercise(page,"store-"+str(code))
        print("Checked ",lang," views ",views," without annotations ",unmarked)
        check(unmarked.is_empty(),"check terms and localised text in "+str(unmarked))
        unmarked.clear()
    sim.close()
    print("Inline notes ",annotations," across ",with_notes," views")
    print("Wiki studies ",studies.size()," topics ",concepts.size()/LANGS.size()," photos ",plates.size()," views ",views," failures ",failures)
    quit(int(failures>0))
