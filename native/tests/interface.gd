# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## --qa --offline --interface-qa. Exercise real nodes after both synchronous
## and deferred page construction. All choices stay in the QA profile.
const C=preload("res://carbon.gd")
const N=preload("res://designations.gd")
var qa:Node
var app:Node
var h:Control

func _contrast(a:Color,b:Color)->float:
    var x:=a.srgb_to_linear().get_luminance()+.05
    var y:=b.srgb_to_linear().get_luminance()+.05
    return maxf(x,y)/minf(x,y)

func _button(b:Button)->bool:
    for state in ["normal","hover","pressed","disabled"]:
        var style:=b.get_theme_stylebox(state) as StyleBoxFlat
        if not qa.ensure(style!=null,"missing button style "+b.name):return false
        var ink:=b.get_theme_color("font_color" if state=="normal" else "font_"+state+"_color")
        var ratio:=_contrast(ink,C.PANEL.blend(style.bg_color))
        if not qa.ensure(ratio>=(3. if state=="disabled" else 4.5),"contrast %s %s %.2f"%[b.name,state,ratio]):return false
    return true

func _shot(tag:String,frames:=4)->void:
    await qa.grab(("light-" if C.LIGHT else "dark-")+tag,frames)

func run(workflow:Node)->void:
    qa=workflow
    app=qa.app
    h=app.home
    if qa.mobile:
        app.get_window().content_scale_size=Vector2i(1300,740)
        await app.get_tree().process_frame
    if "--modal-ui-qa" in app.arguments:
        await _modal_route()
        return
    if "--framing-qa" in app.arguments:
        await _framing_route()
        return
    if "--names-qa" in app.arguments:
        await _language_route()
        return
    if "--landing-qa" in app.arguments:
        await _landing_route()
        return
    if "--tank-qa" in app.arguments:
        await _tank_route("--tank-eagle" in app.arguments)
        return
    const PILOT_ROUTES:={"--firebird-ui-qa":"J-10A","--idf-ui-qa":"F-CK-1A","--finback-ui-qa":"J-8I","--pilot-qa":""}
    for item in PILOT_ROUTES:
        if item in app.arguments:
            var pilot:String=PILOT_ROUTES[item]
            if item=="--pilot-qa":
                for arg in app.arguments:
                    if arg.begins_with("--pilot="):pilot=arg.get_slice("=",1)
            await _fighter_route(pilot)
            return
    if "--rules-qa" in app.arguments:
        if await _rules():app._quit(0 if app.error_count==0 else 1)
        return
    if "--equipment-qa" in app.arguments:
        await _equipment_route()
        return
    if "--reader-qa" in app.arguments:
        await _reader_route()
        return
    if "--interface-flight-qa" in app.arguments:
        await _flight_route()
        return
    var source:Dictionary=app.selection.duplicate(true)
    var saved:Dictionary=app.preferences.duplicate(true)
    app.preferences.language="zh_CN"
    for day in [true,false]:
        app.preferences.palette=1 if day else 0
        app.preferences.accent=4 if day else 1
        app._save_settings()
        if not qa.ensure(not app.command_console.visible,"console visible before opening"):return
        h.redraw_page()
        h._navigate(0)
        if not qa.ensure(C.LIGHT==day and C.BLUE==C.ACCENTS[app.preferences.accent],"active color scheme"):return
        if not qa.ensure(_contrast(C.PALE,C.PANEL)>4.5 and _contrast(C.MUTED,C.PANEL)>4.5,"text contrast"):return
        var picker:Button=h.page.get_node("MapPicker")
        if not qa.ensure(picker.icon_alignment==HORIZONTAL_ALIGNMENT_CENTER,"map icon alignment"):return
        if not _button(picker) or not _button(h.primary):return
        await _shot("home",12)
        picker.pressed.emit()
        await _shot("map-picker")
        h.page.get_node("MapPicker").pressed.emit()
        h._navigate(9)
        var trial=h.page.get_node("Sandbox")
        if not _button(trial.panel.get_node("group_0")) or not _button(trial.panel.get_node("group_1")):return
        await _shot("sandbox",7)
        if not qa.ensure(trial.studio.rig.last_pose.gear>.99 and trial.studio.rig.last_pose.legs.min()>.99,"preview gear not deployed"):return
        var mechanism:Array=trial.studio.rig.last_pose.mechanism
        var gear:OptionButton=trial.settings.get_node("TrialGear")
        if not qa.ensure(gear.selected==1 and gear.text=="放下" and trial.conditions().testGear,"gear selector does not match landing preset"):return
        gear.select(0)
        gear.item_selected.emit(0)
        if not qa.ensure(gear.text=="收起" and not trial.conditions().testGear,"gear selector does not match launch config"):return
        if not qa.ensure(trial.studio.rig.last_pose.gear<.01 and trial.studio.rig.last_pose.legs.max()<.01 and trial.studio.rig.last_pose.mechanism!=mechanism,"gear switch left stale legs or doors"):return
        await _shot("sandbox-up")
        var engine:OptionButton=trial.settings.get_node("TrialEngine")
        engine.select(1)
        engine.item_selected.emit(1)
        if not qa.ensure(engine.text=="关闭" and trial.conditions().testCold,"engine selector does not match launch config"):return
        if not qa.ensure(not trial.studio.frame.state.engines[0].run,"engine switch left preview hot"):return
        await _shot("sandbox-cold")
        trial._apply(41)
        await _shot("sandbox-pair",6)
        trial._apply(7)
        h._navigate(4)
        for key in ["air/MiG-29A","wiki/engine-F100-PW-220","wiki/aileron","load/10","map/0"]:
            h._pick_entry(key)
            await _shot(key.replace("/","-"),6)
            if key=="load/10":
                h.reader.get_node("StoreManual").show_section(1)
                await _shot("store-bench",8)
        if not qa.ensure(source==app.selection,"handbook or trial changed plan"):return
        h._navigate(3)
        h._pick_entry("language")
        await _shot("names")
        if not qa.ensure(N.title("MiG-29A")=="米格-29 9.12 支点-A" and N.title("J-10A")=="歼-10A 猛龙","localized names"):return
        h.reader.get_node("DomesticAliases").pressed.emit()
        if not qa.ensure(N.title("J-10A")=="歼-10A 火鸟","NATO selection"):return
        h.reader.get_node("DomesticAliases").pressed.emit()
        h._pick_entry("appearance")
        await _shot("appearance")
        var choice:int=app.preferences.accent
        for index in C.ACCENTS.size():
            h.reader.find_child("Accent_"+str(index),true,false).pressed.emit()
            if not qa.ensure(C.BLUE==C.ACCENTS[index] and C.LIGHT==day,"accent selection lost"):return
            if not _button(h.primary) or not _button(h.shelf.items["appearance"]):return
            if not qa.ensure(_contrast(C.PALE,C.PANEL)>4.5 and _contrast(C.PALE,C.TINT)>4.5,"accent text contrast "+str(index)):return
        h.reader.find_child("Accent_"+str(choice),true,false).pressed.emit()
        for key in ["view","media","physics","agent"]:
            h._pick_entry(key)
            await _shot("settings-"+key)
        for page in [1,2,6,5]:
            h._navigate(page)
            await _shot(["","network","hangar","","","missions","loadout"][page],6)
        h._navigate(0)
        app._configure_inputs()
        await _shot("bindings")
        app.binding_sheet._finish()
        await app.get_tree().process_frame
        app._open_agent()
        await _shot("agent")
        app.close_agent_panel()
        app.command_console.show_console()
        app.command_console.command.text="Find-Manual -Query 机型"
        await _shot("console")
        app.command_console.hide_console()
        app._confirm_exit()
        await _shot("exit")
        app._cancel_exit()
        if not qa.ensure(source==app.selection,"menu walkthrough changed plan"):return
    if not await _rules():return
    app.preferences.merge(saved,true)
    app._save_settings()
    print("INTERFACE COMPLETE  errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

## Every dividing line shows, whatever the size of the window makes of a unit.
func _rules()->bool:
    const COUNT:=48
    var window:Window=app.get_window()
    var before:=window.size
    var sheet:=ColorRect.new()
    sheet.color=Color.BLACK
    app.layer.add_child(sheet)
    sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    for i in COUNT:
        C.divider(sheet,20.,10.+13.*i,40.,1.,Color.WHITE)
        C.divider(sheet,80.+13.*i,10.,1.,40.,Color.WHITE)
    var good:=true
    for wide in [1120,1280,1366,1440,1536,1600,1920]:
        window.size=Vector2i(wide,roundi(wide*9./16.))
        for i in 4:await RenderingServer.frame_post_draw
        var image:Image=app.get_viewport().get_texture().get_image()
        var unit:float=app.get_viewport().get_final_transform().get_scale().y
        var rows:=0
        var columns:=0
        for y in range(1,image.get_height()):
            if image.get_pixel(roundi(40.*unit),y).r>.5 and image.get_pixel(roundi(40.*unit),y-1).r<=.5:rows+=1
        for x in range(roundi(70.*unit),image.get_width()):
            if image.get_pixel(x,roundi(30.*unit)).r>.5 and image.get_pixel(x-1,roundi(30.*unit)).r<=.5:columns+=1
        print("RULES ",image.get_size()," scale %.3f"%unit,"  rows ",rows," columns ",columns," of ",COUNT)
        good=good and rows==COUNT and columns==COUNT
    window.size=before
    sheet.queue_free()
    return qa.ensure(good,"dividing lines vanish")

func _flight_route()->void:
    await app.get_tree().process_frame
    app.preferences.language="zh_CN"
    app.preferences.palette=1
    app.preferences.accent=3
    app._save_settings()
    h._select_model("MiG-29A")
    app.selection.scenario=4
    h.primary.pressed.emit()
    for i in 4000:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await app.get_tree().process_frame
    if not qa.ensure(app.mode==app.State.LOCAL and not is_instance_valid(app.cover),"mission failed to open"):return
    app._command("camera",2.)
    app._command("view_strip")
    app._command("toggle_labels")
    app._command("panel")
    await _shot("flight",20)
    for entry in app.hud.aids.last_positions.values():
        if entry[1]!=app.hud.aids.cycle:continue
        for rect in app.hud.aids.occupied:
            if rect.position!=entry[0]:continue
            for node in app.hud.above.get_children():
                if node is Control and node.visible and not qa.ensure(not node.get_global_rect().intersects(rect),"flight marker behind controls"):return
    app.hud.set_panel(false)
    app._command("view_list",1.)
    await _shot("observer")
    app.flight.observer.close_list()
    app._command("map")
    await _shot("chart")
    app._command("map")
    app._command("pause")
    var tick:int=app.frame.tick
    var plate=app.hud.pause_sheet
    for n in 6:
        plate._change(n)
        await _shot("pause-"+str(n),7)
    plate._quick()
    await _shot("pause-quick")
    plate._quick()
    app._guide()
    await _shot("control-guide")
    app._guide()
    app._open_agent()
    await _shot("pause-agent")
    app.close_agent_panel()
    app._open_llm_modal()
    await _shot("pause-llm")
    app._close_llm_modal()
    app._command("replay")
    if not qa.ensure(app.mode==app.State.REPLAY,"could not open replay"):return
    app.playback.playing=false
    app.playback.seek(app.playback.ticks.size()-1)
    await _shot("replay",8)
    if not qa.ensure(app.playback.frame.tick==tick and app.frame.tick==tick,"replay changed source tick"):return
    app._end_replay()
    print("FLIGHT INTERFACE COMPLETE  errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _reader_route()->void:
    app.preferences.language="zh_CN"
    app.preferences.palette=1
    app.preferences.accent=0
    app._save_settings()
    await app.get_tree().process_frame
    var plan:Dictionary=app.selection.duplicate(true)
    h._navigate(4)
    await _shot("manual-home",5)
    if not qa.ensure(h.book.file.is_empty(),"QA book should stay private"):return
    h.reader.get_node("HandbookHome").find_child("PlannedAircraft",true,false).pressed.emit()
    if not qa.ensure(h.entry=="air/"+app.selection.aircraft,"plan link"):return
    var profile=h.reader.get_node("AircraftGuide")
    var card=profile.get_node("ResetView")
    if not _button(card) or not qa.ensure(card.size.x>=96.,"clipped reset"):return
    profile.get_node("ExpandModel").pressed.emit()
    profile.get_node("ZoomIn").pressed.emit()
    if not qa.ensure(profile.scale_view<1. and not profile.scroll.visible,"expand and zoom"):return
    await _shot("manual-expand")
    if not qa.ensure(h.manual_back() and profile.scroll.visible,"restore model split"):return
    if profile.has_node("ViewPreset2"):
        profile.get_node("ViewPreset2").pressed.emit()
        if not qa.ensure(profile.tilt>1.56,"plan view"):return
    profile.get_node("ResetView").pressed.emit()
    h.reader.get_node("BookmarkArticle").pressed.emit()
    h.shelf.get_node("Filter3").pressed.emit()
    if not qa.ensure(h.shelf.items.size()==1 and h.shelf.items.has(h.entry),"favourites selection"):return
    h.shelf.get_node("Filter1").pressed.emit()
    if not qa.ensure(h.shelf.items.has("air/MiG-29A") and not h.shelf.items.has("wiki/aileron"),"model filter"):return
    h.shelf.get_node("Search").text="支点"
    h.shelf.render()
    if not qa.ensure(h.shelf.first=="air/MiG-29A","Chinese alias search"):return
    h._pick_entry(h.shelf.first)
    profile=h.reader.get_node("AircraftGuide")
    var lab:int=profile.titles.find("试算")
    profile.show_section(lab)
    profile.lab_sliders.altitude.value=5000.
    profile.lab_sliders.load.value=2.5
    var pose:Transform3D=profile.camera.transform
    await _shot("manual-lab")
    h.shelf.toggle.pressed.emit()
    profile=h.reader.get_node("AircraftGuide")
    if not qa.ensure(profile.current==lab and profile.lab_values.load==2.5 and profile.lab_values.altitude==5000.,"lost experiment when collapsing index"):return
    h.shelf.toggle.pressed.emit()
    profile=h.reader.get_node("AircraftGuide")
    if not qa.ensure(profile.camera.transform.is_equal_approx(pose),"camera changed after resize"):return
    profile.show_section(profile.titles.find("挂载"))
    var items=profile.sections[profile.current][1]
    if not qa.ensure(not items.is_empty(),"missing compatible stores"):return
    var target:String=items[0][3]
    profile.follow.emit(target)
    var exhibit=h.reader.get_node("StoreManual")
    exhibit.show_section(exhibit.titles.find("适用机型"))
    if not qa.ensure(exhibit.sections[exhibit.current][1].any(func(row):return row[3]=="air/MiG-29A"),"reverse store link"):return
    await _shot("manual-fit")
    h.reader.get_node("StoreManual/ArticleBack").pressed.emit()
    profile=h.reader.get_node("AircraftGuide")
    if not qa.ensure(profile.titles[profile.current]=="挂载","return lost current tab"):return
    profile.get_node("ExpandSpecs").pressed.emit()
    if not qa.ensure(not profile.model_view.visible and profile.scroll.visible,"reading expansion"):return
    await _shot("manual-read")
    h.manual_back()
    h.shelf.get_node("Filter2").pressed.emit()
    if not qa.ensure(h.shelf.items.has("wiki/aileron") and not h.shelf.items.has("air/MiG-29A"),"concept filter"):return
    h._pick_entry("wiki/spoileron")
    var diagram=h.reader.get_node("WikiPage")
    diagram.find_child("Sweep",true,false).pressed.emit()
    diagram.find_child("DiagramPosition",true,false).value=.32
    h._wiki_follow("wiki/aileron")
    h.manual_back()
    if not qa.ensure(h.reader.find_child("Diagram",true,false).swept and is_equal_approx(h.reader.find_child("DiagramPosition",true,false).value,.32),"lost diagram state"):return
    h.shelf.get_node("Filter4").pressed.emit()
    if not qa.ensure(h.shelf.first=="wiki/spoileron","recent ordering"):return
    await _shot("manual-recent")
    h.shelf.get_node("ManualHome").pressed.emit()
    h._pick_entry("key/辅助与系统")
    await _shot("manual-keys")
    if not qa.ensure(h.reader.get_node("HandbookKeys").heights.size()>5,"missing current assignments"):return
    h._pick_entry("map/9")
    var field=h.reader.get_node("AirfieldGuide")
    field._display(2)
    if not qa.ensure(not h.reader.get_node("BookmarkArticle").visible and h.manual_back() and field.readout.visible,"full map did not consume Esc"):return
    h._pick_entry("air/F-15C")
    await _shot("manual-air",6)
    if not qa.ensure(app.selection==plan,"manual changed flight plan"):return
    print("HANDBOOK COMPLETE  errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _equipment_route()->void:
    const CATALOG=preload("res://wiki_catalog.gd")
    const ENGINE=preload("res://engine_exhibit.gd")
    const ARCHIVE=preload("res://wiki_history.gd")
    const EQUIPMENT=preload("res://equipment_manual.gd")
    var profiles:=CATALOG.new()
    var samples:=[]
    var plan:Dictionary=app.selection.duplicate(true)
    for key in h.charts:
        if key=="strait" or not h.charts[key].has("engines"):continue
        samples.append(key)
    # A non-installed candidate must never appear in the playable roster.
    profiles.build(h.charts,samples)
    if not qa.ensure(profiles.articles.has("engine-F404-GE-100"),"missing baseline profile"):return
    var fallback:=0
    for id in profiles.articles:
        var row:Dictionary=profiles.articles[id]
        if id.begins_with("engine-") and not row.has("model"):fallback+=1
    if not qa.ensure(fallback>0,"missing unmodelled profile guard"):return
    var overlay:=Control.new()
    C.full(app.layer,overlay)
    for key in ENGINE.FORMS:
        var id:="engine-"+str(key)
        if not qa.ensure(ARCHIVE.EQUIPMENT.has(id),"missing source "+id):return
        if not profiles.articles.has(id):
            # Standalone geometry test before an airframe is installed.
            var jet:=ENGINE.new()
            jet.build(key)
            var valid:=jet.parts>100 and jet.bounds.size.z>jet.length_m*.98
            jet.free()
            if not qa.ensure(valid,"unregistered engine failed "+id):return
            print("Shape only ",key)
            continue
        var article:=EQUIPMENT.new()
        C.full(overlay,article)
        article.setup(profiles,id,h.runtime,false)
        if not qa.ensure(article.specimen.parts>100 and article.specimen.bounds.size.z>article.specimen.length_m*.98,"bad engine extent "+id):return
        if not qa.ensure(article.sections[0][1].size()==6 and article.history.size()>=2,"absent equipment data "+id):return
        await _shot("test-engine-"+key,4)
        article.show_section(article.titles.find("转子"))
        article.panel.get_node("EngineView1").pressed.emit()
        article.rotor_control.value=75.
        if not qa.ensure(is_equal_approx(article.rotor.rotation.z,deg_to_rad(75.)) and not article.specimen.cover.visible,"rotor phase or cover "+id):return
        article.turn_btn.pressed.emit()
        article._process(.1)
        if not qa.ensure(article.rotor_angle>75.,"rotor not moving "+id):return
        await _shot("test-engine-core-"+key,4)
        print("Engine verified ",key," pieces ",article.specimen.parts," extent ",article.specimen.bounds.size)
        overlay.remove_child(article)
        article.queue_free()
        await app.get_tree().process_frame
    if not qa.ensure(app.selection==plan,"engine inspection changed the plan"):return
    print("EQUIPMENT COMPLETE  ",ENGINE.FORMS.size()," shapes, ",fallback," text fallbacks, errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _select(field:OptionButton,key:Variant)->bool:
    for i in field.item_count:
        if field.get_item_metadata(i)==key:
            field.select(i)
            field.item_selected.emit(i)
            return true
    return qa.ensure(false,"choice missing "+str(key)+" in "+field.name)

func _fighter_route(ID:String)->void:
    var idf:=ID=="F-CK-1A"
    var finback:=ID=="J-8I"
    var firebird:=ID=="J-10A"
    var mirage:=ID=="Mirage-2000-5"
    var prefix:=str({"F-CK-1A":"idf","J-10A":"j10","J-8I":"j8"}.get(ID,ID))+"-"
    const VIEW=preload("res://inspection.gd")
    app.preferences.language="zh_CN"
    app.preferences.palette=1
    app.preferences.accent=0
    app.preferences.stats_mode=0
    app.preferences.mirror=true
    app._save_settings()
    await app.get_tree().process_frame
    h.redraw_page()
    if not qa.ensure(ID in h.aircraft_options and ID in h.catalog,ID+" player/exterior not installed"):return
    var pilot:OptionButton=h.page.get_node("PilotAircraft")
    if not _select(pilot,ID):return
    if not qa.ensure(h.model==ID and app.selection.aircraft==ID and h.page.get_node("PilotAircraft").text==("歼-10A 猛龙" if firebird else N.title(ID)),"pilot/model title mismatch"):return
    var current:Button=h.page.find_child(ID,true,false)
    if not qa.ensure(current!=null and current.tooltip_text==N.full_name(ID)+"    右键管理机型",ID+" aircraft tooltip or management action missing"):return
    if ID in ["H-6N","B737-800","B-52H"] and not qa.ensure(h.page.has_node("NavigationFit") and app.selection.loadout==3,"navigation-only plan"):return
    await _shot(prefix+"home",15)
    var eye:Camera3D=app.flight.camera
    var craft:Node3D=app.flight.ownship
    var visible_zone:Rect2=app.flight.camera.preview_area.grow(2.)
    var projected:=Rect2(eye.unproject_position(craft.global_position),Vector2.ZERO)
    for point in app.flight.ownship.framing_points:
        projected=projected.expand(eye.unproject_position(craft.to_global(point)))
    print("Preview area ",visible_zone," subject ",projected)
    if not qa.ensure(visible_zone.encloses(projected),"cropped home preview"):return
    h._navigate(2)
    var catalog_item:Button=h.page.find_child("Catalogue_"+ID,true,false)
    if not qa.ensure(catalog_item!=null and catalog_item.text==N.title(ID),"hangar id"):return
    catalog_item.pressed.emit()
    if not qa.ensure(h.primary.text=="选择这架飞机" and app.bay.rig.id==ID and app.bay.rig.flight_deck!=null,"hangar cockpit missing"):return
    await _shot(prefix+"hangar",6)
    h._navigate(6)
    if not qa.ensure(h.page.get_node("LoadoutAircraft").text==N.short_name(ID),"loadout short name"):return
    var fit:Dictionary=h._stores_for(app.selection)
    # The numbering belongs to the stored flight plan. Inboard pylons
    # and tip rails are not necessarily numbered in span order.
    var pairs:Array=range(0,fit.options.size(),2)
    if ID in ["F-20","J-7G"]:pairs=[0,4,2]
    if ID=="F-15C":pairs=[0,2,6,4]
    if mirage:pairs=[2,4,0]
    if ID=="Su-15TM":pairs=[4,0,2]
    var last_y:=-INF
    for k in pairs:
        var field:=h.page.get_node_or_null("station_"+str(k)) as OptionButton
        if fit.options[k].size()<=1:continue
        if not qa.ensure(field!=null and field.get_item_metadata(field.selected)==fit.stations[k],"station display "+str(k)):return
        if not qa.ensure(field.position.y>last_y,ID+" incorrect position of station "+str(k)):return
        last_y=field.position.y
    if ID=="Lightning-F6":
        var display:=N.STORES.find("Red Top")
        if not qa.ensure(display>0 and fit.stations==[display,display,0,0,0,0],"Lightning cheek displays"):return
    if ID=="Su-15TM":
        var inboard:=N.STORES.find("R-60M")
        if not qa.ensure(inboard>0 and fit.stations==[inboard,inboard,0,0,0,0],"Su-15TM inboard pair"):return
        if not _select(h.page.get_node("station_2"),9):return
        if not qa.ensure(app.selection.stations==[inboard,inboard,9,9,0,0],"Su-15TM training stations"):return
        if not _select(h.page.get_node("station_2"),0):return
    if mirage:
        if not qa.ensure(fit.stations==[40,40,35,35,35,35],"MICA front and rear presets"):return
        if not _select(h.page.get_node("station_2"),0):return
        if not qa.ensure(app.selection.stations==[40,40,0,0,35,35],"removing forward pair changed aft racks"):return
        if not _select(h.page.get_node("station_2"),35):return
    if idf:
        if not qa.ensure(fit.stations==[0,0,0,0,29,29,30,30],"IDF preset"):return
        if not _select(h.page.get_node("station_6"),0):return
        if not qa.ensure(app.selection.stations[7]==30 and not h.page.get_node("station_7").disabled,"rear tandem changed by left/right lock"):return
        if not _select(h.page.get_node("station_7"),0):return
        if not _select(h.page.get_node("station_6"),30):return
        if not qa.ensure(app.selection.stations[7]==0,"implicit tandem mirroring"):return
        if not _select(h.page.get_node("station_7"),30):return
        if not _select(h.page.get_node("station_2"),31):return
        if not qa.ensure(app.selection.stations[3]==31,"lost wing mirroring"):return
        h.page.get_node("TankTab").pressed.emit()
        if not _select(h.page.get_node("WingTank0"),28):return
        h.page.get_node("ExternalFuelValue").value=75.
        fit=h._stores_for(app.selection)
        if not qa.ensure(fit.stations==[28,28,31,31,29,29,30,30] and fit.externalFuel==.75,"IDF wing tanks"):return
        await _shot(prefix+"tanks",7)
        h.page.get_node("StationTab").pressed.emit()
    elif ID=="J-12":
        if not qa.ensure(fit.stations==[12,12,0,0,0,0] and fit.options[0].has(23) and fit.options[1].has(23),
                "J-12 pair and wing tank alternatives "+str(fit)):return
        for k in range(2,fit.options.size()):
            if not qa.ensure(fit.options[k].size()==1,"J-12 extra rack"):return
    elif finback:
        if not qa.ensure(fit.stations==[43,43,43,43,0,0],"J-8I default rails"):return
        h.page.get_node("TankTab").pressed.emit()
        if not _select(h.page.get_node("CenterTank"),27):return
        h.page.get_node("ExternalFuelValue").value=75.
        fit=h._stores_for(app.selection)
        if not qa.ensure(fit.centerTank==27 and fit.externalFuel==.75,"J-8I centre tank"):return
        await _shot(prefix+"tanks",7)
        h.page.get_node("StationTab").pressed.emit()
    await _shot(prefix+"loadout")
    var snapshot:Dictionary=app.selection.duplicate(true)
    h._navigate(9)
    var trial=h.page.get_node("Sandbox")
    if not _select(trial.settings.get_node("TrialAircraft"),ID):return
    if not qa.ensure(trial.studio.rig.id==ID and trial.studio.frame.own.gear>.99,ID+" trial gear"):return
    await _shot(prefix+"trial",7)
    h._navigate(4)
    var aliases:Array=[ID]
    if idf:aliases=["IDF","FCK1A","经国号","經國號","Ching-kuo"]
    if firebird:aliases=["歼十","猛龙","火鸟","Firebird","J10A","殲-10A"]
    if finback:aliases=["J8I","歼-8I","Finback"]
    if ID=="Su-15TM":aliases=["Su15TM","苏-15TM","红16","Flagon-F","Су-15ТМ"]
    if mirage:aliases=["Mirage-2000-5","2046","2000-5EI","幻象"]
    if ID=="H-6N":aliases=["H-6N","轰六","55334"]
    for word in aliases:
        h.shelf.query.text=word
        h.shelf.render()
        if not qa.ensure(h.shelf.first=="air/"+ID,"airframe search "+word+" -> "+h.shelf.first):return
    h.shelf.query.clear()
    h.shelf.render()
    h._pick_entry("air/"+ID)
    var guide=h.reader.get_node("AircraftGuide")
    var expected:=[2,4] if ID=="J-12" else [2,3] if ID=="B737-800" else [2,3,4]
    if ID=="B737-800" and not qa.ensure(not guide.links.has(4) and guide.links.get(3)=="weatherRadar","fixed seats and weather radar"):return
    if not qa.ensure(guide.stage.rig.id==ID and guide.links.has(3)==(ID!="J-12") and
        expected.all(func(k):return guide.links.has(k)),ID+" equipment links"):return
    await _shot(prefix+"guide",9)
    for index in expected:
        var target:String=guide.links[index]
        guide.show_section(index)
        guide.follow.emit("wiki/"+target)
        var article=h.reader.get_node("WikiPage")
        if target in ["weatherRadar","radar"]:
            if not qa.ensure(article!=null and h.wiki.articles.has(target),"weather radar article"):return
        elif not qa.ensure(article.get("specimen")!=null and article.specimen.parts>0,"missing "+ID+" device "+target):return
        await _shot(prefix+target)
        article.follow.emit("back")
        guide=h.reader.get_node("AircraftGuide")
        if not qa.ensure(guide.current==index,ID+" article lost its source tab"):return
    if firebird:
        h._pick_entry("wiki/canard")
        await _shot(prefix+"canard")
    h._navigate(0)
    if not qa.ensure(snapshot==app.selection,ID+" guide or trial changed plan"):return
    app.selection.scenario=0
    app.selection.weather=0
    app.selection.hour=10.
    h.primary.pressed.emit()
    for i in 3800:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await app.get_tree().process_frame
    if not qa.ensure(app.mode==app.State.LOCAL and app.frame.own.id==ID and app.frame.hz==540,ID+" flight unavailable"):return
    var deck=app.flight.ownship.flight_deck
    if not qa.ensure(deck!=null,"missing cockpit"):return
    if mirage:
        if not qa.ensure(deck.mirage_panel and deck.displays.size()==4 and deck.needles.size()==10 and
            deck.luminous!=null and deck.luminous.visible,"2000-5 optical and instrument bindings"):return
    if ID=="H-6N":
        if not qa.ensure(deck.badger_panel and deck.metric and deck.displays.size()==12 and deck.needles.size()==8 and deck.leg_lamps.size()==3,"two flight stations"):return
        if not qa.ensure(app.frame.state.crew.size()==4 and app.frame.own.motors.size()==2,"Badger crew and engine channels"):return
    elif ID=="B-52H":
        if not qa.ensure(deck.strato_panel and deck.collimator==null and deck.displays.size()==12 and
                deck.needles.size()==53 and deck.strato_lamps.size()==18 and app.frame.own.escape.available and
                app.frame.state.crew.size()==5 and
                app.frame.state.engines.size()==8,"five seats, eight engines and the captain hatch"):return
    elif ID=="B737-800":
        if not qa.ensure(deck.transport_panel and deck.collimator==null and deck.displays.size()==10 and
                deck.needles.size()==5 and not app.frame.own.escape.available and app.frame.state.crew.size()==2,
                "737 NG flight deck"):return
    elif ID=="J-12":
        if not qa.ensure(deck.nanchang_panel and deck.metric and deck.instrument.chinese and
            deck.displays.size()==2 and deck.needles.size()==14 and deck.nanchang_lamps.size()==11 and deck.collimator!=null,
            "J-12 panel, reflector and flight gauges"):return
    elif idf:
        if not qa.ensure(deck.chingkuo_panel and deck.displays.size()==4 and deck.needles.size()>=12,"IDF pilot panel"):return
    elif ID=="Su-15TM":
        if not qa.ensure(deck.flagon_panel and deck.metric and deck.instrument.russian and deck.needles.size()>=24 and
            deck.displays.size()==3 and deck.warning_strip.size()==26,"Su-15TM metric panel, tube and warnings"):return
        if not qa.ensure(app.frame.own.flapJets.size()==2 and app.frame.state.rounds==0,"Su-15TM engine and equipment"):return
    elif finback:
        if not qa.ensure(deck.finback_panel and deck.metric and deck.instrument.chinese and deck.needles.size()>=12,ID+" metric pilot panel"):return
        if not qa.ensure(app.frame.own.centerTank==27 and app.frame.own.externalFuelKg>0.,ID+" in-flight tank missing"):return
    elif firebird:
        if not qa.ensure(deck.foreplane_panel and deck.metric and deck.instrument.chinese,ID+" pilot panel"):return
    if not qa.ensure(not deck.needles.is_empty() or not deck.displays.is_empty(),ID+" panel instruments"):return
    if not qa.ensure(app.frame.own.motors.size()==app.home.charts[ID].engine_count,ID+" engine count"):return
    app._command("camera",0.)
    if mirage:
        var mounts:=0
        for node in deck.asset.find_children("*","Node3D",true,false):
            if node.get_meta("label","")=="mirror support":mounts+=1
        if not qa.ensure(mounts==2,"canopy mirrors unseated"):return
    await _shot(prefix+"cockpit",16)
    if ID=="B737-800" and "--ng-qa" in app.arguments:
        var hud=app.hud
        var previous:bool=hud.clean
        hud.set_aids(true)
        hud.set_panel(true)
        var starting_angle:=float(app.frame.own.tailIncidence)
        await _shot(prefix+"ng-controls",8)
        if not qa.ensure(hud.panel.has_node("Wiper0") and hud.panel.has_node("StabilizerAngle"),"NG control layout"):return
        if not qa.ensure(int(app.frame.state.windscreen.wipers)==0,"dry start must park"):return
        for setting in [1,2,0]:
            var control:Button=hud.panel.get_node("Wiper"+str(setting))
            control.pressed.emit()
            await _shot(prefix+"wipe"+str(setting),10)
            if not qa.ensure(int(app.frame.state.windscreen.wipers)==setting and control.get_meta("phase",-1)==1,"wiper selection "+str(setting)):return
        hud.buttons.trim_up.pressed.emit()
        await _shot(prefix+"stab",16)
        if not qa.ensure(float(app.frame.own.tailIncidence)<starting_angle-.00001,"stabilizer drive"):return
        hud.buttons.reset_pitch.pressed.emit()
        hud.set_panel(false)
        hud.set_aids(not previous)
    var mirrors=app.flight.mirrors
    if ID in ["B737-800","H-6N","B-52H"]:
        var crew:Array=app.frame.state.crew
        var observer=app.flight.observer
        if not qa.ensure(observer.seats(app.frame).size()==crew.size() and crew.size()>1,"co-pilot list"):return
        if not qa.ensure(mirrors.panels.is_empty(),"unfitted mirror"):return
        var slot:=int(app.frame.slot)
        for step in range(1,crew.size()+1):
            app.driver.button("view_next_0")
            var selected:=step%crew.size()
            var xyz:Array=crew[selected].eye
            var expected_eye:=Vector3(xyz[0],xyz[1],xyz[2])
            if not qa.ensure(observer.station==selected and observer.current=="own" and
                    slot==app.frame.slot and app.flight.camera.view==0 and
                    (app.flight.camera.crew_offset+app.flight.ownship.eye).distance_to(expected_eye)<.0001,
                    "seat shift "+str(selected)):return
            var expected_heading:=PI if ID=="B-52H" and selected==4 else 0.
            if not qa.ensure(is_equal_approx(app.flight.camera.crew_yaw,expected_heading),"crew seat facing"):return
            if selected>0:await _shot(prefix+"crew-"+str(selected),8)
        app.driver.button("view_prev_0")
        if not qa.ensure(observer.station==crew.size()-1,"previous seat"):return
        app.driver.button("view_last_0")
        if not qa.ensure(observer.station==0,"last seat"):return
        app.driver.button("view_list_0")
        if not qa.ensure(is_instance_valid(observer.menu),"no crew selection list"):return
        await _shot(prefix+"crew-list",4)
        observer.close_list()
        var command:Dictionary=await app.dsh.commands.line("Set-CameraView -Seat 2")
        if not qa.ensure(command.ok and observer.station==1,"seat console "+str(command)):return
        var wrong:Dictionary=await app.dsh.commands.line("Set-CameraView -Seat 99")
        if not qa.ensure(not wrong.ok and observer.station==1,"invalid crew switch"):return
        app._command("camera",0.)
        if not qa.ensure(observer.station==0 and app.flight.camera.crew_offset.is_zero_approx(),"primary seat"):return
    elif ID!="J-12":
        var mirror_count:=1 if ID=="Su-15TM" else 2
        if not qa.ensure(mirrors.panels.size()==mirror_count and not mirrors.folded,"default mirrors "+ID):return
        var mirror:Dictionary=mirrors.panels[0]
        var x0:Transform3D=mirror.carrier.transform
        app.driver.button("mirrors")
        for _i in 90:
            await app.get_tree().process_frame
            if mirrors.travel>=1.:break
        if not qa.ensure(mirrors.folded and mirrors.travel>=.99 and mirror.mirror.is_visible_in_tree() and
                x0.basis.z.dot(mirror.carrier.transform.basis.z)<0.,"mirror housing did not fold"):return
        await _shot(prefix+"mirrors-folded",4)
        app.driver.button("reset_mirror")
        for _i in 90:
            await app.get_tree().process_frame
            if mirrors.travel<=.0:break
        if not qa.ensure(not mirrors.folded and x0.is_equal_approx(mirror.carrier.transform),"mirror deployment"):return
    app._command("camera",2.)
    await _shot(prefix+"airborne",14)
    app._command("pause")
    var tick:int=app.frame.tick
    var pause=app.hud.pause_sheet
    pause._change(1)
    if mirage:
        if not qa.ensure(not pause.part_numbers.has(9) and not pause.part_numbers.has(10),"phantom stabilators on delta"):return
        for k in [3,4,5,6]:
            if not qa.ensure(pause.part_numbers.has(k),"missing elevon carrier"):return
        pause._select_part(4)
    for index in ([] if mirage else [9,10]):
        pause._select_part(index)
        if not qa.ensure(pause.part_numbers.has(index) and VIEW.label(index,ID).ends_with("鸭翼" if firebird else "平尾"),"pitch surface in inspection"):return
    await _shot(prefix+"controls",8)
    app._command("replay")
    if not qa.ensure(app.mode==app.State.REPLAY,ID+" replay"):return
    app.playback.playing=false
    app.playback.seek(app.playback.ticks.size()-1)
    if not qa.ensure(app.playback.frame.own.id==ID and app.playback.frame.tick==tick,ID+" replay state"):return
    await _shot(prefix+"replay")
    app._end_replay()
    print(prefix.trim_suffix("-").to_upper()," UI COMPLETE  ",ID," ",tick," ticks, errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _compare_tanks(rig:Node,own:Dictionary,count:int,section:bool)->bool:
    var seen:=[]
    for action in rig.actuators:
        if action.label!="store" or not action.node.visible or action.node.get_child_count()==0:continue
        var slot:int=action.slot
        var item:Node3D=action.node.get_child(0)
        var id:=str(item.get_meta("type","")).trim_prefix("store-").to_int()
        if id not in N.TANK_TYPES:continue
        if not qa.ensure(slot<own.mounts.size() and slot not in seen,"duplicate tank slot "+str(slot)):return false
        var mount:Array=own.mounts[slot]
        if not qa.ensure(id==int(mount[0]) and mount[1]<2 and mount.size()>=12 and mount[9]>0.,"tank id or telemetry mismatch "+str(slot)):return false
        if section:
            var core=item.get_node_or_null("FunctionalGroups")
            # In flight the model shows the frame before this packet, which is
            # some 0.01 kg of fuel.
            if not qa.ensure(core!=null and core.visible and absf(core.fuel_fill-float(mount[8])/float(mount[9]))<1e-4,
                    "tank gauge mismatch at slot %d (expected %.5f, got %.5f)"%[slot,mount[8]/mount[9],core.fuel_fill if core!=null else -1.]):return false
            if not qa.ensure(core.transferring==(mount[10]>0.) and core.leaking==(mount[11]>0.),"tank flow mismatch"):return false
        seen.append(slot)
    return qa.ensure(seen.size()==count,"physical tank mesh count %s should be %d"%[seen,count])

func _tank_route(eagle:bool)->void:
    const FIT=preload("res://loadout.gd")
    var id:="F-15C" if eagle else "J-10A"
    var prefix:="tank-"+id+"-"
    app.preferences.merge({"language":"zh_CN","palette":0 if eagle else 1,"accent":4 if eagle else 0,
        "stats_mode":1,"backdrop":3,"mirror":true},true)
    app._save_settings()
    await app.get_tree().process_frame
    app.selection.merge({"scenario":4,"weather":0,"fuel":.5,"loadout":3,"hour":10.},true)
    h._navigate(6)
    var cases:=[["J-7G",21,22],["MiG-29A",18,0],["F-20",19,19],["F-15C",17,17],["J-10A",24,25]]
    if eagle:cases.reverse()
    for row in cases:
        if not _select(h.page.get_node("LoadoutAircraft"),row[0]):return
        if not qa.ensure(FIT.KEYS.all(func(k):return not app.selection.has(k)),"old loadout followed selection"):return
        if not qa.ensure(h.page.has_node("TankTab"),"no tank compatibility "+row[0]):return
        if h.tank_page:h.page.get_node("StationTab").pressed.emit()
        if row[0]=="J-10A":
            if not _select(h.page.get_node("station_2"),26) or not _select(h.page.get_node("station_4"),14):return
        elif row[0]=="F-15C":
            for k in [0,2,4,6]:
                if not _select(h.page.get_node("station_"+str(k)),16):return
        h.page.get_node("TankTab").pressed.emit()
        if not _select(h.page.get_node("CenterTank"),row[1]):return
        if row[2]!=0:
            if not _select(h.page.get_node("WingTank0"),row[2]):return
            var right:OptionButton=h.page.get_node("WingTank1")
            if not qa.ensure(right.disabled and right.get_item_metadata(right.selected)==row[2],"mirror choice"):return
        h.page.get_node("ExternalFuelValue").value=75.
        var fit:Dictionary=h._stores_for(app.selection)
        var summary:=FIT.summary(fit)
        if not qa.ensure(h.external_percent.value==75. and h.load_total.text=="%.1f kg"%summary.total,"fuel selector mismatch"):return
        if not qa.ensure(app.bay.frame.own.id==row[0] and int(app.bay.frame.own.centerTank)==row[1],"bay type or centre mismatch"):return
        await _shot("tank-config-"+row[0],6)
        var footer:Label=h.page.get_node("StoresSummary")
        for line in footer.text.split("\n"):
            var measured:=C.font(2).get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,footer.get_theme_font_size("font_size"))
            if not qa.ensure(measured.x<=footer.size.x,"clipped stores summary"):return
        if not _compare_tanks(app.bay.rig,app.bay.frame.own,summary.tanks,false):return
        if row[0] in ["J-10A","F-15C"]:
            h.page.get_node("StationTab").pressed.emit()
            if not qa.ensure(fit.stations==([16,16,16,16,16,16,16,16] if row[0]=="F-15C" else [25,25,26,26,14,14]),"training loadout mismatch"):return
            await _shot("tank-stations-"+row[0],5)
            h._inspection(5)
            await _shot("tank-core-"+row[0],6)
            if not _compare_tanks(app.bay.rig,app.bay.frame.own,summary.tanks,true):return
            h._inspection(0)
        if row[0]==id:
            h.performance.heading.pressed.emit()
            await _shot("tank-performance-"+id,6)
            h.performance.heading.pressed.emit()
            break
    var loaded:=FIT.summary(h._stores_for(app.selection))
    var saved:Dictionary=app.selection.duplicate(true)
    h._navigate(0)
    if not qa.ensure(saved==app.selection,"home discarded loadout"):return
    await _shot(prefix+"home",12)
    h.primary.pressed.emit()
    for i in 3800:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await app.get_tree().process_frame
    if not qa.ensure(app.mode==app.State.LOCAL and app.frame.own.id==id,"tank flight unavailable"):return
    app._command("camera",2.)
    await _shot(prefix+"airborne",14)
    app.inspection_menu.select(5)
    await _shot(prefix+"section",10)
    if not _compare_tanks(app.flight.ownship,app.frame.own,loaded.tanks,true):return
    app.inspection_menu.select(0)
    app._command("pause")
    var tick:int=app.frame.tick
    var own:Dictionary=app.frame.own
    var pause=app.hud.pause_sheet
    pause._change(4)
    await _shot(prefix+"pause",5)
    if not qa.ensure(pause.overview.size.y>=165.,"overlapping pause rail"):return
    for child in pause.battle.get_children():
        if child is Button and (child.tooltip_text.contains("挂载连接") or child.tooltip_text.contains("检查安装部件")):
            if not qa.ensure(child.size.y>40.,"overlapping station label"):return
    pause.battle.get_node("FuelTab").pressed.emit()
    var kg:String=pause.battle.get_node("ExternalReading").text
    if not qa.ensure(kg=="%.1f / %.1f kg"%[own.externalFuelKg,own.externalCapacityKg] and own.externalFuelKg<=loaded.fuel+.01 and absf(own.externalCapacityKg-loaded.capacity)<.02,"pause fuel mismatch  %s  %.3f / %.3f, plan %.3f / %.3f"%[kg,own.externalFuelKg,own.externalCapacityKg,loaded.fuel,loaded.capacity]):return
    await _shot(prefix+"fuel",5)
    app._command("replay")
    if not qa.ensure(app.mode==app.State.REPLAY,"missing tank replay"):return
    app.playback.playing=false
    var rerun:Dictionary=app.tape.rerun_config()
    if not qa.ensure(rerun.get("centerTank",0) is int and rerun.get("wingTanks",[]).all(func(v):return v is int),"tank ids lost type"):return
    if not qa.ensure(FIT.matches(saved,h._stores_for(rerun)),"tank replay config mismatch"):return
    app.playback.inspection.select(5)
    app.playback.seek(0)
    await _shot(prefix+"replay-initial")
    if not _compare_tanks(app.flight.ownship,app.playback.frame.own,loaded.tanks,true):return
    app.playback.seek(app.playback.ticks.size()-1)
    await _shot(prefix+"replay")
    var replay:Dictionary=app.playback.frame
    if not qa.ensure(tick==int(replay.tick) and replay.own.mounts==own.mounts and replay.own.externalFuelKg==own.externalFuelKg,"replay result mismatch"):return
    if not _compare_tanks(app.flight.ownship,replay.own,loaded.tanks,true):return
    app._end_replay()
    app._command("pause")
    app.driver.button("jettison_tanks")
    for i in 50:
        await app.get_tree().process_frame
        if app.frame.own.externalCapacityKg<=0.:break
    await _shot(prefix+"released",5)
    var released:Dictionary=app.frame.own
    if not qa.ensure(released.externalFuelKg==0. and released.externalCapacityKg==0.,"released fuel still on board"):return
    for i in own.mounts.size():
        if int(own.mounts[i][0]) in N.TANK_TYPES or int(own.mounts[i][0])==0:continue
        if not qa.ensure(released.mounts[i][0]==own.mounts[i][0] and released.mounts[i][1]<2,"tank release cleared other stores"):return
    if not _compare_tanks(app.flight.ownship,released,0,false):return
    app._command("pause")
    pause=app.hud.pause_sheet
    pause._change(4)
    if pause.battle.has_node("FuelTab"):pause.battle.get_node("FuelTab").pressed.emit()
    await _shot(prefix+"after-release",4)
    app._command("replay")
    if not qa.ensure(app.mode==app.State.REPLAY,"missing tank release replay"):return
    app.playback.playing=false
    app.playback.inspection.select(5)
    for end in [true,false,true]:
        app.playback.seek(app.playback.ticks.size()-1 if end else 0)
        await app.get_tree().process_frame
        if not _compare_tanks(app.flight.ownship,app.playback.frame.own,0 if end else loaded.tanks,true):return
    app._end_replay()
    print("TANK UI COMPLETE  ",id," ",kg," at tick ",tick," errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _landing_route()->void:
    app.preferences.language="zh_CN"
    app.preferences.palette=1 if qa.mobile else 0
    app.preferences.accent=0
    app._save_settings()
    await app.get_tree().process_frame
    var plan:Dictionary=app.selection.duplicate(true)
    h._navigate(4)
    for id in (["F-20","J-10A"] if qa.mobile else h.catalog):
        h._pick_entry("air/"+id)
        var page=h.reader.get_node("AircraftGuide")
        var index:int=page.titles.find("接地")
        if not qa.ensure(index>=0,"landing trial missing for "+id):return
        var pristine:Dictionary=page.stage.rig.last_pose.duplicate(true)
        var original:PackedFloat32Array=page.stage.rig.last_lattice.duplicate()
        page.tabs[index].pressed.emit()
        var bench=page.landing
        bench.run.pressed.emit()
        if not qa.ensure(bench.sim!=null and bench.sim!=app.runtime,"shared landing instance"):return
        bench.run.pressed.emit()
        if not qa.ensure(bench.sim==null and bench.store.current.is_empty(),"cancelled run recorded"):return
        for sink in [1.5,9.]:
            bench.sliders.sink.value=sink
            bench.run.pressed.emit()
            for frame in 300:
                await app.get_tree().process_frame
                if bench.sim==null:break
            if not qa.ensure(bench.last_error.is_empty() and not bench.store.current.is_empty() and bench.sim==null,"landing run failed "+bench.last_error):return
            var record:Dictionary=bench.store.current
            const LAB=preload("res://landing_lab.gd")
            # Two seconds at the shipping clock, including the t=0 sample.
            if not qa.ensure(LAB.CLOCK==540 and LAB.STEP==12 and LAB.DURATION==2. and
                    record.tick==LAB.LIMIT and record.trace.size()==1+int(LAB.LIMIT/LAB.STEP) and
                    record.settings.sink==sink,"landing clock "+id+" ticks="+str(record.tick)+" samples="+str(record.trace.size())):return
            if not qa.ensure(record.health>=0. and record.health<=1. and is_finite(record.heat),"invalid landing measurement"):return
            if record.has("snapshot"):
                if not qa.ensure(page.stage.rig.last_pose==record.snapshot.own and page.stage.rig.last_lattice==record.snapshot.field,"stale landing deformation"):return
                bench.compare.pressed.emit()
                if not qa.ensure(page.stage.rig.last_pose==pristine and page.stage.rig.last_lattice==original,"comparison did not restore geometry"):return
                bench.compare.pressed.emit()
            if sink==1.5:continue
            var previous:Dictionary=bench.store.previous
            if not qa.ensure(previous.mass==record.mass and previous.settings.sink==1.5 and previous.trace!=record.trace,"inconsistent landing comparison "+id):return
            if id=="F-20" and not qa.ensure(record.health<previous.health and record.seat>previous.seat,"no damage response "+id):return
            print("Landing measurement ",id," 1.5 / 9 m/s  g ",previous.seat," / ",record.seat," integrity ",previous.health," / ",record.health)
            await _shot("landing-"+id,5)
            var pointer:=InputEventMouseMotion.new()
            var peak:=0
            for sample in record.trace.size():
                if record.trace[sample]>record.trace[peak]:peak=sample
            pointer.position=Vector2(5.+(bench.plot.size.x-12.)*peak/(record.trace.size()-1.),32.)
            bench.plot.gui_input.emit(pointer)
            if not qa.ensure(bench.cursor==peak and bench.status.text.contains("%.2f kN"%record.trace[peak]) and bench.status.text.contains("%.2f kN"%previous.trace[peak]),"missing paired trace"):return
            if id=="F-20":await _shot("landing-trace",4)
            bench.plot.mouse_exited.emit()
        if id=="F-20":
            var full:Dictionary=bench.store.current.duplicate()
            bench.sliders.fuel.value=30.
            bench.sliders.speed.value=82.
            bench.gear.select(0)
            bench.gear.item_selected.emit(0)
            bench.run.pressed.emit()
            for frame in 300:
                await app.get_tree().process_frame
                if bench.sim==null:break
            var bare:Dictionary=bench.store.current
            if not qa.ensure(bare.mass<full.mass and bare.settings.speed==82. and not bare.settings.gear and bare.peak==0.,"stowed gear or fuel input ignored"):return
            await _shot("landing-stowed",4)
        page.tabs[0].pressed.emit()
        if not qa.ensure(page.stage.rig.last_pose==pristine and page.stage.rig.last_lattice==original,"landing state escaped "+id):return
        page.tabs[index].pressed.emit()
        if not qa.ensure(page.landing.store.current.settings.sink==9.,"landing history not retained"):return
        page.landing.run.pressed.emit()
        page.tabs[0].pressed.emit()
        if not qa.ensure(page.landing.sim==null,"inactive landing session survived"):return
    if not qa.ensure(app.selection==plan,"landing test changed plan"):return
    print("LANDING UI COMPLETE  errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _choose_index(field:OptionButton,index:int)->void:
    field.select(index)
    field.item_selected.emit(index)

func _language_route()->void:
    var plan:Dictionary=app.selection.duplicate(true)
    await app.get_tree().process_frame
    app.preferences.merge({"palette":1 if qa.mobile else 0,"accent":5 if qa.mobile else 2,
        "language":"system","naming":2,"domestic_aliases":true,"localized_names":true},true)
    app._save_settings()
    h._navigate(3)
    h._pick_entry("appearance")
    for palette in [2,3,1,0,1 if qa.mobile else 0]:
        h.reader.find_child("Scheme_"+str(palette),true,false).pressed.emit()
        if not qa.ensure(C.LIGHT==h._light_scheme() and int(app.preferences.palette)==palette,"automatic colour mode"):return
    h._pick_entry("language")
    var old_file:=ConfigFile.new()
    old_file.set_value("flight","language","zh_CN")
    if not qa.ensure(not app._read_options(old_file).local_place_names,"local names must start disabled"):return
    _choose_index(h.reader.get_node("NameLanguage"),1)
    if not qa.ensure(not N.local_place_names and not h.reader.get_node("LocalPlaceNames").button_pressed,"initial place choice"):return
    h.reader.get_node("LocalPlaceNames").pressed.emit()
    await _shot("names-local")
    if not qa.ensure(N.local_place_names and N.localized and h.reader.get_node("LocalPlaceNames").button_pressed,"wrong place switch"):return
    var preset:="user://qa-regional-names.ini"
    var saved:=ConfigFile.new()
    if not qa.ensure(app._write_options(preset)==OK and saved.load(preset)==OK and app._read_options(saved).local_place_names,"place setting persistence"):return
    h.reader.get_node("LocalPlaceNames").pressed.emit()
    if not qa.ensure(not N.local_place_names and N.localized,"place name not cleared"):return
    _choose_index(h.reader.get_node("NameLanguage"),0)
    var menu:OptionButton=h.reader.get_node("NameLanguage")
    var popup:=menu.get_popup()
    if popup.is_embedded():
        menu.show_popup()
        await _shot("name-menu")
        if not qa.ensure(popup.visible and popup.get_theme_stylebox("panel","PopupMenu").bg_color==C.PANEL,"popup background"):return
        popup.hide()
    for index in N.LOCALES.size():
        _choose_index(h.reader.get_node("NameLanguage"),index)
        if not qa.ensure(app.preferences.language==N.LOCALES[index] and N.locale==N.language(N.LOCALES[index]),"language not applied"):return
        var key:String=N.LOCALES[index]
        var field:OptionButton=h.reader.get_node("NameLanguage")
        if not qa.ensure(field.text==N.LANGUAGES[index],"wrong language selector"):return
        if h.pane_layer is ScrollContainer:h.pane_layer.scroll_vertical=1000
        await _shot("names-"+key,3)
        h._navigate(0)
        var choice:OptionButton=h.page.get_node("PilotAircraft")
        for n in choice.item_count:
            var code:String=choice.get_item_metadata(n)
            if not qa.ensure(choice.get_item_text(n)==N.title(code),"stale menu title "+code):return
        if key in ["zh_TW","ru","ko","ja","en"]:await _shot("name-home-"+key,5)
        h._navigate(2)
        for id in h.catalog:
            var row:Button=h.page.find_child("Catalogue_"+id,true,false)
            if not qa.ensure(row!=null and row.text==N.title(id) and row.tooltip_text.begins_with(N.full_name(id)),"stale aircraft row "+id):return
        if key in ["ko","ru","en"]:await _shot("name-catalogue-"+key,4)
        h._navigate(4)
        for query in ["미코얀","支點","Fulcrum","米格29","МиГ-29А","MiG-29A","mig29","米格-29 9.12"]:
            h.shelf.query.text=query
            h.shelf.render()
            if not qa.ensure(h.shelf.first=="air/MiG-29A","wrong multilingual search "+query+" / "+key+" -> "+h.shelf.first):return
        for pair in [["MiG29 油箱","load/18"],["米格29 tank","load/18"],["J10A 800","load/24"],["歼10A 800","load/24"],
                ["J8I 800","load/27"],["歼-8I 油箱","load/27"],["J8","air/J-8I"],["歼-8I","air/J-8I"]]:
            if not h.book.rows.has(pair[1]):continue
            h.shelf.query.text=pair[0]
            h.shelf.render()
            if not qa.ensure(h.shelf.first==pair[1],"related store search "+pair[0]+" / "+key+" -> "+h.shelf.first):return
        h.shelf.query.clear()
        h.shelf.render()
        h._pick_entry("air/MiG-29A")
        await _shot("name-observe-"+key,5)
        h._navigate(3)
        h._pick_entry("language")
    _choose_index(h.reader.get_node("NameLanguage"),1)
    for i in N.OPTIONS.size():
        _choose_index(h.reader.get_node("NameScheme"),i)
        if not qa.ensure(h.reader.get_node("DomesticAliases").disabled==(i!=2),"domestic scope"):return
    _choose_index(h.reader.get_node("NameScheme"),2)
    _choose_index(h.reader.get_node("LocalizeNames"),0)
    if not qa.ensure(N.full_name("MiG-29A")=="Mikoyan MiG-29A 9.12 Fulcrum-A","original names switch"):return
    _choose_index(h.reader.get_node("LocalizeNames"),1)
    for key in ["view:scene_location","media:ui_gain","physics:environmentRate","appearance","labels/1","labels/2"]:
        h._pick_entry(key)
        await _shot("page-"+key.replace(":","-").replace("/","-"),5)
        var scroll:=h.page.get_node_or_null("SettingsReader") as ScrollContainer
        if key=="appearance":
            var swatch:=h.reader.find_child("Accent_7",true,false) as Button
            if not qa.ensure(swatch!=null and swatch.get_global_rect().end.y<h.size.y-45.,"bottom accent hidden"):return
        elif qa.mobile:
            if not qa.ensure(scroll!=null,"non-scrollable compact form "+key):return
            if key.contains(":"):
                var mark:=scroll.find_child("SettingFocus",true,false)
                if not qa.ensure(mark!=null and scroll.get_global_rect().grow(1.).encloses(mark.get_global_rect()),"setting outside viewport "+key):return
            scroll.scroll_vertical=1000
            await _shot("end-"+key.replace(":","-").replace("/","-"),3)
    h._navigate(1)
    if qa.mobile:h.page.get_node("SettingsReader").scroll_vertical=1000
    await _shot("network-short",4)
    if not qa.ensure(app.selection==plan,"language switch changed live plan"):return
    print("NAME UI COMPLETE  ",N.LOCALES.size()," options, errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _framing_route()->void:
    app.preferences.merge({"language":"zh_CN","palette":1 if qa.mobile else 0,"accent":0,"stats_mode":1},true)
    app._save_settings()
    await app.get_tree().process_frame
    h.redraw_page()
    for id in h.aircraft_options:
        if not _select(h.page.get_node("PilotAircraft"),id):return
        for setup in [[true,1,false],[true,2,false],[true,0,false],[false,1,false],[false,2,false],[false,0,true]]:
            h.expanded_fleet=setup[0]
            app.preferences.stats_mode=setup[1]
            h.expanded_map=setup[2]
            h.redraw_page()
            for t in 6:await RenderingServer.frame_post_draw
            var eye:Camera3D=app.flight.camera
            var craft:Node3D=app.flight.ownship
            var area:Rect2=eye.preview_area
            var bounds:=Rect2()
            var first:=true
            for point in craft.framing_points:
                var p:=eye.unproject_position(craft.to_global(point))
                if h.preview_corner!=Vector2.ZERO and p.x<h.preview_corner.x-1. and p.y<h.preview_corner.y-1.:
                    qa.ensure(false,"upper itinerary obscured aircraft")
                    return
                if first:
                    bounds.position=p
                    first=false
                else:bounds=bounds.expand(p)
            var cover=h.page.get_node("FlightCover")
            var caption:Rect2=cover.title_bounds
            if not qa.ensure(caption.has_area() and cover.title_region.grow(1.).encloses(caption),"aircraft title overflow"):return
            caption.position+=cover.get_global_rect().position
            if h.performance.visible:
                if not qa.ensure(not h.performance.get_global_rect().intersects(caption),"data covered title"):return
            if setup[2] and not qa.ensure(caption.position.x>=292.,"map covered title"):return
            var used:=maxf(bounds.size.x/area.size.x,bounds.size.y/area.size.y)
            print("Framing ",id," ",setup," used ",used," projected ",bounds," room ",area)
            if not qa.ensure(not first and area.grow(1.).encloses(bounds) and used>.76,"aircraft crop or excess room"):return
            if h.performance.visible:
                if not qa.ensure(not h.performance.get_global_rect().intersects(bounds),"card obscured wing or nose"):return
                if not qa.ensure(h.performance.position.y>=132. and h.performance.get_global_rect().end.y<=h.size.y-82.,"card hidden by navigation"):return
            if setup[0] or setup[2]:
                var key:String="framing-"+id+"-"+("map" if setup[2] else str(setup[1]))
                await _shot(key,2)
        h.expanded_map=false
        h.expanded_fleet=true
    var cam:Camera3D=app.flight.camera
    cam.zoom(-1.)
    var manual:float=cam.distance*cam.lens_zoom/cam.fit_reference
    h.page.get_node("MapPicker").pressed.emit()
    for i in 5:await RenderingServer.frame_post_draw
    if not qa.ensure(is_equal_approx(manual,cam.distance*cam.lens_zoom/cam.fit_reference),"interface lost user zoom"):return
    print("FRAMING UI COMPLETE  ",h.aircraft_options.size()," cockpits, errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _modal_route()->void:
    # Read-only profile fixture. It is intentionally never added to the
    # device tree and cannot scan hardware, claim axes or save bindings.
    var input:=preload("res://hardware.gd").new()
    input.buttons=input.STICK_PRESET.duplicate(true)
    for i in input.CHANNELS.size():
        var id:="QA-"+str(i+1)
        input.axes[id]={"channel":input.CHANNELS[i],"deadzone":.01,"curve":-.25,"output":1.,"input":1.,"invert":i%3==1}
        input.raw[id]=sin(float(i))
    for light in [true,false]:
        app.preferences.palette=1 if light else 0
        app.preferences.accent=1 if light else 3
        app._save_settings()
        h.redraw_page()
        var sheet:=preload("res://bindings.gd").new()
        C.full(app.layer,sheet)
        sheet.open(input,light)
        for page in 2:
            sheet._tab(page)
            await _shot("binding-page-"+str(page),5)
            var frame:=Rect2(Vector2.ZERO,sheet.size)
            for button in ["FinishBindings","CloseBindings"]:
                var control:Button=sheet.panel.get_node(button)
                if not qa.ensure(frame.encloses(control.get_global_rect()),"cut off "+button):return
            if not qa.ensure(sheet.table.size.x<=sheet.scroller.size.x,"unreachable binding column"):return
            for item in sheet.table.get_children():
                if item is Button or item is SpinBox:
                    if not qa.ensure(item.position.x>=0. and item.get_rect().end.x<=sheet.scroller.size.x,"clipped binding control"):return
            if page==0:
                sheet._restore(false)
                await _shot("binding-confirm")
                sheet._cancel()
            else:
                sheet.scroller.scroll_vertical=10000
                await _shot("binding-end")
                sheet._listen_axis()
                await _shot("binding-axis")
                sheet._cancel()
        sheet._finish()
        sheet.queue_free()
        await app.get_tree().process_frame
        # Only an embedded test dialog can be opened. No filesystem or
        # native picker is used and the fixture never accepts a selection.
        var dialog:=preload("res://attachment_picker.gd").new()
        dialog.access=FileDialog.ACCESS_RESOURCES
        dialog.use_native_dialog=false
        app.layer.add_child(dialog)
        if dialog.is_embedded():
            dialog.current_dir="res://icons"
            dialog.popup_centered_ratio(.65)
            await _shot("embedded-dialog",7)
            if not qa.ensure(dialog.get_ok_button().tr("Open")=="打开" and dialog.get_cancel_button().tr("Cancel")=="取消","attachment picker language"):return
            if not qa.ensure(dialog.get_ok_button().size.y>=40.,"attachment button size"):return
            dialog.hide()
        dialog.queue_free()
        await app.get_tree().process_frame
    input.free()
    print("MODAL UI COMPLETE  errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)
