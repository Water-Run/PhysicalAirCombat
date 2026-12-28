# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run against an installed fleet with --headless -s res://tests/aircraft_history.gd.
## The reader uses a private stand. No mission or user preference file is opened.
const ARCHIVE=preload("res://wiki_history.gd")
const ALBUM=preload("res://flight_album.gd")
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
    check(pic!=null and pic.texture!=null,"missing flight still")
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
    check(is_instance_valid(page.stage.rig) and page.stage.frame.own.id==key,"model substitution")
    var tab:=page.titles.find("历史")
    check(tab==page.titles.size()-1 and tab>=5,"missing history")
    if tab<0:
        page.free()
        return
    page.tabs[tab].pressed.emit()
    await settle()
    check(page.current==tab and page.history==ARCHIVE.aircraft(key,LABELS.locale),"article language")
    check(page.tabs[tab].text=={"zh_CN":"历史","zh_TW":"歷史","en":"History"}[LABELS.locale],"tab language")
    check(page.history.size()>=5 and page.history.back()[0] in ["资料","資料","Sources"],"missing source")
    verify_text(page)
    page.scroll.scroll_vertical=100000
    await settle()
    var bottom:=page.scroll.scroll_vertical
    var source:=page.panel.get_node_or_null("HistoryText4") as Label
    check(bottom>0 and source!=null and source.position.y+source.size.y<=bottom+page.scroll.size.y,"last paragraph unreachable")
    var saved:=page.save_reader()
    page.show_section(0)
    await settle()
    page.restore_reader(saved)
    await settle()
    check(page.current==tab and abs(page.scroll.scroll_vertical-bottom)<=1,"lost reading position")
    page.reading_toggle.pressed.emit()
    await settle()
    verify_text(page)
    check(page.pane_mode==2 and page.scroll.scroll_vertical>0,"continuous reading did not scroll")
    check(page.step_back() and page.current==tab and page.pane_mode==0,"return lost chapter")
    await settle()
    check(abs(page.scroll.scroll_vertical-bottom)<=1,"leaving continuous reading lost position")
    page.show_section(0)
    page.show_section(tab)
    page.show_section(1)
    await settle()
    check(page.current==1 and page.scroll.scroll_vertical==0,"stale chapter scroll")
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
    check(rows.any(func(r):return r[0]=="wiki/engine-D30KU154-II" and r[3].contains("图-154M")),
        "Tu-154 engine search")
    check(ARCHIVE.STILLS.size()>=13,"missing airframe articles")
    var pages:=0
    for key in ARCHIVE.STILLS:
        context=key
        check(key in fleet.models,"missing installed airframe")
        if key not in fleet.models:continue
        check(key in GUIDE.MODELS and key in ARCHIVE.AIR_EN and key in ARCHIVE.AIR_TW,"fallback text")
        var photo:String=ARCHIVE.STILLS[key][0]
        check(ALBUM.PHOTOS.any(func(p):return p.id==photo and p.subject=="air:"+key),"wrong illustration")
        for language in ["zh_CN","zh_TW","en"]:
            LABELS.configure({"language":language})
            for w in [740,1250]:
                context="%s %s %d"%[key,language,w]
                await exercise(key,profiles[key],key in fleet.pilots,catalog.equipment[key],w)
                pages+=1
        print(key," history checked")
    context="index"
    for pair in [["A340-313","D-AIGO"],["Tu-154","RA-85684"],["MiG-29A","9.12"],["J-12","1975"]]:
        check(GUIDE.keywords(pair[0],profiles[pair[0]]).contains(pair[1]),"search "+pair[1])
    sim.close()
    print("history ",pages," views, ",attempts," checks, ",errors," failures")
    quit(1 if errors else 0)
