# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## The actual manual router, index and private stand. With --capture on a
## graphical test desktop, save review images to build/pictures/handbook/.
## Optional --small, --dim, --tw and --en. No user profiles are opened.
const HOME=preload("res://home.gd")
const BAY=preload("res://bay.gd")
const IDS=preload("res://aircraft_inventory.gd")
const N=preload("res://designations.gd")
var repo:=ProjectSettings.globalize_path("res://../")
var folder:=repo+"build/pictures/handbook/"
var app:=HOME.new()
var bus:=BAY.new()
var sim:RefCounted
var fail:=0
var shots:=false
var tag:=""

func _initialize()->void:
    create_timer(60.).timeout.connect(quit.bind(4))
    call_deferred("run")

func check(result:bool,why:String)->void:
    if not result:
        push_error(why)
        fail+=1

func shot(id:String)->void:
    for _i in 4:await process_frame
    if shots:
        await RenderingServer.frame_post_draw
        check(root.get_texture().get_image().save_png(folder+tag+id+".png")==OK,"image "+id)

func run()->void:
    shots=OS.get_cmdline_user_args().has("--capture") and DisplayServer.get_name()!="headless"
    if shots:DirAccess.make_dir_recursive_absolute(folder)
    var small:=OS.get_cmdline_user_args().has("--small")
    var lang:="zh_TW" if OS.get_cmdline_user_args().has("--tw") else "en" if OS.get_cmdline_user_args().has("--en") else "zh_CN"
    var dim:=OS.get_cmdline_user_args().has("--dim")
    tag=lang+("-small-" if small else "-")+("dark-" if dim else "light-")
    root.content_scale_size=Vector2i(1240,720) if small else Vector2i(1600,900)
    var data:=repo+"data"
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data):quit(2);return
    var info:Dictionary=JSON.parse_string(sim.exchange('{"op":"info"}'))
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var inventory:=IDS.scan(info.aircraft,profiles,data)
    preload("res://performance.gd").install(data)
    root.add_child(bus)
    bus.data_root=data
    root.add_child(app)
    app.size=Vector2(root.content_scale_size)
    app.preferences={"language":lang,"palette":0 if dim else 1,"accent":0}
    N.configure(app.preferences)
    app.charts=profiles
    app.fields=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
    app.runtime=sim
    app.bay=bus
    app.config={"aircraft":"F-20","runway":0,"scenario":0,"weather":1,"loadout":0,"fuel":.75}
    app.catalog=inventory.models
    app.aircraft_options.assign(inventory.pilots)
    app.wiki.build(profiles,app.catalog)
    app.section=4
    app.book.file=""
    app.ready_ui=true
    var original:=app.config.duplicate(true)
    app.redraw_page()
    await shot("index")
    var index:=app.reader.get_node("HandbookHome")
    index.find_child("PlannedAircraft",true,false).pressed.emit()
    await shot("F-20")
    var page=app.reader.get_node("AircraftGuide")
    check(page.article!=null and not page.article.visible and page.model_view.visible,"open on model")
    page.get_node("ReturnArticle").pressed.emit()
    check(page.article.visible and not page.model_view.visible,"dedicated history")
    check(page.get_node("ArticlePath").text.contains(preload("res://handbook.gd").words("资料","資料","Reference")),"reference breadcrumb")
    check(app.manual_back() and page.model_view.visible,"return to original model")
    page.get_node("ReturnArticle").pressed.emit()
    check(page.article.visible,"reference button")
    await shot("reference")
    page.article.get_node("InspectModel").pressed.emit()
    await shot("bench")
    check(page.model_view.visible and app.manual_back() and page.article.visible,"return from 3D")
    var view:=page.article.find_child("ReferenceView",true,false) as Button
    if view:
        view.pressed.emit()
        await shot("zoom")
        check(is_instance_valid(page.article.zoom) and app.manual_back() and page.article.visible,"photo return")
    app.reader.get_node("BookmarkArticle").pressed.emit()
    app.shelf._filter(3)
    check(app.shelf.items.size()==1 and app.shelf.items.has("air/F-20"),"saved entry")
    app.shelf._filter(1)
    app.shelf.query.text="9.12"
    app.shelf.render()
    check(app.shelf.first=="air/MiG-29A","aircraft variant search")
    app.shelf._filter(2)
    check(app.shelf.items.has("wiki/aileron") and not app.shelf.items.has("air/F-20"),"topic filter")
    app.shelf._filter(0)
    page.article.scroll.scroll_vertical=167
    app._wiki_follow("wiki/aileron")
    check(app.manual_back(),"missing article state")
    for _i in 3:await process_frame
    page=app.reader.get_node("AircraftGuide")
    check(page.article.visible and page.article.scroll.scroll_vertical==167,"return lost reading position")
    if page.article.has_node("OpenSection2"):
        page.article.get_node("OpenSection2").pressed.emit()
    else:
        var chapters:=page.article.get_node("ModelChapters") as OptionButton
        for i in chapters.item_count:
            if chapters.get_item_text(i)==page.tabs[2].text:chapters.item_selected.emit(i)
    check(page.current==2 and page.scroll.visible,"engine chapter")
    page.get_node("ReturnArticle").pressed.emit()
    check(page.article.visible,"return from chapter")
    app.shelf.toggle.pressed.emit()
    for _i in 3:await process_frame
    check(app.shelf.compact and app.reader.get_node("AircraftGuide").article.visible,"fold directory")
    app.shelf.toggle.pressed.emit()
    for key in ["air/MiG-29A","air/J-7G","air/J-8I","air/B737-800","air/F-15C","air/A340-313","wiki/engine-F404-GE-100","wiki/sensor-F-15C","wiki/seat-F-15C","wiki/aileron","wiki/gear","wiki/engine-D30KU154-II","load/5","load/21"]:
        if not app.book.rows.has(key):continue
        app._wiki_follow(key)
        await shot(key.replace("/","-"))
        if key in ["wiki/gear","wiki/engine-D30KU154-II"]:
            var photo:=app.reader.find_child("ReferenceView",true,false) as Button
            check(photo!=null,"concept photograph "+key)
            if photo:
                photo.pressed.emit()
                check(app.manual_back() and app.entry==key,"concept photograph return "+key)
        elif key=="wiki/aileron":
            var diagram=app.reader.find_child("DiagramPosition",true,false)
            if diagram:
                diagram.value=.17
                app.reader.find_child("OpenDiagram",true,false).pressed.emit()
                var reader=app.reader.find_child("DiagramReader",true,false)
                check(reader!=null and is_equal_approx(reader.get_node("Diagram/DiagramPosition").value,.17),"figure expansion")
                reader.get_node("Diagram/DiagramPosition").value=.32
                check(app.manual_back() and is_equal_approx(diagram.value,.32),"close figure kept position")
                diagram.value=.17
            app._wiki_follow("wiki/roll")
            check(app.manual_back() and app.entry==key,"knowledge navigation")
            if diagram:
                check(is_equal_approx(app.reader.find_child("DiagramPosition",true,false).value,.17),"diagram position")
        else:
            var node_name:="StoreManual" if key.begins_with("load/") else "WikiPage" if key.begins_with("wiki/") else "AircraftGuide"
            var active=app.reader.get_node_or_null(node_name)
            check(active!=null and active.article!=null and not active.article.visible and active.model_view.visible,"model reader "+key)
            if key=="wiki/engine-F404-GE-100":
                active.audition.pressed.emit()
                if is_instance_valid(active.bench):
                    check(not active.bench.playing,"engine autoplay")
                    active.bench.quick_play.pressed.emit()
                    await shot("engine-listening")
                else:check(false,"engine rig unavailable")
            if key=="load/21":
                active.show_section(active.titles.find("演示"))
                active.panel.get_node("ExhibitOrbit").value=-65.
                await shot("tank-demo")
            active.get_node("ReturnArticle").pressed.emit()
            check(get_nodes_in_group("engine_audition").is_empty(),"audio after opening article")
            await shot(key.replace("/","-")+"-reference")
            if key=="air/B737-800":
                var notes=active.article.notes
                check(notes.items.size()==4 and notes.items[0].title=="737 NG","NG should be footnote 1")
                if notes.items.size()==4:
                    var mark:Button=notes.items[0].button
                    check(mark.size.x>10 and mark.size.y>10 and not mark.tooltip_text.is_empty(),"note target")
                    var old_y:int=active.article.scroll.scroll_vertical
                    # Hit the actual superscript after layout and wrapping.
                    var point:=mark.get_global_rect().get_center()
                    var move:=InputEventMouseMotion.new()
                    move.position=point
                    move.global_position=point
                    root.push_input(move,true)
                    check(root.gui_get_hovered_control()==mark,"superscript blocked at "+str(point))
                    for down in [true,false]:
                        var tap:=InputEventMouseButton.new()
                        tap.button_index=MOUSE_BUTTON_LEFT
                        tap.position=point
                        tap.global_position=point
                        tap.pressed=down
                        root.push_input(tap,true)
                    await shot("737-notes")
                    check(active.article.scroll.scroll_vertical>old_y and "2011" in notes.items[0].body,"missing dated explanation")
                    check(app.manual_back() and active.article.visible and active.article.scroll.scroll_vertical==old_y,"note back")
                    notes.items[3].button.pressed.emit()
                    notes.items[3].back.pressed.emit()
                    check(active.article.scroll.scroll_vertical==old_y,"note cross-link")
                for pair in [["ReferenceCaption",1],["StudyCaption",2],["PeriodPhoto0Caption",3]]:
                    var label:=active.article.sheet.get_node(pair[0]) as Label
                    check(label.text.begins_with(preload("res://handbook_photo.gd").legend(pair[1],"")),"figure number "+pair[0])
            var reader_index:=active.article.index as OptionButton
            reader_index.item_selected.emit(1)
            await shot(key.replace("/","-")+"-detail")
            if key in ["air/F-15C","air/MiG-29A","load/21"]:
                reader_index.item_selected.emit(reader_index.item_count-1)
                await shot(key.replace("/","-")+"-sources")
                reader_index.item_selected.emit(1)
            var photo:=active.article.find_child("StudyView",true,false) as Button
            if photo:
                var offset:int=active.article.scroll.scroll_vertical
                photo.pressed.emit()
                if key=="air/B737-800":
                    var expanded:=active.article.zoom.find_child("FullCaption",true,false) as Label
                    check(expanded.text==active.article.sheet.get_node("StudyCaption").text,"enlarged caption changed")
                check(app.manual_back() and active.article.visible,"detail photo return "+key)
                await process_frame
                check(offset==active.article.scroll.scroll_vertical,"photo lost position "+key)
            check(app.manual_back() and active.model_view.visible,"return to bench "+key)
    app.shelf._filter(4)
    check(app.shelf.first==app.entry,"recent ordering")
    app.shelf.get_node("ManualHome").pressed.emit()
    check(app.entry=="start" and app.config==original,"manual changed flight plan")
    app.free()
    bus.free()
    sim.close()
    print("reader review ",tag," failures ",fail)
    quit(int(fail>0))
