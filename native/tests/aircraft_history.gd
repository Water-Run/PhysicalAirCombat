# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run against an installed fleet with --headless -s res://tests/aircraft_history.gd.
## The reader uses a private stand. No mission or user preference file is opened.
const ARCHIVE=preload("res://wiki_history.gd")
const PHOTO=preload("res://handbook_photo.gd")
const GUIDE=preload("res://aircraft_guide.gd")
const WIKI=preload("res://wiki_catalog.gd")
const LABELS=preload("res://designations.gd")
const INVENTORY=preload("res://aircraft_inventory.gd")
const C=preload("res://carbon.gd")
var data:=ProjectSettings.globalize_path("res://../data")
var sim:RefCounted
var attempts:=0
var errors:=0
var context:=""

func _initialize()->void:
    call_deferred("run")

func check(ok:bool,detail:String)->void:
    attempts+=1
    if not ok:
        errors+=1
        push_error(context+" "+detail)

func settle()->void:
    for i in 3:await process_frame

func verify_text(page:GUIDE)->void:
    var labels:Array[Label]=[]
    for label in page.heights:
        if not str(label.name).begins_with("History"):continue
        var step:=label.get_line_height()+label.get_theme_constant("line_spacing")
        check(label.get_line_count()*step<=label.size.y+1.,str(label.name)+" height")
        check(label.position.x>=0. and label.position.x+label.size.x<=page.panel.size.x+.5,str(label.name)+" width")
        check(label.position.y+label.size.y<=page.panel.size.y+.5,str(label.name)+" panel overrun")
        for other in labels:
            check(not other.get_rect().intersects(label.get_rect()),str(label.name)+" overlaps "+str(other.name))
        labels.append(label)
    check(labels.size()==2*page.history.size()+1,"missing entry or caption")
    for role in ["HistoryText0","HistoryTitle0","HistoryCaption"]:
        var label:=page.panel.get_node_or_null(role) as Label
        var expected:Color=C.INK if role=="HistoryText0" else C.PALE if role=="HistoryTitle0" else C.MUTED
        check(label!=null and label.get_theme_color("font_color").is_equal_approx(expected),"theme "+role)
    var pic:=page.panel.get_node_or_null("HistoryStill") as TextureRect
    if PHOTO.texture(page.story_code)!=null:check(pic!=null and pic.texture!=null,"missing reference photo")
    else:check(pic==null,"simulated still labelled as photograph")
    if pic:
        for label in labels:
            check(not pic.get_rect().intersects(label.get_rect()),str(label.name)+" obscures image")

