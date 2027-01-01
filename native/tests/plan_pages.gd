# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Production pages driven through the real application. Each route is
## independent, so they can run side by side in separate profiles.
var probe:Node
var app:Node

func run(host:Node)->void:
    probe=host
    app=host.app
    var routes:={"--plan-clock-qa":_clock,"--stand-light-qa":_stand,"--component-maps-qa":_maps,"--maker-marks-qa":_marks,"--trial-fits-qa":_fits,"--armament-qa":_armament}
    for flag in routes:
        if flag in app.arguments:await routes[flag].call()
    app._quit(0 if app.error_count==0 else 1)

func _ok(value:bool,why:String)->bool:
    return probe.ensure(value,why)

func _present()->float:
    return fposmod(Time.get_unix_time_from_system()+28800.,86400.)/3600.

func _apart(a:float,b:float)->float:
    return absf(wrapf(a-b,-12.,12.))*3600.

func _clock()->void:
    # Civil dates around midnight, with a UTC day that is still yesterday.
    app._local_clock(1798732799.)
    var late:=[app.selection.day,app.selection.hour]
    app._local_clock(1798732800.)
    var early:=[app.selection.day,app.selection.hour]
    if not _ok(int(early[0])==int(late[0])+1 and absf(late[1]-86399./3600.)<.0001 and early[1]==0.,"midnight in UTC+08 "+str([late,early])):return
    # Offline start with manual weather still opens at the present hour.
    app.live_weather=false
    app.auto_hour=true
    app.selection.hour=3.25
    app._menu()
    if not _ok(_apart(app.selection.hour,_present())<20.,"menu clock"):return
    if not _ok(_apart(app.home.time_of_day,_present())<20. and app.preview_air.day==app.selection.day,"summary clock"):return
    await probe.grab("plan-clock-now",6)
    var shown:String=app.home.page.get_node("LocalClock").text
    if not _ok(app.home.page.get_node("OriginSummary").text.ends_with(shown),"summary and field disagree"):return
    # Manual weather, start profile and airport leave the clock running.
    app.selection.weather=3
    app._plan_changed("weather")
    app.selection.runway=4
    app._plan_changed("runway")
    if not _ok(app.auto_hour and not app.live_weather and _apart(app.selection.hour,_present())<20.,"weather stopped the clock"):return
    # Going online restores the present, going manual keeps it.
    app._plan_changed("environment")
    if not _ok(app.live_weather and app.auto_hour,"live clock"):return
    app._plan_changed("environment")
    if not _ok(not app.live_weather and app.auto_hour,"manual weather froze time"):return
    # A typed hour stays through weather, airport, menu and start.
    app.home._set_clock(6*3600+7*60+8)
    app.selection.weather=1
    app._plan_changed("weather")
    app.selection.runway=0
    app._plan_changed("runway")
    app._menu()
    if not _ok(not app.auto_hour and roundi(app.selection.hour*3600.)==22028,"typed hour lost"):return
    await probe.grab("plan-clock-typed",6)
    # Okinawan fields are one hour ahead on every page, on the same sun.
    var okinawa:int=app.fields.find_custom(func(field):return field.id=="ROYN")
    app.selection.runway=okinawa
    app._plan_changed("runway")
    app._menu()
    if not _ok(app.home.page.get_node("LocalClock").text=="07:07:08" and app.home.page.get_node("OriginSummary").text.ends_with("07:07:08"),"clock at ROYN "+app.home.page.get_node("OriginSummary").text):return
    await probe.grab("plan-clock-royn",6)
    app.home._set_clock(30*60)
    if not _ok(is_equal_approx(app.selection.hour,23.5),"typed past midnight at ROYN"):return
    app.home._set_clock(7*3600+7*60+8)
    app.selection.runway=0
    app._plan_changed("runway")
    app._menu()
    if not _ok(app.home.page.get_node("LocalClock").text=="06:07:08","clock back at UTC+08"):return
    # A mission copied from the current plan keeps the clock. A stored plan
    # with an hour of its own fixes it, also at another airport.
    app.auto_hour=true
    app._local_clock()
    var mission:Dictionary=app.selection.duplicate(true)
    mission.scenario=0
    app.home._use_plan(mission)
    if not _ok(app.auto_hour,"library mission froze the clock"):return
    var stored:Dictionary=app.selection.duplicate(true)
    stored.hour=fposmod(float(stored.hour)+5.,24.)
    stored.runway=4
    var kept:float=stored.hour
    app.home._use_plan(stored)
    app._menu()
    if not _ok(not app.auto_hour and app.selection.hour==kept and int(app.selection.runway)==4,"stored hour lost"):return
    # The agent and console share one command. Fuel alone changes neither
    # the clock nor live weather, an hour with a new airport is kept.
    app._plan_changed("environment")
    if not _ok(app.live_weather and app.auto_hour,"live again"):return
    var tools=app.dsh.commands
    var reply:Dictionary=await tools.dispatch("update_flight_plan",{"fuel":.5},"ui")
    if not _ok(reply.get("ok",false) and app.live_weather and app.auto_hour,"fuel changed the environment "+str(reply)):return
    reply=await tools.dispatch("update_flight_plan",{"runway":0,"hour":21.5},"ui")
    if not _ok(reply.get("ok",false) and not app.auto_hour and app.selection.hour==21.5,"command hour "+str(reply)):return
    # What the simulator receives at take-off.
    app.live_weather=false
    app._start()
    await probe.get_tree().create_timer(1.).timeout
    if not _ok(absf(float(app.run_config.hour)-21.5)<.0001,"start changed a chosen hour"):return
    app._menu()
    app.auto_hour=true
    app.selection.hour=2.
    app._start()
    if not _ok(_apart(float(app.run_config.hour),_present())<20. and int(app.run_config.day)==int(app.selection.day),"start clock"):return
    print("Plan clock verified ",app.run_config.day,"  ",app.run_config.hour)

