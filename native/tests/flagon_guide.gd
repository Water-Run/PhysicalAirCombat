# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run the current flight handbook and check the labels and installed exhibits.
const TYPE:="Su-15TM"
const LABELS=preload("res://designations.gd")
const PERF=preload("res://performance.gd")
const C=preload("res://carbon.gd")
const GUIDE=preload("res://aircraft_guide.gd")
const CATALOG=preload("res://wiki_catalog.gd")
const DEVICES=preload("res://equipment_manual.gd")
var failures:=0
var captures:=0
var folder:=""
func _initialize()->void:
    create_timer(150.).timeout.connect(quit.bind(4))
    call_deferred("run")
func check(value:bool,why:String)->void:
    if value:return
    push_error(why)
    failures+=1
func shot(id:String)->void:
    for j in 6:await process_frame
    if not folder.is_empty():
        await RenderingServer.frame_post_draw
        var pic:=root.get_texture().get_image()
        check(pic.save_png(folder+"flagon-"+id+".png")==OK,"write "+id)
        captures+=1
func run()->void:
    if DisplayServer.get_name()!="headless":
        var args:=OS.get_cmdline_user_args()
        if args.is_empty() or not args[0].is_valid_filename():quit(1);return
        folder=ProjectSettings.globalize_path("res://../build/pictures/")+args[0]+"/"
        DirAccess.make_dir_recursive_absolute(folder)
    var path:=ProjectSettings.globalize_path("res://../data")
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(path):quit(2);return
    PERF.install(path)
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    var book:=CATALOG.new()
    book.build(profiles,[TYPE])
    check(book.equipment[TYPE].size()==3,"device links")
    root.content_scale_size=Vector2i(1520,924)
    C.apply_palette(false,0)
    var counts:={}
    for locale in ["zh_CN","zh_TW","en"]:
        LABELS.configure({"language":locale})
        var guide:=GUIDE.new()
        root.add_child(guide)
        guide.theme=C.theme()
        guide.size=Vector2(1520.,924.)
        guide.setup(TYPE,profiles[TYPE],sim,true,book.equipment[TYPE],false,0,{},[],path)
        check(guide.sections[1][1].size()>=15 and guide.stage.rig.flight_deck!=null,"specs or visual cockpit")
        check(guide.history.size()>=5 and str(guide.history).contains("0915346"),"individual aircraft")
        check(guide.links[2]=="engine-R13-300" and guide.links[3]=="sensor-Su-15TM" and guide.links[4]=="seat-Su-15TM","exhibit association")
        guide.show_section(2)
        await shot("system-"+locale)
        guide.get_node("ReturnArticle").pressed.emit()
        await shot("history-"+locale)
        guide.free()
        for device in ["engine-R13-300","sensor-Su-15TM","seat-Su-15TM"]:
            var page:=DEVICES.new()
            root.add_child(page)
            page.theme=C.theme()
            page.size=Vector2(1520.,924.)
            page.setup(book,device,sim,false)
            check(page.specimen!=null and page.specimen.parts>25,"exhibit "+device)
            counts[device]=page.specimen.parts
            check(page.history.back()[0]=={"zh_CN":"资料","zh_TW":"資料","en":"Sources"}[locale],"translated source "+device)
            if device=="engine-R13-300":
                check(is_equal_approx(page.specimen.length_m,4.6) and is_equal_approx(page.specimen.radius,.4535),"casing dimensions")
                page.show_section(page.titles.find("转子"))
                page.panel.get_node("EngineView1").pressed.emit()
                page.rotor_control.value=117.
                await shot("compressor-"+locale)
            if locale=="zh_CN":
                page.get_node("ReturnArticle").pressed.emit()
                await shot("article-"+device)
            page.free()
    sim.close()
    print(TYPE," handbook ",counts,", screenshots ",captures,", failures ",failures)
    quit(1 if failures else 0)
