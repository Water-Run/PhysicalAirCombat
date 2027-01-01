# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Audition tab, dashboard and settings in every language at several sizes, with
## the real simulator and mixer. Run with -s and any audio driver.
const C=preload("res://carbon.gd")
const PERF=preload("res://performance.gd")
const WIKI=preload("res://wiki_catalog.gd")
const EQUIPMENT=preload("res://equipment_manual.gd")
const LABELS=preload("res://designations.gd")
var errors:=0
var data_path:=""

func _initialize()->void:
    create_timer(110.).timeout.connect(func():
        push_error("engine_audition_ui watchdog timeout")
        quit(4))
    call_deferred("run")

func check(ok:bool,text:String)->void:
    if not ok:
        errors+=1
        push_error(text)

func new_page(cat:RefCounted,sim:RefCounted,id:String,sz:Vector2,lang:String)->Control:
    LABELS.configure({"language":lang})
    var p:Control=EQUIPMENT.new()
    root.add_child(p)
    p.theme=C.theme()
    p.size=sz
    p.setup(cat,id,sim,false,data_path,.75)
    return p

func fits(line:Control,text:String,tag:String)->void:
    var px:int=line.get_theme_font_size("font_size")
    var need:float=line.get_theme_font("font").get_string_size(C.UI.text(text),HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    var room:float=line.size.x
    if line is Button:
        var box:StyleBox=line.get_theme_stylebox("normal")
        room-=box.get_content_margin(SIDE_LEFT)+box.get_content_margin(SIDE_RIGHT)
        if line.icon!=null:room-=minf(line.icon.get_width(),line.get_theme_constant("icon_max_width"))+line.get_theme_constant("h_separation")
    check(need<=room+1.,"text cut "+tag+" "+C.UI.text(text)+" %.0f in %.0f"%[need,room])

# Icon and caption side by side where both fit, clear of the neighbours.
func button(page:Control,tag:String)->void:
    var a:Button=page.audition
    check(is_instance_valid(a) and a.get_parent()==page.section_body and a.text!="","audition tab missing "+tag)
    var area:=a.get_global_rect()
    if a.text.is_empty():
        check(a.icon_alignment==HORIZONTAL_ALIGNMENT_CENTER and a.theme_type_variation.ends_with("Icon"),"icon not centred "+tag)
    else:fits(a,a.text,"button "+tag)
    for c in page.controls:check(not area.intersects(c.get_global_rect()),"button over a mode tab "+tag)
    var title:Control=page.get_node_or_null("ArticleTitle")
    if title!=null:check(not area.intersects(title.get_global_rect()),"button over the title "+tag)

func dialog(page:Control,tag:String)->void:
    var bench:Control=page.bench
    var sheet:Rect2=bench.sheet.get_global_rect()
    check(page.get_global_rect().encloses(sheet),"sheet outside the page "+tag+str(sheet))
    var blocks:Array[Control]=[bench.play_button,bench.reset_button,bench.close_button,bench.note,bench.sheet.get_node("Title"),bench.sheet.get_node("Path")]
    for key in bench.readings:
        blocks.append(bench.readings[key])
        blocks.append(bench.sheet.get_node("Caption_"+key))
        fits(bench.readings[key],bench.readings[key].text,"reading "+tag)
        fits(bench.sheet.get_node("Caption_"+key),bench.sheet.get_node("Caption_"+key).text,"caption "+tag)
    for i in blocks.size():
        check(sheet.encloses(blocks[i].get_global_rect()),"outside the sheet "+tag+str(blocks[i].name))
        for j in i:check(not blocks[i].get_global_rect().grow(-.5).intersects(blocks[j].get_global_rect().grow(-.5)),
            "overlap "+tag+" "+str(blocks[i].name)+" "+str(blocks[j].name))
    var last:=-1.
    for key in bench.dials:
        var name_:Label=bench.rows.get_node("Dial_"+key)
        var slider:HSlider=bench.dials[key].slider
        var value:Label=bench.dials[key].value
        fits(name_,name_.text,"dial "+tag)
        fits(value,value.text,"value "+tag)
        check(name_.position.x+name_.size.x<=slider.position.x and slider.position.x+slider.size.x<=value.position.x and slider.size.x>=70.,
            "dial columns "+tag+key+str(slider.size))
        check(slider.position.y>=last,"dial rows "+tag+key)
        last=slider.position.y+slider.size.y
    check(bench.note.get_visible_line_count()==bench.note.get_line_count(),"note cut "+tag)
    fits(bench.play_button,"播放","play "+tag)
    fits(bench.play_button,"停止","stop "+tag)
    fits(bench.reset_button,bench.reset_button.text,"reset "+tag)

func silent(tag:String)->void:
    check(get_nodes_in_group("engine_audition").is_empty(),"sound left over "+tag)

func escape()->void:
    var key:=InputEventKey.new()
    key.keycode=KEY_ESCAPE
    key.pressed=true
    root.push_input(key)

func run()->void:
    data_path=ProjectSettings.globalize_path("res://../data")
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data_path):
        push_error("FlightRuntime open failed")
        quit(2)
        return
    PERF.install(data_path)
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data_path+"/fleet.json"))
    var cat:=WIKI.new()
    cat.build(profiles,profiles.keys())
    C.apply_palette(false,0)
    var engines:Array=cat.articles.keys().filter(func(id):return str(cat.articles[id].get("model",""))=="engine")
    check(engines.size()>=18,"engine articles %d"%engines.size())
    for lang in ["zh_CN","zh_TW","en","fr","de","ja","ko","ru","es"]:
        for sz in [Vector2(1600.,836.),Vector2(1280.,656.),Vector2(1024.,656.),Vector2(480.,656.),Vector2(420.,560.)]:
            var id:String="engine-NK12MA" if sz.x==1024. else "engine-RD-33"
            var tag:String=lang+str(sz)
            var page:=new_page(cat,sim,id,sz,lang)
            await process_frame
            button(page,tag)
            page.audition.pressed.emit()
            await process_frame
            if not is_instance_valid(page.bench):
                check(false,"invalid engine data "+tag)
                page.free()
                quit(1)
                return
            check(is_instance_valid(page.bench) and not page.bench.playing and not page.bench.sheet.visible,"audition autoplay "+tag)
            silent("before play "+tag)
            check(page.bench.quick_speed.min_value==page.bench.reply.idle and page.bench.quick_speed.max_value==page.bench.reply.limit and page.bench.reply.limit>page.bench.reply.idle,"speed range "+tag)
            page.bench.quick_play.pressed.emit()
            page.panel.get_node("EngineSettings").pressed.emit()
            check(is_instance_valid(page.bench) and page.bench.playing and get_nodes_in_group("engine_audition").size()==1,"did not start "+tag)
            dialog(page,tag)
            page.bench._advance(1.)
            page.bench.dials.speed.slider.value=100.
            if page.bench.dials.has("reheat"):page.bench.dials.reheat.slider.value=100.
            for i in 40:page.bench._advance(1.)
            dialog(page,tag+" full")
            check(page.bench.meters.n2.size.x>0. and page.bench.quick_readings.thrust.text==page.bench.readings.thrust.text,"stale gauges "+tag)
            page.show_section(0)
            silent("after tab switch "+tag)
            check(page.bench==null,"bench retained after tab switch "+tag)
            page.free()
            silent(tag)

    # Each article runs its own engine, not a neighbour's.
    LABELS.configure({"language":"zh_CN"})
    for id in engines:
        var page:=new_page(cat,sim,id,Vector2(1280.,656.),"zh_CN")
        page.open_bench()
        check(is_instance_valid(page.bench) and profiles[page.bench.reply.own.id].engines[0].id==id.trim_prefix("engine-"),"wrong engine for "+id)
        if is_instance_valid(page.bench):
            for i in 3:page.bench._advance(1.)
            check(float(page.bench.reply.own.motors[0][7])>0.,"no thrust "+id)
        page.free()

    var page:=new_page(cat,sim,"engine-RD-33",Vector2(1280.,656.),"zh_CN")
    page.open_bench()
    var bench:Control=page.bench
    bench.quick_play.pressed.emit()
    var first:Array=bench.reply.own.motors[0]
    check(bench.dials.reheat.slider.editable==false,"reheat before full speed")
    bench.dials.speed.slider.value=bench.dials.speed.slider.max_value
    bench.dials.reheat.slider.value=100.
    for i in 40:bench._advance(1.)
    var full:Array=bench.reply.own.motors[0]
    check(full[3]>.999 and full[2]>.99 and full[7]>first[7]*4.,"dials did not drive the engine "+str(full))
    bench.dials.recovery.slider.value=60.
    bench._advance(1.)
    for i in 6:bench._advance(1.)
    check(bench.reply.own.motors[0][7]<full[7]*.85,"intake pressure")
    bench.dials.speed.slider.value=80.
    check(bench.dials.reheat.slider.value==0. and not bench.dials.reheat.slider.editable,"reheat stayed on")
    bench.restore()
    for key in bench.dials:check(is_equal_approx(bench.dials[key].slider.value,bench.dials[key].initial),"reset "+key)
    bench.toggle()
    var stopped:=Time.get_ticks_msec()
    while get_nodes_in_group("engine_audition").size()>0 and Time.get_ticks_msec()-stopped<1500:await process_frame
    silent("after stop")
    check(not bench.player.playing and not bench.player.active,"player after stop")
    var tick:int=bench.reply.tick
    for i in 5:await process_frame
    check(int(bench.reply.tick)==tick,"engine kept running after stop")
    bench.toggle()
    var began:=Time.get_ticks_msec()
    while Time.get_ticks_msec()-began<700:await process_frame
    check(bench.player.playing and bench.player.delivered>9600 and bench.player.peak>.004,
        "no sound delivered %d %.4f"%[bench.player.delivered,bench.player.peak])
    check(int(bench.reply.tick)>tick,"engine did not resume")
    escape()
    await process_frame
    await process_frame
    check(not is_instance_valid(page.bench),"escape did not close")
    silent("after escape")
    page.open_bench()
    page.panel.get_node("EngineSettings").pressed.emit()
    page.bench.close_button.pressed.emit()
    silent("after close")
    await process_frame
    page.open_bench()
    page.bench.quick_play.pressed.emit()
    await process_frame
    root.remove_child(page)
    silent("after leaving the page")
    await create_timer(.2).timeout
    check(get_nodes_in_group("engine_audition_release").is_empty(),"release did not finish")
    page.free()
    print("Engine audition ",engines.size()," articles, errors ",errors)
    quit(1 if errors else 0)