func _stand()->void:
    app.preferences.backdrop=1
    var plan:float=app.selection.hour
    app.home._navigate(2)
    app.home._select_model("F-15C")
    await probe.grab("stand-plan",8)
    var bay=app.bay
    var bar=app.home.page.find_child("SkyTime",true,false)
    if not _ok(bar!=null and bay.lighting!=null and bay.lighting.visible,"stand sky"):return
    if not _ok(bay.sky_hour<0. and absf(bay.lighting.current_hour-plan)<.0001,"plan hour not followed"):return
    var others:Array=[app.home.page.get_node("ExhibitFuel"),app.home.page.get_node("WingOffsets"),app.home.page.get_node("Backdrop")]
    for item in others:
        if not _ok(not item.get_global_rect().intersects(bar.get_global_rect()),"overlap "+item.name):return
    var eph=preload("res://ephemeris.gd")
    var field:Dictionary=app.fields[int(app.selection.runway)]
    var seen:Array=[]
    for minutes in [390,720,1050,1320]:
        bay.reset_view()
        bar.value=minutes
        await probe.grab("stand-"+str(minutes),14)
        # From near the ground the rim of the concrete meets the sky.
        bay.elevation=.02
        bay._position(0.)
        bay.repaint()
        await probe.grab("stand-low-"+str(minutes),6)
        print("haze ",minutes," ",bay.lighting.parameters.haze," ",bay.lighting.environment.fog_light_color," ",bay.lighting.environment.tonemap_exposure," cam ",bay.camera.global_position," ",bay.platform.position)
        var truth:Dictionary=eph.solve(bay.stage_day(),minutes/60.,field.lat,field.lon)
        var light=bay.lighting
        var key:Vector3=truth.sun if truth.sun.y>0. else truth.moon
        var angle:=rad_to_deg((light.sun.global_basis.z).angle_to(key)) if key.y>0. else 0.
        seen.append([minutes,rad_to_deg(asin(truth.sun.y)),fposmod(rad_to_deg(atan2(truth.sun.x,-truth.sun.z)),360.),light.sun.light_energy,angle])
        if not _ok(angle<.05,"light direction "+str(seen.back())):return
        if not _ok(app.selection.hour==plan,"stand clock leaked into the plan"):return
        for source in bay._lights:
            if not _ok(not source.visible,"hall lamp left on"):return
    if not _ok(seen[1][3]>seen[0][3] and seen[1][3]>seen[2][3] and seen[3][3]<.2,"daylight order "+str(seen)):return
    print("Stand sun  minute, altitude, azimuth, energy, error  ",seen)
    # The hall keeps its own lamps, and coming back restores the same hour.
    var hour:float=bay.sky_hour
    for backdrop in [0,3]:
        bay.choose_backdrop(backdrop)
        if not _ok(not bay.lighting.visible and bay.studio.environment==bay._sky and bay._lights[0].visible and absf(bay._lights[0].light_energy-1.56)<.001,"hall lamps"):return
    for backdrop in [2,1]:
        bay.choose_backdrop(backdrop)
        if not _ok(bay.lighting.visible and bay.lighting.sky.get_shader_parameter("offshore")==(backdrop==2) and bay.lighting.environment.fog_enabled==(backdrop==1) and absf(bay.lighting.current_hour-hour)<.0001,"return to daylight"):return
    app.preferences.backdrop=0
    app.home.redraw_page()
    app.home.preview.emit(app.home.model,app.home.display)
    if not _ok(app.home.page.find_child("SkyTime",true,false)==null,"hall offers a sky clock"):return
    await probe.grab("stand-hall",8)
    app.preferences.backdrop=1
    app.home._select_view(1)
    bay.set_sky_hour(12.)
    app.home._select_model("MiG-29A")
    app.home._select_view(1)
    await probe.grab("stand-cockpit",12)

