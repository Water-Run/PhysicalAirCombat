# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const VIEW=preload("res://navmap.gd")
const GEO=preload("res://geo.gd")
const NAMES=preload("res://designations.gd")
const LAYERS=preload("res://chart_overlays.gd")
var chart:=VIEW.new()
var geo:=GEO.new()
var failed:=false
var source:=""

func _initialize()->void:
    call_deferred("run")

func expect(ok:bool,why:String)->void:
    if not ok:
        failed=true
        push_error(why)

func view(tag:String,span:float,frame_size:Vector2)->void:
    chart.size=frame_size
    if span==0.:
        chart.show_all()
    else:
        chart.span=span
        chart.recenter()
    await settle()
    for i in 3:await process_frame
    if DisplayServer.get_name()!="headless":
        for i in 3:await RenderingServer.frame_post_draw
        var folder:=ProjectSettings.globalize_path("res://../build/pictures/chart/")
        DirAccess.make_dir_recursive_absolute(folder)
        root.get_texture().get_image().get_region(Rect2i(Vector2i.ZERO,Vector2i(frame_size))).save_png(folder+tag+".png")
        var major:="河源市" if tag.begins_with("heyuan") else "深圳市" if tag.begins_with("shenzhen") else "福州市"
        expect(chart.overlay.drawn.has(LAYERS.display_name(major)),"missing major city at "+tag)
        print(tag," names ",chart.overlay.visible_labels," labels ",chart.overlay.drawn.keys().slice(0,10))
        if span==0.:
            expect(Rect2(Vector2.ZERO,frame_size).encloses(chart.frame_rect.grow(21.)),"overview clipped")
            expect(chart.overlay.drawn.has("台北市"),"missing regional city")
            for rect:Rect2 in chart.overlay.drawn.values():
                expect(chart.frame_rect.encloses(rect),"label over north/south scale at "+tag)
    print("scale ",tag," ",chart.span," origin ",chart.center)

func settle()->void:
    var until:=Time.get_ticks_msec()+15000
    while not chart.transport_ready() and Time.get_ticks_msec()<until:await process_frame
    expect(chart.transport_ready(),"chart loading timed out")

