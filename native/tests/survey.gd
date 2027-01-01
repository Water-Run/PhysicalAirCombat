# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://survey/preview.gd"
const GEO=preload("res://geo.gd")
const FLIGHT_MAPS=preload("res://map_packages.gd")
var failures:=0
var rendered:=false
var folder:=ProjectSettings.globalize_path("res://../build/survey")

func check(ok:bool,why:String)->void:
    if ok:return
    failures+=1
    push_error(why)

func photograph(label:String)->void:
    if not rendered:return
    for frame in 4:await RenderingServer.frame_post_draw
    var image:=root.get_texture().get_image()
    check(image.save_png(folder+"/"+label+".png")==OK,"screenshot "+label)

func _profiles(packages:Array)->void:
    const INFO=preload("res://map_info.gd")
    const UI=preload("res://ui_language.gd")
    var custom:={"id":"example","chart":{"west":179.,"east":-179.,"south":-1.,"north":1.}}
    check(absf(FLIGHT_MAPS.area_km2(custom)-49233.86)<1.,"dateline span")
    check(FLIGHT_MAPS.area_km2({})==0.,"missing area")
    check(INFO.describe(custom,"climate")==UI.text(INFO.CAPTIONS.unknown),"missing climate")
    custom.geography={"climate":{"en":"Marine","zh_CN":"海洋性气候"},"terrain":"Coast"}
    check(INFO.grouped(1000)=="1,000" and INFO.grouped(999)=="999","comma grouping")
    check(INFO.area(pack,"MiG-29A",0)=="1,642,009 km²","follow metric aircraft")
    check(INFO.area(pack,"F-15C",0)=="633,983 mi²","follow imperial aircraft")
    check(INFO.area(pack,"F-15C",1)==INFO.area(pack,"MiG-29A",0),"metric override")
    check(INFO.area(pack,"MiG-29A",2)==INFO.area(pack,"F-15C",0),"imperial override")
    var sample:={"chart":{"west":113.75,"east":125.,"south":21.,"north":29.}}
    check(INFO.area(sample,"F-20",1)=="1,005,617 km²" and INFO.area(sample,"F-20",2)=="388,271 mi²","chart area conversion")
    var lang:=UI.language
    UI.install("en")
    check(INFO.describe(custom,"climate")=="Marine" and INFO.describe(custom,"terrain")=="Coast","package profile")
    var maps:=packages+[pack]
    for tag in ["zh_CN","zh_TW","en","fr","de","ja","ko","ru","es"]:
        UI.install(tag)
        for map in maps:
            var card:=Control.new()
            var width:=350. if map.get("preview_only",false) else 418.
            INFO.panel(card,map,0.,0.,width)
            for id in ["MapArea","MapClimate","MapTerrain","MapExtent"]:
                var label:=card.get_node(id) as Label
                var need:=label.get_theme_font("font").get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.get_theme_font_size("font_size")).x
                check(need<=label.size.x+1.,tag+" "+map.id+" "+id+" overflow")
            card.free()
    UI.install(lang)