func _maps()->void:
    var units:int=app.preferences.units
    app.preferences.units=1
    app.home._navigate(2)
    app.home._select_model("F-15C")
    app.home._select_view(4)
    app.home._inspection(1)
    await probe.grab("parts-aircraft",8)
    var page=app.home.page
    for id in app.home.catalog:
        var row_version:String=app.home.REG.entry(app.home.REG.AIRCRAFT,id).version
        var version:=page.find_child("Catalogue_"+id,true,false).get_node_or_null("ComponentVersion") as Label
        if not _ok(version!=null and version.text=="v"+row_version,"aircraft component version "+id):return
    var packages:Array=app.home.MAPS.installed(app.data_root)
    var atlases:=Array(DirAccess.get_files_at(app.data_root+"/terrain")).filter(func(f):return f.ends_with(".acd"))
    if not _ok(packages.size()==atlases.size() and packages.size()==1 and packages[0].id=="strait","installed maps "+str(packages)):return
    var previews:Array=preload("res://survey/catalog.gd").discover(app.data_root)
    if not _ok(page.get_node("AircraftParts").get_meta("count")==app.home.catalog.size() and page.get_node("MapParts").get_meta("count")==packages.size()+previews.size(),"counts"):return
    var plan:Dictionary=app.selection.duplicate(true)
    page.get_node("MapParts").pressed.emit()
    await probe.grab("parts-map",24)
    page=app.home.page
    if not _ok(app.home.showing_maps and page.has_node("Map_strait") and page.has_node("MapSheet"),"map page"):return
    if not _ok(not app.bay.awake and app.preview_model.is_empty(),"airframe stage still running"):return
    var area:String=page.get_node("MapArea").text
    var strait_version:String=app.home.REG.entry(app.home.REG.LANDSCAPE,"strait").version
    if not _ok(page.get_node("Map_strait/ComponentVersion").text=="v"+strait_version,"landscape version"):return
    if not _ok(area.contains(","),"thousands separator"):return
    var b:Dictionary=packages[0].chart
    if is_equal_approx(b.west,113.75) and is_equal_approx(b.south,21.) and is_equal_approx(b.north,29.) and is_equal_approx(b.east,125.):
        if not _ok(absf(app.home.MAPS.area_km2(packages[0])-1005616.994)<.01,"used atlas padding in chart area"):return
    var climate:String=page.get_node("MapClimate").text
    if not _ok(area.contains("km²") and not climate.is_empty() and not page.get_node("MapTerrain").text.is_empty(),"flight map geography"):return
    for name in ["Backdrop","ExhibitFuel","SkyTime","ModelMode0","WingOffsets"]:
        if not _ok(page.find_child(name,true,false)==null,"airframe control on the map "+name):return
    for text in app.home.VIEW:
        if not _ok(page.find_child(text,true,false)==null,"cockpit view on the map "+text):return
    var ids:Dictionary={}
    for f in app.fields:ids[f.id]=true
    var rows:Array=page.get_node("MapPlaces").get_child(0).get_children()
    if not _ok(rows.size()==ids.size(),"airport rows %d of %d"%[rows.size(),ids.size()]):return
    var other:Button=rows[rows.size()-1]
    other.pressed.emit()
    await probe.grab("parts-map-field",24)
    if not _ok(other.get_meta("variant")=="selected" and app.selection==plan,"map selection changed the plan"):return
    var target:Dictionary=app.fields[app.home.map_field]
    var centre:Array=app.home.map_view.location_at(app.home.map_view.size*.5)
    if not _ok(absf(centre[0]-target.lat)<.01 and absf(centre[1]-target.lon)<.01,"chart centre "+str(centre)):return
    if not _ok(absf(app.home.map_view.span-118000.)<1.,"chart scale %.0f"%app.home.map_view.span):return
    for entry in previews:
        page.get_node("Map_"+entry.id).pressed.emit()
        await probe.grab("survey-"+entry.id,6)
        page=app.home.page
        if not _ok(page.has_node("SurveyMap") and page.has_node("MapPartTour") and page.has_node("MapPlaces"),"missing shared map controls"):return
        if entry.id=="caucasus":
            if not _ok(page.get_node("MapArea").text=="1,642,009 km²" and page.get_node("MapClimate").text!=climate,"stale map profile"):return
            if not _ok(page.get_node("Map_caucasus/ComponentVersion").text=="v"+entry.version,"survey version"):return
            if not _ok(page.get_node("MapPlaces").get_child(0).get_child_count()==entry.airports.size(),"reference rows"):return
            page.find_child("Place_UKOO",true,false).pressed.emit()
            page.get_node("MapPartTour").pressed.emit()
            await probe.grab("airport-caucasus",6)
            if not _ok(app.mode!=app.State.TOUR and app.selection==plan and is_instance_valid(app.home.map_view.orbit),"reference opened a flight scene"):return
            page.get_node("SurveyMap/BackToChart").pressed.emit()
            page.get_node("SurveyList").pressed.emit()
        for site in [entry.sites.front(),entry.sites.back()]:
            page.find_child("Site_"+site.id,true,false).pressed.emit()
            await probe.grab("survey-"+site.id,6)
            if not _ok(is_instance_valid(app.home.map_view.orbit) and app.selection==plan,"survey wrote to flight plan"):return
        if entry.id=="caucasus":
            app.preferences.units=2
            app.home.redraw_page()
            page=app.home.page
            await probe.grab("survey-imperial",6)
            if not _ok(page.get_node("MapArea").text=="633,983 mi²","imperial area"):return
            app.preferences.units=1
        page.get_node("Map_strait").pressed.emit()
        await probe.grab("survey-return",6)
        page=app.home.page
        if not _ok(page.has_node("MapSheet") and app.selection==plan,"chart not restored"):return
        if not _ok(page.get_node("MapArea").text==area and page.get_node("MapClimate").text==climate,"map profile not restored"):return
    page.get_node("AircraftParts").pressed.emit()
    await probe.grab("parts-back",8)
    if not _ok(app.home.model=="F-15C" and app.home.display==4 and app.home.inspection==1 and app.bay.awake and app.bay.rig.mode==1 and app.selection==plan,"airframe selection not restored"):return
    # Leave through the tour and come back to the same map page.
    app.home._component_kind(true)
    app.home.page.get_node("MapPartTour").pressed.emit()
    await probe.get_tree().create_timer(1.).timeout
    if not _ok(app.mode==app.State.TOUR,"tour"):return
    app._tour_close()
    await probe.get_tree().process_frame
    if not _ok(app.home.section==2 and app.home.showing_maps and not app.bay.awake,"tour return"):return
    app.home._navigate(0)
    await probe.get_tree().process_frame
    if not _ok(app.home.section==0 and app.home.model==app.selection.aircraft,"flight plan return"):return
    app.preferences.units=units
    for tag in ["en","ru"]:
        app.preferences.language=tag
        app._save_settings()
        app.home.LABELS.configure(app.preferences)
        app.home._navigate(2)
        await probe.grab("parts-map-"+tag,18)
        app.home._navigate(0)