func exercise(key:String,card:Dictionary,pilot:bool,related:Dictionary,width:int)->void:
    C.apply_palette(width<800,4 if width<800 else 0)
    var page:=GUIDE.new()
    root.add_child(page)
    page.theme=C.theme()
    page.size=Vector2(width,700.)
    page.setup(key,card,sim,pilot,related,false,0,{},[],data)
    var rescue:Array=page.sections[page.titles.find("救生")]
    check(not ["Ctrl","Shift","按住","按键","F1"].any(func(k):return k in rescue[0]),"control hints inside escape article")
    if related.has(4) and page.stage.frame.has("seat") and not page.stage.frame.seat.is_empty():
        check(rescue[1][0].size()>3 and rescue[1][0][3]=="wiki/"+related[4],"seat reference")
    check(is_instance_valid(page.stage.rig) and page.stage.frame.own.id==key,"model substitution")
    await settle()
    var article:=page.article
    check(article!=null and not article.visible and page.model_view.visible,"model did not open first")
    check(article.sheet==null,"unopened article loaded its images")
    page.get_node("ReturnArticle").pressed.emit()
    await settle()
    check(article.visible and not page.model_view.visible,"history did not open")
    if article==null:page.free();return
    check(not article.notes.items.is_empty(),"missing term note")
    for item in article.notes.items:
        check(item.button.size.y>10. and item.button.size.x>10.,"note hit box")
    var photo:=PHOTO.description(key)
    var caption:=article.sheet.get_node("ReferenceCaption") as Label
    check(not caption.text.is_empty() and article.sheet.has_node("Chronology") and
        article.sheet.has_node("Event0"),"missing caption or chronology")
    var seen:Array[Label]=[]
    for label in article.heights:
        check(label.position.y+label.size.y<=article.sheet.size.y+1.,"article height "+str(label.name))
        check(label.position.x>=0. and label.position.x+label.size.x<=article.sheet.size.x+1.,"article width")
        for other in seen:check(not other.get_rect().intersects(label.get_rect()),"overlapping article text")
        seen.append(label)
    if not photo.is_empty():
        var note:=PHOTO.citation(key)
        check(caption.text.begins_with(PHOTO.legend(1,"")),"main photograph number")
        if key=="B737-800":
            check(article.notes.items.size()==4 and article.notes.items[0].title=="737 NG","numbered 737 notes")
            for item in article.notes.items:
                var initial:=article.scroll.scroll_vertical
                item.button.pressed.emit()
                check(article.notes.origin==initial and article.scroll.scroll_vertical>0,"jump to note")
                item.back.pressed.emit()
                check(article.scroll.scroll_vertical==initial,"note return")
        check(article.sheet.has_node("ReferenceCredit") and note.contains(photo.credit) and
            note.contains(photo.source) and note.contains(photo.license_url),"missing photo credits")
        if photo.get("related",false):check(caption.text.contains("近型") or caption.text.contains("Related variant"),"unmarked variant")
        var enlarge:=article.find_child("ReferenceView",true,false) as Button
        check(enlarge!=null,"missing photo enlargement")
        if enlarge!=null:
            enlarge.pressed.emit()
            check(is_instance_valid(article.zoom) and page.step_back() and article.visible,"photo back navigation")
    else:check(caption.text==PHOTO.legend(1,PHOTO.unavailable()),"missing photo not marked")
    article.get_node("InspectModel").pressed.emit()
    check(page.pane_mode==1 and not article.visible and page.model_view.visible,"inspection mode")
    check(page.step_back() and article.visible,"inspection did not return to article")
    check("历史" not in page.titles and "传感器" in page.titles,"article mixed with specimen tabs")
    check(page.history==ARCHIVE.aircraft(key,LABELS.locale),"article language")
    check(page.history.size()>=5 and page.history.back()[0] in ["资料","資料","Sources"],"missing source")
    article.scroll.scroll_vertical=100000
    await settle()
    var saved:=page.save_reader()
    var bottom:=article.scroll.scroll_vertical
    check(bottom>0 and page.step_back() and page.model_view.visible,"history return")
    page.restore_reader(saved)
    await settle()
    check(article.visible and abs(article.scroll.scroll_vertical-bottom)<=1,"lost article position")
    page.step_back()
    saved.tab=page.tabs.size()
    saved.article=false
    page.restore_reader(saved)
    check(article.visible and page.step_back(),"legacy history link")
    page.show_section(1)
    page.reading_toggle.pressed.emit()
    await settle()
    verify_text(page)
    page.scroll.scroll_vertical=100000
    await settle()
    var source:=page.panel.get_node_or_null("HistoryText4") as Label
    check(source!=null and source.position.y+source.size.y<=page.scroll.scroll_vertical+page.scroll.size.y,"last paragraph unreachable")
    check(page.step_back() and page.current==1 and page.pane_mode==0,"return lost chapter")
    await settle()
    check(page.scroll.scroll_vertical==0,"stale chapter scroll")
    page.free()

func run()->void:
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data):
        quit(2)
        return
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var info:Dictionary=JSON.parse_string(sim.exchange('{"op":"info"}'))
    var fleet:=INVENTORY.scan(info.aircraft,profiles,data)
    var catalog:=WIKI.new()
    catalog.build(profiles,fleet.models)
    var rows:=catalog.rows()
    check(GUIDE.keywords("B737-800",profiles["B737-800"]).contains("737NG"),"missing family alias")
    check(rows.any(func(r):return r[0]=="wiki/engine-D30KU154-II" and r[3].contains("图-154M")),
        "Tu-154 engine search")
    check(GUIDE.ARTICLE.FORM.size()>=13,"missing airframe articles")
    var pages:=0
    for key in GUIDE.ARTICLE.FORM:
        context=key
        check(key in fleet.models,"missing installed airframe")
        if key not in fleet.models:continue
        check(key in GUIDE.MODELS and key in ARCHIVE.AIR_EN and key in ARCHIVE.AIR_TW,"fallback text")
        var photo:=PHOTO.description(key)
        if not photo.is_empty():
            check(PHOTO.texture(key)!=null and str(photo.source).begins_with("https://") and
                str(photo.license_url).begins_with("https://"),"photo attribution")
        for language in ["zh_CN","zh_TW","en"]:
            LABELS.configure({"language":language})
            for w in [740,1250]:
                context="%s %s %d"%[key,language,w]
                await exercise(key,profiles[key],key in fleet.pilots,catalog.equipment[key],w)
                pages+=1
        print(key," history checked")
    context="index"
    for pair in [["Su-15TM","红 16"],["An-22","UR-09307"],["Mirage-2000-5","2046"],["Lightning-F6","XR728"],["B-52H","60-0024"],["H-6N","55334"],["A340-313","D-AIGO"],["Tu-154","RA-85684"],["MiG-29A","9.12"],["J-12","1975"]]:
        check(GUIDE.keywords(pair[0],profiles[pair[0]]).contains(pair[1]),"search "+pair[1])
    sim.close()
    print("history ",pages," views, ",attempts," checks, ",errors," failures")
    quit(1 if errors else 0)