func run()->void:
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
    for label in LAYERS.PREVIEW:
        var rows:Array=LAYERS.PREVIEW[label]
        for locale in ["en","ja","ko","fr","es","de","ru"]:
            NAMES.configure({"language":locale})
            var variants:Dictionary=rows[0][2]
            expect(LAYERS.display_name(label)==variants.get(locale,variants.get("en")),"early name preview "+label)
    NAMES.configure({"language":"zh_CN"})
    var folder:="civil-lab/data" if OS.get_cmdline_user_args().has("candidate") else "data"
    source=ProjectSettings.globalize_path("res://../"+folder)
    var atlas:RefCounted=ClassDB.instantiate("FlightAtlas")
    if not atlas.open(source):quit(2);return
    var image:=GEO.overview_image(atlas.overview(),GEO.atlas_cells(source))
    root.add_child(chart)
    chart.embedded=true
    chart.size=Vector2(1120.,680.)
    geo.set_origin([26.077495,119.291821,0.])
    chart.source_root=source
    chart.open(ImageTexture.create_from_image(image),JSON.parse_string(FileAccess.get_file_as_string(source+"/airfields.json")),geo)
    chart.enable_overlays()
    LAYERS.configure({"places":true,"stations":true})
    chart.sync({"state":{},"atlas_only":true,"selected_runway":0})
    await settle()
    expect(chart.chart.get_shader_parameter("has_relief")==true,"relief missing")
    for code in ["1729A","199","7","F109","GMB81","43M","QZJ2","JJG5","65-A","无名岛JJG5","無名島QZJ2","32A Green Minibus","route F512","Bus 52"]:
        expect(LAYERS.is_short_code(code),"bare route identifier "+code)
    for label in ["3号航站楼","Taipei","虹桥2号航站楼","West Kowloon","D2 Place ONE","Terminal 2","南平北","出口 5A"]:
        expect(not LAYERS.is_short_code(label),"valid label "+label)
    if FileAccess.file_exists(source+"/city/place-supplement.json"):
        expect(LAYERS.display_name("綠島",22.660311,121.489805)=="绿岛","island script")
        for label in ["香港島","北竿島","石垣島","綠島","連江縣","鼓浪屿"]:
            var found:=false
            for key:Vector3i in LAYERS.catalogue:
                if key.x<=5 and LAYERS.catalogue[key].any(func(site):return site[3]==label):
                    found=true
                    break
            expect(found,"supplement "+label)
    await view("whole",0.,Vector2(1120.,680.))
    await view("narrow",0.,Vector2(372.,512.))
    await view("district",212000.,Vector2(1120.,680.))
    await view("city",61800.,Vector2(1120.,680.))
    await view("close",21500.,Vector2(1120.,680.))
    expect(not chart.layer_keys.has("metro") and not chart.layer_keys.has("aircraft"),"terrain menu contains irrelevant controls")
    chart.layer(5)
    expect(chart.LAYERS.size()==6,"transport types leaked into base layers")
    for k in ["metro","hsr","motorways","arterials","brt"]:
        expect(k in chart.layer_keys,"missing transport layer "+k)
    chart._select_option(chart.layer_keys.find("metro"))
    expect(not LAYERS.flags.metro and LAYERS.flags.hsr,"metro changed high speed rail")
    chart._select_option(chart.layer_keys.find("metro"))
    NAMES.locale="zh_CN"
    expect(LAYERS.display_name("臺北市 桃園市 嘉義市 臺灣")=="台北市 桃园市 嘉义市 台湾","simplified regional labels")
    NAMES.locale="zh_TW"
    expect(LAYERS.display_name("台中市 台湾 厦门市")=="臺中市 臺灣 廈門市","traditional regional labels")
    await view("strait",530000.,Vector2(1120.,680.))
    if DisplayServer.get_name()!="headless":expect(chart.overlay.drawn.has("臺北市"),"missing traditional city")
    NAMES.configure({"language":"zh_CN","localized_names":false})
    expect(not NAMES.local_place_names,"old settings must default to UI language")
    for language in ["en","fr","de","ja","ko","ru","es"]:
        NAMES.configure({"language":language})
        var taipei:String={"en":"Taipei","fr":"Taipei","de":"Taipeh","ja":"台北市","ko":"타이베이시","ru":"Тайбэй","es":"Taipéi"}[language]
        expect(LAYERS.display_name("臺北市",25.03752,121.56368)==taipei,"localized map "+language)
        if language in ["en","ko","ja","ru"]:await view("labels-"+language,530000.,Vector2(1120.,680.))
    NAMES.configure({"language":"zh_CN","localized_names":false})
    await view("simplified",530000.,Vector2(1120.,680.))
    if DisplayServer.get_name()!="headless":expect(chart.overlay.drawn.has("台北市"),"aircraft labels affected places")
    NAMES.configure({"language":"zh_CN","local_place_names":true})
    expect(LAYERS.display_name("臺北市 桃園市 厦门市")=="臺北市 桃園市 厦门市","local names changed")
    await view("local",530000.,Vector2(1120.,680.))
    if DisplayServer.get_name()!="headless":expect(chart.overlay.drawn.has("臺北市"),"local spelling not applied")
    NAMES.configure({"language":"zh_CN","local_place_names":false})
    await view("regional",420000.,Vector2(1120.,680.))
    chart.layer(0)
    await view("close_after",21500.,Vector2(1120.,680.))
    var before:=LAYERS.flags.duplicate()
    chart._show_overlays()
    await process_frame
    var button:=InputEventMouseButton.new()
    button.button_index=MOUSE_BUTTON_RIGHT
    button.pressed=true
    chart._popup_input(button)
    expect(not chart.popup.visible and LAYERS.flags==before,"menu close changed a layer")
    var pan:=InputEventMouseMotion.new()
    pan.relative=Vector2(35.,11.)
    pan.button_mask=MOUSE_BUTTON_MASK_RIGHT
    chart._gui_input(pan)
    expect(chart.offset==pan.relative,"right map pan")
    pan.button_mask=MOUSE_BUTTON_MASK_LEFT
    chart._gui_input(pan)
    expect(chart.offset==pan.relative*2.,"left map pan")
    chart.zoom_at(200.,Vector2(24.,32.))
    expect(chart.overview and absf(chart.location_at(chart._paper().get_center())[1]-(GEO.chart_west+GEO.east)*.5)<.0001,"zoom did not fit")
    if GEO.chart_west<115.:
        var width:float=(114.+14./60.-GEO.chart_west)*geo.east_scale
        var map:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(source+"/strait.json"))
        expect(GEO.chart_west==float(map.chart_bounds_deg.west) and width>30000.,"western margin")
        geo.set_origin([23.746777,114.695448,0.])
        chart.layer(5)
        await view("heyuan-transport",196000.,Vector2(1190.,690.))
        var region:=Image.load_from_file(source+"/surface/strait.webp")
        expect(region!=null and region.get_size()==GEO.atlas_cells(source).size*500,"regional satellite image")
        region.generate_mipmaps()
        VIEW.install_satellite(region)
        chart.chart.set_shader_parameter("regional",VIEW.satellite)
        chart.chart.set_shader_parameter("has_region",true)
        chart.layer(1)
        await view("heyuan-satellite",196000.,Vector2(1190.,690.))
        geo.set_origin([22.516,114.18,0.])
        chart.layer(5)
        await view("shenzhen-transport",96000.,Vector2(1190.,690.))
        geo.set_origin([26.077495,119.291821,0.])
        await view("west-full",0.,Vector2(1190.,690.))
    print("Chart dimensions ",VIEW.edge_lengths()," passed ",not failed)
    quit(1 if failed else 0)
