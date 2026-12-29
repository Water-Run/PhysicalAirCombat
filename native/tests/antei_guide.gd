# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## The catalogue normally installs its performance tables from main.gd.
## Exercise the actual handbook controls and the two opposed rotor shafts.
const C=preload("res://carbon.gd")
const PERF=preload("res://performance.gd")
const WIKI=preload("res://wiki_catalog.gd")
const GUIDE=preload("res://aircraft_guide.gd")
const EQUIPMENT=preload("res://equipment_manual.gd")
const LABELS=preload("res://designations.gd")
var errors:=0
var folder:=""

func _initialize()->void:
    create_timer(120.).timeout.connect(quit.bind(4))
    call_deferred("run")

func check(ok:bool,text:String)->void:
    if not ok:
        push_error(text)
        errors+=1

func capture(title:String)->void:
    for _i in 5:await process_frame
    if folder.is_empty():return
    await RenderingServer.frame_post_draw
    check(root.get_texture().get_image().save_png(folder+title+".png")==OK,"capture")

func run()->void:
    if DisplayServer.get_name()!="headless":
        var args:=OS.get_cmdline_user_args()
        if args.size()<1 or not args[0].is_valid_filename():quit(1);return
        folder=ProjectSettings.globalize_path("res://../build/pictures/")+args[0]+"/"
        DirAccess.make_dir_recursive_absolute(folder)
    var path:=ProjectSettings.globalize_path("res://../data")
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(path):quit(2);return
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    PERF.install(path)
    var cat:=WIKI.new()
    cat.build(profiles,["An-22"])
    var curve:=PERF.new()
    curve.setup(profiles["An-22"],0.)
    curve.update(.75)
    var static_n:=curve.thrust(0.)
    curve.air(6000.)
    var high:=curve.thrust(161.11)
    check(static_n>550000. and static_n<580000. and high>160000. and high<static_n,"paired static / cruise map")
    check(cat.equipment["An-22"][2]=="engine-NK12MA" and cat.articles["engine-NK12MA"].model=="engine","missing exhibit")
    root.content_scale_size=Vector2i(1520,924)
    C.apply_palette(false,0)
    LABELS.configure({"language":"ru"})
    check(LABELS.title("An-22")=="Ан-22А Антей","factory name")
    LABELS.configure({"language":"en"})
    check(LABELS.title("An-22")=="An-22A Cock","NATO reporting name")
    LABELS.configure({"language":"zh_CN"})
    check(LABELS.title("An-22",LABELS.Scheme.ORIGIN)=="安-22A 安泰","localised factory name")
    for lang in ["zh_CN","zh_TW","en"]:
        LABELS.configure({"language":lang})
        var page:=GUIDE.new()
        root.add_child(page)
        page.theme=C.theme()
        page.size=Vector2(1520.,924.)
        page.setup("An-22",profiles["An-22"],sim,false,cat.equipment["An-22"],false,0,{},[],path)
        check(page.stage.frame.own.id=="An-22" and page.titles.has("试算"),"wrong guide")
        check(page.sections[2][1].size()==10 and page.sections[4][1].size()==4,"shaft / crew specs")
        page.show_section(2)
        check(page.sections[2][1][6][1]=={"zh_CN":"单台额定轴功率","zh_TW":"單臺額定軸功率","en":"Rated shaft power"}[lang],"shaft power label")
        await capture("an22-guide-"+lang)
        page.get_node("ReturnArticle").pressed.emit()
        await capture("an22-history-"+lang)
        page.free()
        var exhibit:=EQUIPMENT.new()
        root.add_child(exhibit)
        exhibit.theme=C.theme()
        exhibit.size=Vector2(1520.,924.)
        exhibit.setup(cat,"engine-NK12MA",sim,false)
        check(exhibit.history.back()[0]=={"zh_CN":"资料","zh_TW":"資料","en":"Sources"}[lang],"engine article language")
        exhibit.get_node("ReturnArticle").pressed.emit()
        await capture("an22-engine-"+lang)
        exhibit.free()
    LABELS.configure({"language":"zh_CN"})
    var item:=EQUIPMENT.new()
    root.add_child(item)
    item.theme=C.theme()
    item.size=Vector2(1520.,924.)
    item.setup(cat,"engine-NK12MA",sim,false)
    check(item.specimen.parts>100 and item.sections[0][1].size()==6,"incomplete engine display")
    await capture("an22-gearbox")
    item.show_section(item.titles.find("转子"))
    item.panel.get_node("EngineView1").pressed.emit()
    for degrees in [67.,91.,121.,31.,0.]:
        item.rotor_control.value=degrees
        check(absf(item.rotor.rotation.z-deg_to_rad(degrees))<.0001,"forward hub")
        check(absf(item.specimen.rear_hub.rotation.z+deg_to_rad(degrees))<.0001,"rear hub")
    check(not item.specimen.cover.visible,"cutaway cover")
    await capture("an22-reducer")
    print("An-22 handbook, display elements ",item.specimen.parts,", thrust ",static_n," / ",high," N. Errors ",errors)
    item.free()
    sim.close()
    await process_frame
    quit(1 if errors else 0)