# Every builder with a file shows it undistorted, clear of the display
# buttons. Every other builder keeps the written name. The start page lists
# aircraft with a cockpit, so the others are put on its card directly.
func _marks()->void:
    var names:=preload("res://designations.gd")
    var shown:={}
    var written:={}
    var wide:bool=probe.get_window().size.x>=1500
    app.home._navigate(0)
    for id in app.home.aircraft_options:
        app.home._select_model(id)
        if not await _mark(names,id,wide,shown,written):return
        if wide and id in ["F-20","F-15C","MiG-29A"]:await probe.grab("maker-"+str(id),6)
    app.home._select_model("F-15C")
    for builder in names.BUILDERS:
        var id:String=names.BUILDERS[builder][0]
        var card:Control=app.home.page.get_node("FlightCover")
        card.choice=id
        card.queue_redraw()
        if not await _mark(names,id,wide,shown,written):return
        if wide and names.MARKS.has(builder):await probe.grab("maker-card-"+names.MARKS[builder].get_basename(),4)
    if not _ok(shown.size()==(names.MARKS.size() if wide else shown.size()) and shown.size()+written.size()>=names.BUILDERS.size(),"makers "+str(shown.keys())+str(written.keys())):return
    print("Maker marks ",shown," written ",written.keys())

func _mark(names:GDScript,id:String,wide:bool,shown:Dictionary,written:Dictionary)->bool:
    for i in 4:await RenderingServer.frame_post_draw
    var card:Control=app.home.page.get_node_or_null("FlightCover")
    if not _ok(card!=null and card.choice==id,"card for "+id):return false
    var file:Texture2D=names.maker_mark(id)
    var maker:String=names.maker(id)
    var box:Rect2=card.mark_bounds
    if file==null:
        written[maker]=true
        return _ok(not box.has_area(),"unexpected mark "+id)
    if not box.has_area():
        written[maker]=true
        return _ok(not wide,"no room for "+maker)
    var pixels:=file.get_size()
    if not _ok(absf(box.size.x/box.size.y-pixels.x/pixels.y)<.01 and box.end.x<card.display_left,"mark of "+maker+str(box)):return false
    # Read the frame. The inked share has to match the outline of the file,
    # which a solid block or an empty box does not.
    var source:=file.get_image()
    if source.is_compressed():source.decompress()
    var wanted:=0.
    for y in source.get_height():
        for x in source.get_width():wanted+=source.get_pixel(x,y).a
    wanted/=source.get_width()*source.get_height()
    var frame:=probe.get_viewport().get_texture().get_image()
    var pixel:=Vector2(frame.get_size())/probe.get_viewport().get_visible_rect().size
    var area:=Rect2i(Transform2D.IDENTITY.scaled(pixel)*(card.get_global_transform_with_canvas()*box))
    var paper:Color=frame.get_pixel(area.position.x-6,area.get_center().y)
    var ink:=0.
    for y in range(area.position.y,area.end.y):
        for x in range(area.position.x,area.end.x):
            ink+=clampf((paper.get_luminance()-frame.get_pixel(x,y).get_luminance())/maxf(.05,paper.get_luminance()-.08),0.,1.)
    ink/=area.get_area()
    shown[maker]=[snappedf(wanted,.001),snappedf(ink,.001)]
    return _ok(absf(ink-wanted)<.12,"%s ink %.3f, file %.3f"%[maker,ink,wanted])