func _start()->void:
    var data:=ProjectSettings.globalize_path("res://../data")
    var before:=FLIGHT_MAPS.installed(data).duplicate(true)
    var original:=[GEO.atlas_west,GEO.chart_west,GEO.south,GEO.east,GEO.north]
    check(CATALOG.describe(data+"/development/missing").is_empty(),"missing map")
    super._start()
    if view==null or not view.loaded:return
    _profiles(before)
    rendered=DisplayServer.get_name()!="headless"
    if rendered:DirAccess.make_dir_recursive_absolute(folder)
    await process_frame
    var chart:=view.chart
    var sidebar:=page.get_node("Sidebar")
    check(sidebar.get_node("MapArea").text in ["1,642,009 km²","633,983 mi²"],"area")
    check(not sidebar.get_node("MapClimate").text.is_empty() and not sidebar.get_node("MapTerrain").text.is_empty(),"geography")
    check(not FLIGHT_MAPS.extent(pack).contains("开发预览"),"placeholder in extent")
    check(absf(FLIGHT_MAPS.area_km2(pack)-1642008.43)<1.,"area from projected perimeter")
    check(view.atlas.roads.pages.size()==pack.summary.road_pages,"index length")
    for i in view.atlas.roads.pages.size():
        check(not view.atlas.roads.lines(i).is_empty(),"empty page %d"%i)
    check(view.atlas.roads.cache.size()<=64 and view.atlas.roads.shards.held.size()<=4,"page cache bounds")
    check(view.scroll.get_child(0).get_child_count()==pack.sites.size(),"site buttons")
    check(sidebar.get_node("MapPlaces").get_child(0).get_child_count()==pack.airports.size(),"airport rows")
    check(sidebar.get_node("MapExtent").text.contains("°"),"geographic extent")
    await photograph("overview")
    sidebar.find_child("Place_UGTB",true,false).pressed.emit()
    sidebar.get_node("MapPartTour").pressed.emit()
    check(is_instance_valid(view.orbit) and not view.orbit.district,"airport tour")
    await photograph("airport")
    view.back_to_chart()
    chart.show_all()
    var anchor:=chart.size*Vector2(.57,.42)
    var at:=chart.location(anchor)
    chart.zoom_at(anchor,12.)
    check(at.distance_to(chart.location(anchor))<.5,"zoom moved anchor")
    var focus:Array=pack.summary.markers.tbilisi
    chart.move_to(Vector2(focus[0],focus[1]))
    await photograph("roads")
    view._roads()
    check(not chart.network,"hide roads")
    view._roads()
    chart.show_all()
    if rendered:
        await RenderingServer.frame_post_draw
        var click:=InputEventMouseButton.new()
        click.position=chart.screen(Vector2(focus[0],focus[1]))
        click.button_index=MOUSE_BUTTON_LEFT
        click.pressed=true
        root.push_input(click,true)
        click.pressed=false
        root.push_input(click,true)
        check(view.selected>=0 and pack.sites[view.selected].id=="tbilisi","chart marker hit")
        view.back_to_chart()
        await process_frame
    for p in [Vector2(-480000,198000),Vector2(0,-230000),Vector2(667000,-155000),Vector2(1060000,-120000)]:
        check(chart.location(chart.screen(p)).distance_to(p)<.5,"projection")
        chart.inspect.emit(p)
        check(is_instance_valid(view.orbit) and view.orbit.viewport.has_node("Terrain"),"terrain "+str(p))
        if p.x==667000:await photograph("mountains")
        if p.x==-480000:await photograph("west")
        view.back_to_chart()
        await process_frame
    for site in pack.sites:
        var xy:Array=pack.summary.markers[site.id]
        var expected:=Vector2(site.lon,site.lat)
        check(view.atlas.geographic(Vector2(xy[0],xy[1])).distance_to(expected)<.00005,"coordinates "+site.id)
        var button:=page.find_child("Site_"+site.id,true,false) as Button
        button.pressed.emit()
        var scene:=view.orbit
        if not is_instance_valid(scene):
            check(false,"reading "+site.id)
            continue
        var building:=scene.viewport.get_node("landmark") as MeshInstance3D
        var box:=building.get_aabb()
        var d:Dictionary=view.atlas.districts[site.id]
        check(box.size.y>=site.height*.85 and absf(box.end.y-d.base-site.height)<4,"height "+site.id)
        check(scene.heights[scene.heights.size()>>1]==d.base,"foundation "+site.id)
        check(scene.viewport.has_node("blocks") and scene.viewport.own_world_3d,"district "+site.id)
        check(view.selected>=0 and not chart.visible,"entered "+site.id)
        if site.id in ["akkerman","chisinau","odesa","istanbul","sochi","batumi","tbilisi","kerch","yalta"]:
            await photograph(site.id)
        view.get_node("BackToChart").pressed.emit()
        await process_frame
        check(chart.visible and view.selected==-1 and not is_instance_valid(scene),"release "+site.id)
    check(original==[GEO.atlas_west,GEO.chart_west,GEO.south,GEO.east,GEO.north],"altered flight frame")
    check(before==FLIGHT_MAPS.installed(data),"altered flight catalogue")
    print("Survey: ",view.atlas.roads.pages.size()," road pages, ",pack.sites.size()," districts, ",failures," failures")
    quit(1 if failures else 0)
