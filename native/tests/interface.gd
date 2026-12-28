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
    if "--firebird-ui-qa" in app.arguments:
        await _firebird_route()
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
    app.preferences.merge(saved,true)
    app._save_settings()
    print("INTERFACE COMPLETE  errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _flight_route()->void:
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
    for n in 5:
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
    if qa.mobile:app.get_window().content_scale_size=Vector2i(1300,740)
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

func _firebird_route()->void:
    const ID:="J-10A"
    const VIEW=preload("res://inspection.gd")
    app.preferences.language="zh_CN"
    app.preferences.palette=1
    app.preferences.accent=0
    app.preferences.stats_mode=0
    app._save_settings()
    if qa.mobile:app.get_window().content_scale_size=Vector2i(1300,740)
    await app.get_tree().process_frame
    h.redraw_page()
    if not qa.ensure(ID in h.aircraft_options and ID in h.catalog,"J-10A player/exterior not installed"):return
    var pilot:OptionButton=h.page.get_node("PilotAircraft")
    if not _select(pilot,ID):return
    if not qa.ensure(h.model==ID and app.selection.aircraft==ID and h.page.get_node("PilotAircraft").text=="歼-10A 猛龙","pilot/model title mismatch"):return
    var current:Button=h.page.find_child(ID,true,false)
    if not qa.ensure(current!=null and current.tooltip_text==N.full_name(ID),"aircraft strip missing"):return
    await _shot("j10-home",15)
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
    await _shot("j10-hangar",6)
    h._navigate(6)
    if not qa.ensure(h.page.get_node("LoadoutAircraft").text==N.short_name(ID),"loadout short name"):return
    var fit:Dictionary=h._stores_for(app.selection)
    var last_x:=-INF
    for k in range(0,fit.options.size(),2):
        var field:=h.page.get_node_or_null("station_"+str(k)) as OptionButton
        if fit.options[k].size()<=1:continue
        if not qa.ensure(field!=null and field.get_item_metadata(field.selected)==fit.stations[k],"station display "+str(k)):return
        if not qa.ensure(field.position.y>last_x,"inner to outer station order"):return
        last_x=field.position.y
    await _shot("j10-loadout")
    var snapshot:Dictionary=app.selection.duplicate(true)
    h._navigate(9)
    var trial=h.page.get_node("Sandbox")
    if not _select(trial.settings.get_node("TrialAircraft"),ID):return
    if not qa.ensure(trial.studio.rig.id==ID and trial.studio.frame.own.gear>.99,"J-10A trial gear"):return
    await _shot("j10-trial",7)
    h._navigate(4)
    for word in ["歼十","猛龙","火鸟","Firebird","J10A","殲-10A"]:
        h.shelf.query.text=word
        h.shelf.render()
        if not qa.ensure(h.shelf.first=="air/"+ID,"airframe search "+word+" -> "+h.shelf.first):return
    h.shelf.query.clear()
    h.shelf.render()
    h._pick_entry("air/"+ID)
    var guide=h.reader.get_node("AircraftGuide")
    if not qa.ensure(guide.stage.rig.id==ID and guide.links.has(4) and guide.links.has(3) and guide.links.has(2),"J-10A equipment links"):return
    await _shot("j10-guide",9)
    for index in [2,3,4]:
        var target:String=guide.links[index]
        guide.show_section(index)
        guide.follow.emit("wiki/"+target)
        var article=h.reader.get_node("WikiPage")
        if not qa.ensure(article.specimen!=null and article.specimen.parts>0,"missing J-10A device "+target):return
        await _shot("j10-"+target)
        article.follow.emit("back")
        guide=h.reader.get_node("AircraftGuide")
        if not qa.ensure(guide.current==index,"J-10A article lost its source tab"):return
    h._pick_entry("wiki/canard")
    await _shot("j10-canard")
    h._navigate(0)
    if not qa.ensure(snapshot==app.selection,"J-10A guide or trial changed plan"):return
    app.selection.scenario=0
    app.selection.weather=0
    app.selection.hour=10.
    h.primary.pressed.emit()
    for i in 3800:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await app.get_tree().process_frame
    if not qa.ensure(app.mode==app.State.LOCAL and app.frame.own.id==ID and app.frame.hz==480,"J-10A flight unavailable"):return
    var deck=app.flight.ownship.flight_deck
    if not qa.ensure(deck!=null and deck.foreplane_panel and deck.metric and deck.instrument.chinese,"J-10A pilot panel"):return
    if not qa.ensure(app.frame.own.motors.size()==app.home.charts[ID].engine_count,"J-10A engine count"):return
    app._command("camera",0.)
    await _shot("j10-cockpit",16)
    app._command("camera",2.)
    await _shot("j10-airborne",14)
    app._command("pause")
    var tick:int=app.frame.tick
    var pause=app.hud.pause_sheet
    pause._change(1)
    for index in [9,10]:
        pause._select_part(index)
        if not qa.ensure(pause.part_numbers.has(index) and VIEW.label(index,ID).ends_with("鸭翼"),"foreplane in inspection"):return
    await _shot("j10-controls",8)
    app._command("replay")
    if not qa.ensure(app.mode==app.State.REPLAY,"J-10A replay"):return
    app.playback.playing=false
    app.playback.seek(app.playback.ticks.size()-1)
    if not qa.ensure(app.playback.frame.own.id==ID and app.playback.frame.tick==tick,"J-10A replay state"):return
    await _shot("j10-replay")
    app._end_replay()
    print("FIREBIRD UI COMPLETE  ",tick," ticks, errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)