# Presets stay short. Only the handbook explains inferred fits.
func _fits()->void:
    var names:=preload("res://designations.gd")
    for id in ["F-20","J-12","F-15C"]:
        var trial:bool=names.TEST_FITS.has(id)
        app.home._navigate(0)
        app.home._select_model(id)
        await probe.grab("fit-plan-"+id,6)
        if not _ok(not _says(app.home.page,"推断配置"),"flight plan label of "+id):return
        app.home._navigate(6)
        await probe.grab("fit-stations-"+id,8)
        if not _ok(not _says(app.home.page,"推断配置"),"station page label of "+id):return
        app.home._navigate(4)
        app.home._pick_entry("air/"+id)
        await probe.get_tree().process_frame
        if not _ok(not is_instance_valid(app.bay.rig),"hidden station rig kept alongside "+id):return
        var guides:Array=app.home.page.find_children("*","",true,false).filter(func(n):return n.has_method("show_section") and n.has_method("add_tab"))
        if not _ok(guides.size()==1,"handbook of "+id):return
        var guide=guides[0]
        guide._layout(2)
        guide.show_section(guide.titles.find("挂载"))
        await probe.grab("fit-manual-"+id,8)
        if not _ok(not _says(guide,"推断配置") and _says(guide,"按年代推断")==trial,"handbook label of "+id):return
    print("Trial fits verified ",names.TEST_FITS.keys())

# These routes exercise the installed fleet. An AI exterior can have
# loadout history and equipment links without an available pilot seat.
func _armament()->void:
    if probe.mobile:
        app.get_window().content_scale_size=Vector2i(1300,740)
        await probe.get_tree().process_frame
    var h=app.home
    var original:Dictionary=app.selection.duplicate(true)
    h._navigate(4)
    await probe.get_tree().process_frame
    var expected:={"F-15C":[38,38,3,3,38,38,38,38],"J-8I":[43,43,43,43,0,0],
        "J-12":[12,12,0,0,0,0],"Mirage-2000-5":[40,40,35,35,35,35],
        "F-CK-1A":[0,0,0,0,29,29,30,30],"Su-15TM":[4,4,0,0,0,0]}
    var routes:=0
    for id in h.catalog:
        var fit:Dictionary=h._stores_for({"aircraft":id,"loadout":0})
        if not _ok(not fit.is_empty() and h.aircraft_links.has(id),"no indexed fit "+id):return
        if expected.has(id) and not _ok(expected[id]==fit.stations,"default mismatch "+id):return
        for slot in fit.options.size():
            for key in fit.options[slot]:
                if key<=1:continue
                if not _ok(h.aircraft_links[id].get(key,[]).has(slot+1) and
                        h.store_links.get(key,{}).get(id,[]).has(slot+1),"one-sided equipment link "+id+"/"+str(key)):return
                routes+=1
    if not _ok(h.store_links[43]["J-8I"]==[1,2,3,4] and h.store_links[42]["F-15C"]==[5,6,7,8] and
            not h.store_links.has(39) and not h.store_links[12].has("J-8I"),"mixed variants"):return
    var archive=preload("res://armament_history.gd")
    for historical in archive.INDEX.data:
        var period:Dictionary=archive.INDEX.data[historical]
        if not _ok(period.year.is_valid_int() and not str(period.operator).is_empty(),"unanchored service row"):return
        # Two users of the MiG-29A cite the same page for R-27R.
        # Project every record independently, even when links coincide.
        var pretend:Dictionary={}
        for row in period.rows:pretend[int(row.code)]=[1]
        var displayed:Array=archive.item_rows(historical,0,pretend)
        if not _ok(displayed.size()==period.rows.size(),"lost historical installation"):return
        for k in displayed.size():
            var row:Dictionary=period.rows[k]
            var item:Dictionary=displayed[k]
            if not _ok(item.operator==row.operator and item.source==row.source and int(row.code)==item.code,
                       "wrong service record"):return
            if row.operator!=period.operator or row.code==0 or row["from"]=="未服役":
                if not _ok(item.href=="" and not item.available,"archive bypassed operator or model"):return
            elif historical=="MiG-29A" and int(row.code)==7:
                if not _ok(item.available and item.href=="load/7","same-source service record shadowed a current fit"):return
    var lightning:=archive.item_rows("Lightning-F6",0,h.aircraft_links.get("Lightning-F6",{}))
    if not _ok(lightning.size()==2 and lightning.all(func(r):return r.upper and not r.available),
        "training article substituted for a historical fit"):return
    for id in expected:
        h._pick_entry("air/"+id)
        await probe.get_tree().process_frame
        var guide=h.reader.get_node("AircraftGuide")
        var tab:int=guide.titles.find("挂载")
        if not _ok(tab>=0,"no store links in "+id):return
        guide.show_section(tab)
        var equipment:Array=guide.sections[tab][1]
        for kind in h.aircraft_links[id]:
            if not _ok(equipment.any(func(row):return row.size()>=4 and row[3]=="load/"+str(kind)),
                    "article did not display "+str(kind)+" for "+id):return
        await probe.grab("armament-"+id,3)
        var history:=guide.panel.get_node_or_null("StoreHistory") as Control
        if not _ok(history!=null,"no history for "+id):return
        var service=preload("res://armament_history.gd")
        var archived:Array=service.item_rows(id,0,h.aircraft_links[id])
        for i in archived.size():
            var item:=history.get_node("HistoryRow"+str(i))
            if not _ok(item.has_node("Source") and item.has_node("ReadStore")==archived[i].available,
                    "history confused a source with an installed model "+id):return
            if not _ok(item.get_node("Source").tooltip_text==archived[i].source,"source lost"):return
        if id=="F-CK-1A":
            if not _ok(archived.any(func(r):return "TC-2C" in r.name and r.status==service.C.UI.text("晚于本构型")),
                      "production date silently treated as availability"):return
            if not _ok(archived.any(func(r):return "TC-2C" in r.name and not r.available and "2021" in r.dates),
                      "TC-2C archive became a launch option"):return
            if not _ok("TC-2C" in service.keywords(id),"extended-range entry not searchable"):return
        if id=="Su-15TM" and not _ok(archived.filter(func(r):return "R-98M" in r.name and r.href=="").size()==2,
                "unverified R-98M article treated as installed"):return
        if id=="Mirage-2000-5" and not _ok(archived.any(func(r):return r.code==39 and r.href==""),
                "foreign fit inherited by current airframe"):return
        if id in ["J-8I","F-CK-1A","F-15C","Mirage-2000-5","Su-15TM"]:
            guide.scroll.scroll_vertical=roundi(history.position.y)
            await probe.grab("service-"+id,3)
        if id=="Su-15TM":
            if not _ok(archived.all(func(r):return r.upper and "1991" in r.dates),"operator cut-off"):return
            guide._book()
            await probe.get_tree().process_frame
            var plate:=guide.article.find_child("PeriodPhoto3View",true,false) as Button
            if not _ok(plate!=null,"missing archive photograph"):return
            plate.pressed.emit()
            if not _ok(is_instance_valid(guide.article.zoom),"archive image did not open"):return
            await probe.grab("service-flagon-photo",6)
            guide.article.close_photo()
    for id in ["F-20","F-15C","MiG-29A","F-CK-1A","J-7G","J-12","J-10A"]:
        h._pick_entry("air/"+id)
        await probe.get_tree().process_frame
        var page=h.reader.get_node("AircraftGuide")
        var before:=Vector3(page.yaw,page.tilt,page.scale_view)
        if not _ok(page.gun_tab>=0 and page.feed_count==h.forward_guns[id].size(),"missing gun bench "+id):return
        page.show_section(page.service_tab)
        var shortcut=page.panel.get_node_or_null("OpenFeed0")
        if not _ok(shortcut!=null,"gun feed has no link"):return
        shortcut.pressed.emit()
        var bench=page.gun_lab
        if not _ok(page.gun_view and page.current==page.gun_tab and page.port_marker.visible,"muzzle focus"):return
        var original_total:=0
        for row in bench.session.guns:original_total+=int(row.count)
        bench.trigger.button_down.emit()
        bench.tick(66)
        bench.trigger.button_up.emit()
        bench.pause_bench()
        var remaining:=0
        for row in bench.session.meter.feeds:
            remaining+=int(row.rounds)
            if not _ok(absf(row.heldJ+row.outJ-row.inputJ)<.00001,"gun heat drift"):return
            var held:=0.
            for tube in row.barrelJ:held+=float(tube)
            if not _ok(absf(row.heldJ-held)<.00001,"tube heat drift"):return
        if not _ok(remaining<original_total and bench.session.pulses.size()==original_total-remaining,"round history mismatch"):return
        await probe.grab("gun-bench-"+id,4)
        if bench.session.guns.size()>1:
            bench.selectors[1].pressed.emit()
            bench.toggles[0].pressed.emit()
            var prior:Dictionary=bench.session.meter
            bench.pause_bench()
            bench.press()
            bench.tick(30)
            bench.release()
            bench.pause_bench()
            var updated:Dictionary=bench.session.meter
            if not _ok(updated.feeds[0].rounds==prior.feeds[0].rounds and updated.feeds[1].rounds<prior.feeds[1].rounds,
                       "independent gun feeds coupled"):return
            if id=="J-12":await probe.grab("gun-split",4)
        var feed_save:Dictionary=bench.session.meter.duplicate(true)
        bench.get_node("TryRound").pressed.emit()
        var study=page.round_study
        if not _ok(is_instance_valid(study) and study.observed.mode==bench.session.guns[bench.session.index].roundKind,
                   "missing material exhibit"):return
        for fixture in [0,1,2]:
            study.supports[fixture].pressed.emit()
            for kind in [1,2,3]:
                study.types[kind-1].pressed.emit()
                var trace:Dictionary=study.observed
                if not _ok(trace.mode==kind and trace.touched==(fixture>0),"fixture state changed"):return
                var mechanical:float=trace.work+trace.shell+trace.remaining+trace.carry
                var release:float=trace.dispersed+trace.heat+trace.outHeat+trace.recoil+trace.air+trace.escaped
                if not _ok(absf(trace.incident-mechanical)<.00001 and
                        absf(trace.reserve+trace.carry-release)<.00001,"exhibit double debit"):return
                if not _ok(not trace.broken or (kind!=1 and trace.remaining==0.),"broken round continued"):return
                if not _ok(kind==3 or trace.heat==0.,"inactive heat source"):return
                if id=="J-10A" and fixture==2:
                    print("ROUND STUDY ",kind," direct ",trace.work," fragments ",trace.dispersed,
                          " heat ",trace.heat," out ",trace.escaped)
                    if not _ok(trace.broken==(kind!=1),"GSh-23 fixture lost its material control"):return
                    await probe.grab("gun-round-"+str(kind),3)
        study.get_node("TraceRound").pressed.emit()
        study._process(.75)
        if not _ok(study.slider.value>0. and study.slider.value<1.,"coupon playback"):return
        study.light.pressed.emit()
        if not _ok(not study.moving and not study.observed.broken,"light contact"):return
        if id=="J-10A":await probe.grab("gun-round-light",3)
        study.light.pressed.emit()
        study.get_node("ReturnFeed").pressed.emit()
        if not _ok(page.gun_lab.visible and page.gun_state.meter==feed_save,"exhibit advanced a magazine"):return
        var saved:Dictionary=page.save_reader()
        page.show_section(0)
        if not _ok(not page.port_marker.visible and before.is_equal_approx(Vector3(page.yaw,page.tilt,page.scale_view)),
                   "gun camera restore"):return
        page.restore_reader(saved)
        if not _ok(page.gun_view and page.gun_state.paused and page.gun_state.meter==saved.gun.meter,"magazine history lost"):return
        page.gun_lab.reset()
        if not _ok(page.gun_state.pulses.is_empty() and page.gun_state.meter.outgoingKg==0.,"reset did not clear bench"):return
        page.show_section(0)
    for code in [43,42,38,39,14,7]:
        h._pick_entry("load/"+str(code))
        await probe.get_tree().process_frame
        var page=h.reader.get_node("StoreManual")
        var fits:int=page.titles.find("适用机型")
        if not _ok(page.sections[fits][1].size()==h.store_links.get(code,{}).size(),"catalogue links "+str(code)):return
        var full_size:Vector3=page.frame_half
        page.controls[2].pressed.emit()
        if not _ok(page.face_view and page.current==page.titles.find("演示") and
                page.frame_half.length()<full_size.length()*.5,"receiver closeup"):return
        var head=page.specimen.get_node("FunctionalGroups/ReceiverFace")
        if not _ok(head.pattern==page.lab.pattern,"different physical and manual patterns"):return
        page.pair_control.pressed.emit()
        page.lab.advance(.51)
        page._read()
        if not _ok(page.lab.paired and head.spots[1].visible,"missing comparison light"):return
        if page.lab.imaging():
            if not _ok(head.elements!=null and head.pixel_index.size()>100 and
                       head.elements.instance_count==head.pixel_index.size(),"missing active cells"):return
        elif not page.lab.radar():
            if not _ok(absf(angle_difference(head.dial.rotation.z,page.lab.phase))<.00001,
                       "drawing has an independent wheel clock"):return
        await probe.grab("receiver-"+str(code),5)
        page._cover()
        if not _ok(page.lab.transmitted==0. and not head.spots[0].visible,"obscured light visible"):return
        page._cover()
        page._reset()
        page.controls[0].pressed.emit()
        if not _ok(not page.face_view and page.frame_half==full_size,"receiver did not restore exterior"):return
        page.show_section(fits)
        if not _ok(page.panel.has_node("StoreHistory"),"no reverse reference "+str(code)):return
        if code==39:
            if not _ok(page.panel.find_children("ReadStore","Button",true,false).is_empty(),"archive granted unavailable option"):return
            await probe.grab("service-mica",3)
        page.show_section(page.titles.find("战斗部"))
        var board=page.payload_board
        if not _ok(board.record.get("directions",[]).size()==32 and not board.ranked.is_empty(),"no direction data"):return
        if not _ok(board.record.has("firstTransferMs") and board.arrival.text!="" and
                board.record.firstTransferMs<=board.record.lastTransferMs and
                board.record.lastTransferMs<=board.record.spreadMs,"transport time window"):return
        var tally:Dictionary=board.visible_hits.duplicate()
        board._seek(.19)
        if not _ok(board.visible_hits.is_empty() and board.direct_j==0. and board.spread_j==0.,"work before release"):return
        board._seek(.7)
        var expected_j:=0.
        for row in board.record.samples:
            if float(row[6])<=board.elapsed_ms()+.000001:expected_j+=float(row[2])
        if not _ok(absf(board.direct_j+board.spread_j-expected_j)<.01,"timeline work"):return
        board._seek(1.)
        if not _ok(board.visible_hits==tally and absf(board.spread_j-board.record.burstWorkJ)<.01,
                   "scrubbing changed final receipt"):return
        await probe.grab("armament-load-"+str(code),3)
        if code==7:
            var orbit:=Vector2(page.yaw,page.tilt)
            page.yaw=-.83
            page.tilt=.35
            page._position()
            board.altitude.pressed.emit()
            board.clock_slider.value=.65
            await probe.grab("armament-section",5)
            board.clock_slider.value=.22
            await probe.grab("armament-approach",4)
            board.reset()
            page.yaw=orbit.x
            page.tilt=orbit.y
            page._position()
        var click:=InputEventMouseButton.new()
        click.pressed=true
        click.button_index=MOUSE_BUTTON_LEFT
        click.position=board.middle+Vector2(1.4,-.1)*board.metres
        board._gui_input(click)
        await probe.get_tree().process_frame
        click.pressed=false
        board._gui_input(click)
        if not _ok(absf(board.state.x-1.4)<.001 and absf(board.state.y-.1)<.001,"drag coordinates"):return
        board.modes[1].pressed.emit()
        if code==14:await probe.grab("armament-crossing",3)
        board.reset()
        if code==38:
            page.show_section(page.titles.find("动力"))
            var core=page.specimen.get_node("FunctionalGroups")
            if not _ok(page.drive_view and page.exhaust.visible and core.units.size()==5 and
                       not page.face_view and page.frame_half.z>full_size.z,"motor stage opening"):return
            var base_expansion:float=page.exhaust.expansion
            var close:float=page.motor_report.heating[page.motor_sample].skinJ
            page.heat_controls[1].pressed.emit()
            var distant:float=page.motor_report.heating[page.motor_sample].skinJ
            page.heat_controls[2].pressed.emit()
            if not _ok(close>distant and distant>0. and page.motor_report.heating[page.motor_sample].skinJ==0.,"fixed jet direction"):return
            page.heat_controls[0].pressed.emit()
            if not _ok(page.motor_report.heating[page.motor_sample].skinJ==close,"jet replay mismatch"):return
            page.height_controls[2].pressed.emit()
            if not _ok(page.exhaust.expansion>base_expansion,"ambient pressure ignored"):return
            page.motor_slider.value=roundf(.16*page.motor_slider.max_value)
            var sample:Array=page.curve.rows[int(page.motor_slider.value)]
            if not _ok(absf(pow(core.charge.scale.x,2.)-float(sample[2]))<.0001,"remaining volume mismatch"):return
            await probe.grab("armament-motor-high",3)
            page.height_controls[0].pressed.emit()
            page.motor_slider.value=roundf(.48*page.motor_slider.max_value)
            await probe.grab("armament-motor",3)
            page.motor_toggle.pressed.emit()
            if not _ok(page.motor_report.heating[page.motor_sample].riseK==0.,"failed ignition heated trial skin"):return
            if not _ok(not page.exhaust.visible and core.charge.scale.is_equal_approx(Vector3.ONE),"failed ignition residual"):return
            await probe.grab("armament-motor-fault",3)
            page.motor_toggle.pressed.emit()
            page.play_drive.pressed.emit()
            page._tick_drive(14.)
            if not _ok(not page.playing_drive and not page.exhaust.visible and not core.charge.visible and
                       page.motor_report.wallC[-1]>page.motor_report.ambientC,"spent inventory or cold nozzle"):return
            page.controls[2].pressed.emit()
            if not _ok(page.face_view and not page.drive_ground.visible,"drive leaked into sensor view"):return
            page.controls[0].pressed.emit()
            if not _ok(page.frame_half.is_equal_approx(full_size),"drive camera did not restore"):return
    if not _ok(original==app.selection,"catalogue changed current plan"):return
    h._navigate(6)
    for model in ["J-12","J-10A"]:
        h._select_model(model)
        var menu:=h.page.get_node("GunTab") as Button
        if not _ok(is_instance_valid(menu),"no gun ammunition page"):return
        menu.pressed.emit()
        var expected_belt:=[3,2] if model=="J-12" else [1]
        for i in expected_belt.size():
            var pick:=h.page.find_child("GunBelt"+str(i),true,false) as OptionButton
            if not _ok(is_instance_valid(pick) and pick.selected==0,"gun belt inherited from another aircraft"):return
            pick.select(expected_belt[i])
            pick.item_selected.emit(expected_belt[i])
        if not _ok(app.selection.get("gunBelts")==expected_belt,"gun choices missing from plan"):return
        await probe.grab("gun-belts-"+model,5)
        var inventory:=h.page.find_child("BeltInventory",true,false) as Label
        if not _ok(is_instance_valid(inventory) and inventory.is_visible_in_tree(),"missing belt inventory"):return
        var ammo_count:=0
        var projectile_kg:=0.
        for gun in h._stores_for(h.config).guns:
            ammo_count+=int(gun.rounds)
            projectile_kg+=float(gun.rounds)*float(gun.massKg)
        if not _ok(str(ammo_count) in inventory.text and "%.2f kg"%projectile_kg in inventory.text,
                   "stale ammunition totals"):return
        for line in inventory.text.split("\n"):
            var span:=inventory.get_theme_font("font").get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,
                inventory.get_theme_font_size("font_size"))
            if not _ok(span.x<=inventory.size.x,"truncated ammunition totals"):return
        print("BELT INVENTORY ",model," ",ammo_count," rounds %.2f kg"%projectile_kg)
        h.page.get_node("StationTab").pressed.emit()
    app.selection.assign(original)
    h.model=app.selection.aircraft
    print("Armament complete ",h.catalog.size()," installed, ",h.aircraft_options.size()," pilots, ",routes," station links")

func _says(root:Node,words:String)->bool:
    for item in root.find_children("*","Control",true,false):
        if item is OptionButton:
            for i in item.item_count:
                if words in item.get_item_text(i):return true
        elif "text" in item and words in str(item.text):return true
    return false
