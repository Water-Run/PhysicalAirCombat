# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const MISSION:=["自由飞行","冷舱启动","跑道起飞","进近着陆","编队飞行","空中拦截","对地训练","受损返航","双机对抗"]
const WEATHER:=["晴空","疏云","阴天","阵雨"]
const STORES:=["混合训练挂载","近程训练挂载","对地训练挂载","无外挂"]
const FIGHTERS:=["F-20","MiG-29A","F-15C","J-7G","J-10A"]
const CARD=preload("res://module_card.gd")
const ILLUSTRATION=preload("res://scenery_mark.gd")
const TABS:=["开始","联机","组件","设置","手册","场景","配置"]
const PLACES:=[["福州 · 闽江",26.042,119.302,870.],["长乐 · 海岸",25.942,119.672,1260.],
    ["永泰 · 大樟溪",25.858,118.93,1460.],["平潭 · 海峡",25.507,119.79,1600.],
    ["台北 · 盆地",25.08,121.515,1760.],["玉山 · 山脉",23.51,120.91,4720.]]
var bay:SubViewport
var location:=""
var forecast:=""
var time_of_day:=12.
var site_index:=0
var preview_axes:=Vector3.ZERO
const VIEW:=["外观","座舱","仪表","正上","正侧","正前"]
signal launch
signal soundtrack(key:String)
var map_selected:=false
signal connect_room(url:String,key:String,role:String,seat:int,callsign:String)
signal preview(model:String,view:int)
signal settings_changed
signal configure_inputs
signal leave
signal notice(text:String)
var config:Dictionary
var preferences:Dictionary
var fields:Array
var catalog:Array=["F-20","MiG-29A","F-5E"]
var section:=0
var display:=0
var model:="F-20"
var width_:=488.
var side:=0.
var ready_ui:=false
var charts:Dictionary={}
var aircraft_options:Array=[]
var music_cache:=.25
var connection:={"url":"ws://127.0.0.1:8777","key":"","role":"pilot","slot":0,"name":"Pilot"}
var page:Control
var view_area:Control
var note:Label
var primary:Button
var drag:=false
var drag_delta:=Vector2.ZERO
var wheel:=0.
var closing:=false

func setup(mission:Dictionary,options:Dictionary,runways:Array,models:Array)->void:
    config=mission
    preferences=options
    fields=runways
    catalog=models
    for id in FIGHTERS:
        if id in catalog and ResourceLoader.exists("res://generated/"+id+".pit.scn"):
            aircraft_options.append(id)
    theme=C.theme()
    model=config.aircraft
    section=0
    ready_ui=true
    resized.connect(redraw_page)
    redraw_page()

func _shade(x:float,y:float,w:float,h:float,front:Color,end:Color,vertical:bool)->void:
    var fade:=GradientTexture2D.new()
    fade.gradient=Gradient.new()
    fade.gradient.colors=PackedColorArray([front,end])
    fade.fill_from=Vector2.ZERO
    fade.fill_to=Vector2.DOWN if vertical else Vector2.RIGHT
    fade.width=8 if vertical else 512
    fade.height=512 if vertical else 8
    var box:=TextureRect.new()
    box.texture=fade
    box.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    box.mouse_filter=MOUSE_FILTER_IGNORE
    C.place(page,box,x,y,w,h)

func _navigate(index:int)->void:
    if index==section:return
    section=index
    if section!=2:
        display=0
        model=config.aircraft
    redraw_page()
    preview.emit(model,display)

func _select_model(id:String)->void:
    map_selected=id=="strait"
    if map_selected:
        redraw_page()
        soundtrack.emit("strait")
        return
    model=id
    if section==0 or section==6:config.aircraft=id
    if not id in FIGHTERS:display=0
    redraw_page()
    preview.emit(model,display)

func _select_view(index:int)->void:
    display=index
    redraw_page()
    preview.emit(model,display)

func _title(value:String,x:float,y:float,w:float) -> void:
    C.label(page,value,x,y,w,48,32,C.INK,1)

func _field_title(value:String,x:float,y:float,w:float) -> void:
    C.label(page,value,x,y,w,25,16,Color("c6cbd2"))

func _settings_line(label_:String,key:String,y:float)->void:
    var x:=side+34.
    C.label(page,label_,x,y,width_-165.,51,18)
    var enabled:=bool(preferences[key])
    var switch:=C.button(page,"已启用" if enabled else "关闭",size.x-150.,y+6,118.,39.,
        func():preferences[key]=not bool(preferences[key]);settings_changed.emit();redraw_page(),
        "active" if enabled else "default","checkmark" if enabled else "",16)
    switch.tooltip_text=label_
    C.divider(page,x,y+52.,width_-68.)

func _flight() -> void:
    var x:=side+32.
    var w:=width_-64.
    _title("飞行计划",x,88,w)
    _field_title("驾驶机型",x,161.,w)
    C.field(page,aircraft_options,aircraft_options.find(config.aircraft),x,192.,w,52.,
        func(i):_select_model(aircraft_options[i]))
    _field_title("任务",x,268.,w)
    C.field(page,MISSION,int(config.scenario),x,300.,w,48.,func(i):config.scenario=i;redraw_page())
    _field_title("起降机场",x,370.,w)
    var names:=[]
    for r in fields:
        names.append("%s     %s   /   %s"%[r.name,r.id,r.end])
    C.field(page,names,int(config.runway),x,401.,w,48.,func(i):config.runway=i;redraw_page())
    var half:=(w-14.)*.5
    _field_title("天气",x,470.,half)
    _field_title("当地时间",x+half+14.,470.,half)
    C.field(page,WEATHER,int(config.weather),x,501.,half,48.,func(i):config.weather=i;preview.emit(model,display))
    var hours:=[]
    for k in 48:hours.append("%02d:%02d"%[k/2,30*(k%2)])
    C.field(page,hours,int(config.hour*2),x+half+14.,501.,half,48.,func(i):config.hour=float(i)*.5;preview.emit(model,display))
    _field_title("挂载",x,571.,w*.667)
    _field_title("燃油",x+w*.7,571.,w*.3)
    C.field(page,STORES,int(config.loadout),x,602.,w*.7-13.,48.,func(i):config.loadout=i;preview.emit(model,display))
    C.field(page,["25 %","50 %","75 %","100 %"],roundi(config.fuel*4.)-1,
        x+w*.7,602.,w*.3,48.,func(i):config.fuel=.25*(i+1))
    if int(config.scenario) in [4,5,8]:
        _field_title("僚机" if int(config.scenario)!=8 else "对手",x,668.,half)
        _field_title("对手" if int(config.scenario)==5 else "编队二号" if int(config.scenario)==4 else "飞控",x+half+14,668,half)
        if int(config.scenario)==8:
            C.field(page,catalog,catalog.find(config.opponent),x,698.,half,46.,func(i):config.opponent=catalog[i])
            C.field(page,["键鼠辅助","直接操纵"],0 if config.assist else 1,x+half+14,698.,half,46.,func(i):config.assist=i==0)
        else:
            C.field(page,catalog,catalog.find(config.wingman),x,698.,half,46.,func(i):config.wingman=catalog[i])
            C.field(page,catalog,catalog.find(config.opponent),x+half+14.,698.,half,46.,func(i):config.opponent=catalog[i])
    else:
        C.label(page,"键鼠飞行辅助",x,672.,w-152.,44.,17)
        C.button(page,"已启用" if config.assist else "关闭",x+w-133.,674.,133.,42.,
            func():config.assist=not config.assist;redraw_page(),"active" if config.assist else "default",
            "checkmark" if config.assist else "",16)
    var field:Dictionary=fields[int(config.runway)]
    C.divider(page,side,size.y-139.,width_)
    var desc:="RWY %s    %d m    %03d°    ELEV %d m"%[field.end,field.length,field.heading,field.alt]
    C.label(page,desc,x,size.y-132.,w,47,16,C.MUTED,2)
    primary=C.button(page,"开始飞行",side,size.y-76.,width_,76.,func():launch.emit(),"primary","arrow--right",23)
    _call_to_action(primary)

func _call_to_action(b:Button)->void:
    b.set_meta("cue","confirm" if section<=2 else "return")
    b.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    b.alignment=HORIZONTAL_ALIGNMENT_LEFT
    b.add_theme_constant_override("icon_max_width",28)
    for key in ["normal","hover","pressed"]:
        var s:StyleBoxFlat=b.get_theme_stylebox(key).duplicate()
        s.content_margin_left=32.
        s.content_margin_right=30.
        b.add_theme_stylebox_override(key,s)

func _settings()->void:
    var x:=side+32.
    var w:=width_-64.
    _title("模拟设置",x,88,w)
    _field_title("画面质量",x,162.,w*.48)
    C.field(page,["移动端","性能","高画质","精细体积云"],int(preferences.quality),x,194.,w*.48,48.,
        func(i):preferences.quality=i;settings_changed.emit())
    _field_title("解体阈值  kJ/kg",x+w*.52,162.,w*.48)
    var thresholds:=[1.25,2.65,5.,9.,16.]
    C.field(page,["1.25","2.65  默认","5.00","9.00","16.00"],thresholds.find(float(preferences.breakup_kj_kg)),
        x+w*.52,194.,w*.48,48.,func(i):preferences.breakup_kj_kg=thresholds[i];settings_changed.emit())
    _field_title("三维渲染比例",x,265,w)
    C.field(page,["67 %","80 %","90 %","100 %","115 %"],[.67,.8,.9,1.,1.15].find(float(preferences.resolution)),x,296,w,48,
        func(i):preferences.resolution=[.67,.8,.9,1.,1.15][i];settings_changed.emit())
    _settings_line("时间抗锯齿","taa",365.)
    _settings_line("显示操纵轴","axes",418.)
    _settings_line("座舱振动与过载位移","head_motion",471.)
    _settings_line("陀螺仪操纵","gyro",524.)
    _settings_line("触屏控制面板","touch",577.)
    _field_title("座舱垂直视场角",x,652,w*.472)
    _field_title("模拟声场",x+w*.52,652,w*.48)
    C.field(page,["52°","58°","64°","70°","78°"],[52.,58.,64.,70.,78.].find(float(preferences.fov)),
        x,683.,w*.48,48.,func(i):preferences.fov=[52.,58.,64.,70.,78.][i];settings_changed.emit())
    C.field(page,["静音","25 %","50 %","75 %","100 %"],roundi(preferences.volume*4.),
        x+w*.52,683.,w*.48,48.,func(i):preferences.volume=i*.25;settings_changed.emit())
    _field_title("主题音乐",x,739.,w*.48)
    _field_title("界面提示音",x+w*.52,739.,w*.48)
    for i in 2:
        var what:=str("bgm" if i==0 else "ui_gain")
        C.field(page,["静音","25 %","50 %","75 %","100 %"],roundi(preferences[what]*4.),
            x+w*.52*i,768.,w*.48,42.,func(v):preferences[what]=v*.25;settings_changed.emit())
    primary=C.button(page,"返回飞行计划",side,size.y-76,width_,76,_navigate.bind(0),"primary","arrow--right",22)
    _call_to_action(primary)

func _network()->void:
    var x:=side+32.
    var w:=width_-64.
    _title("连接服务器",x,88,w)
    C.label(page,"输入房间地址和对应角色的访问密钥。",x,150,w,30,17,C.MUTED)
    for i in 3:
        var y:=213.+112.*i
        var key:String=["url","name","key"][i]
        _field_title(["服务器地址","呼号","访问密钥"][i],x,y,w)
        var field:=LineEdit.new()
        field.secret=i==2
        field.placeholder_text=["wss://","Pilot","密钥仅在本次连接使用"][i]
        field.text=connection[key]
        field.max_length=192 if i!=1 else 40
        field.text_changed.connect(func(v):connection[key]=v)
        C.place(page,field,x,y+33.,w,51.)
    var half:=(w-16.)*.5
    _field_title("身份",x,557.,half)
    _field_title("座位",x+half+16.,557.,half)
    C.field(page,["飞行员","观察员"],0 if connection.role=="pilot" else 1,x,588.,half,48.,
        func(i):connection.role=["pilot","watch"][i])
    C.field(page,["01","02","03","04","05","06","07","08"],int(connection.slot),x+half+16.,588.,half,48.,
        func(i):connection.slot=i)
    var hint:=C.label(page,"本机房间可使用 ws://127.0.0.1:8777。连接远程服务器时请使用 wss://。",x,659,w,92,17,C.MUTED)
    hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    primary=C.button(page,"加入房间",side,size.y-76.,width_,76.,_join,"primary","connection-signal",22)
    _call_to_action(primary)

func _join()->void:
    var url:String=connection.url.strip_edges()
    if connection.key.is_empty():
        notice.emit("请填写房间访问密钥")
        return
    if not url.begins_with("wss://") and url.get_slice("/",2).get_slice(":",0) not in ["127.0.0.1","localhost"]:
        notice.emit("远程地址需使用 wss://")
        return
    connect_room.emit(url,connection.key,connection.role,int(connection.slot),connection.name)
    connection.key=""

func _hangar()->void:
    var x:=side+32.
    var w:=width_-64.
    _title("组件",x,88,w)
    C.label(page,"%02d   /   已装载机型"%catalog.size(),x,158,w,30,16,C.MUTED,2)
    var scroll:=ScrollContainer.new()
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(page,scroll,x,204.,w,size.y-506.)
    var list:=VBoxContainer.new()
    list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    list.add_theme_constant_override("separation",2)
    scroll.add_child(list)
    for name_ in catalog:
        var b:=C.button(list,("%s    %s"%[name_,"  " if name_ in FIGHTERS else "AI"]),0,0,w,51.,
            _select_model.bind(name_),"selected" if name_==model else "default",
            "checkmark" if name_==model else "plane",17)
        b.custom_minimum_size.y=52.
        b.alignment=HORIZONTAL_ALIGNMENT_LEFT
        b.add_theme_font_override("font",C.font(2))
    _field_title("查看视角",x,size.y-276.,w)
    for i in VIEW.size():
        var btn:=C.button(page,VIEW[i],x+(i%3)*(w+3.)/3.,size.y-241.+(i/3)*51.,
             (w-6.)/3.,48.,_select_view.bind(i),"active" if i==display else "default","",17)
        btn.disabled=i in [1,2] and model not in FIGHTERS
    C.label(page,"在模型区域拖动旋转，滚轮调整距离。",x,size.y-130.,w,37,16,C.MUTED)
    primary=C.button(page,"选择这架飞机" if model in FIGHTERS else "返回飞行计划",side,size.y-76.,width_,76.,
        func():
            if model in FIGHTERS:config.aircraft=model
            _navigate(0),
        "primary","arrow--right",22)
    _call_to_action(primary)

func _guide()->void:
    var x:=side+32.
    var w:=width_-64.
    _title("操纵指南",x,88,w)
    var details:= [
        ["机动",""],["俯仰 / 横滚","A S  /  Q E"],["方向舵 / 轮刹","W D   /   V"],
        ["增减油门","PgUp · PgDn / Z · X"],["慢车 / 军推 / 加力","0  /  8  /  9"],
        ["键鼠辅助 / 平飞","Ctrl+U / Shift+A"],["俯仰配平","[   ]   Backspace"],
        ["地面操作",""],["电源 / 座舱盖","Y  /  K"],["自动启动 / 关车","Home  /  End"],
        ["左发 / 右发","Shift + 1 / 2"],["驻车 / 起落架","H  /  G"],
        ["襟翼 / 减速板","F  /  B"],["灭火 / 弹射","Ctrl + 1 / 2  /  E"],
        ["航电与训练",""],["主模式","1  –  7"],["导航点 / 返航","N  /  Ctrl+I"],["雷达 / 锁定","R  /  Enter"],
        ["切换航迹 / 挂载","Tab  /  C"],["总保险 / 发射","Shift+S  /  Space"],["热焰弹 / 箔条","Alt+D / Ctrl+D"],
        ["抛弃外挂","Ctrl + J"],["观察和界面",""],["座舱 / 尾随 / 环视","F1   F2   F3"],
        ["飞越 / 仪表 / 友机","F4   F5   F6"],["平移视线 / 缩放","右键拖动 / 滚轮"],["控制面板 / 地图","\\  /  F10"],
        ["全屏 / 操纵轴","F11  /  F12"],["界面显隐 / 截图","F9  /  F8"],["鼠标操纵 / 回中","J  /  Num 5"],
        ["暂停","Esc  /  P"],["手柄",""],["飞行 / 视线","左摇杆 / 右摇杆"],["方向舵 / 油门","肩键 / 十字键上下"],
        ["发射 / 轮刹","RT  /  LT"],["锁定 / 热焰弹","A  /  B"],["切换挂载 / 航迹","X  /  Y"],
        ["起落架 / 襟翼","十字键左右"],["暂停 / 视角","Start / Back"]]
    var scroll:=ScrollContainer.new()
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(page,scroll,x,155.,w,size.y-257.)
    var body:=Control.new()
    body.custom_minimum_size=Vector2(w-18.,details.size()*44.)
    scroll.add_child(body)
    var previous:=.0
    for pair in details:
        var header:bool=pair[1]==""
        C.label(body,pair[0],0.,previous,w*.55,43.,17,C.PALE if header else C.INK,1 if header else 0)
        if not header:
            var caption:=C.label(body,pair[1],w*.421,previous,w*.525,43.,16,C.INK,2)
            caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            C.divider(body,0.,previous+43.,w-26.,1.,Color("35373c"))
        previous+=44.
    primary=C.button(page,"返回飞行计划",side,size.y-76.,width_,76.,_navigate.bind(0),"primary","arrow--right",22)
    _call_to_action(primary)

func _view_input(event:InputEvent)->void:
    if event is InputEventMouseButton:
        if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
            drag=event.pressed
            if drag:view_area.mouse_default_cursor_shape=Control.CURSOR_DRAG
            else:view_area.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
        elif event.pressed:
            if event.button_index==MOUSE_BUTTON_WHEEL_DOWN:wheel+=1.
            if event.button_index==MOUSE_BUTTON_WHEEL_UP:wheel-=1.
    if event is InputEventMouseMotion and drag:drag_delta+=event.relative
    if event is InputEventScreenDrag:drag_delta+=event.relative

func _toggle_music()->void:
    if preferences.bgm>.001:
        music_cache=preferences.bgm
        preferences.bgm=0.
    else:preferences.bgm=music_cache
    settings_changed.emit()
    redraw_page()

func _hero()->void:
    if section in [2,6]:
        var display_bay:=TextureRect.new()
        display_bay.texture=bay.get_texture()
        display_bay.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        display_bay.mouse_filter=MOUSE_FILTER_IGNORE
        C.place(page,display_bay,0.,64.,side,size.y-64.)
        bay.resize_for(Vector2(side,size.y-64.)*get_viewport().get_visible_rect().size.x/size.x)
        if display not in [1,2]:
            _shade(0,size.y-246.,side,246.,Color("060a0f00"),Color("05090ef1"),true)
            C.label(page,model,45.,size.y-147.,side-90.,83.,58,C.INK,1)
            C.label(page,"飞行员座舱" if model in FIGHTERS else "AI 机型",49.,size.y-59.,410.,33.,18,C.MUTED)
        return
    if section==0:
        var cover:=CARD.new()
        cover.catalog=charts
        C.place(page,cover,0.,64.,side,size.y-64.)
        cover.setup(model,charts.get(model,{}),aircraft_options,false,_select_model,_toggle_music,preferences.bgm)
        var choose:=C.button(page,"海峡两岸",32.,139.,164.,49.,func():
            preferences.scene_location=(site_index+1)%PLACES.size()+1
            soundtrack.emit("strait")
            settings_changed.emit(),"dark","map",17)
        choose.tooltip_text="切换地形预览点"
        C.label(page,"%s   /   %s   %02d:%02d"%[location,forecast,int(time_of_day),int(fmod(time_of_day,1.)*60.)],
            34.,194.,470.,35.,16,C.INK)
        return
    C.divider(page,0.,64.,size.x,size.y-64.,Color("101318"))
    if section==4:
        C.label(page,"快速入门",63.,117.,654.,62.,36.,C.INK,1)
        var steps:=[
            ["选择飞行任务","选择飞机和起降机场。自由飞行直接从空中开始，冷舱启动从断电状态开始。"],
            ["启动与滑行","Home 启动，H 释放驻车，Page Up / Down 或 Z / X 调整油门。"],
            ["空中操纵","Q / E 控制滚转，W / D 控制方向舵，A / S 控制俯仰。可使用方向键。"],
            ["按需显示界面","飞行内按 F9 切换辅助界面，F12 切换操纵轴，反斜杠打开控制面板。触屏双击显示。"]]
        for i in steps.size():
            var y:=216.+134.*i
            C.label(page,"%02d"%(i+1),64.,y,81.,46.,21,C.PALE,2)
            C.label(page,steps[i][0],134.,y,side-201.,47.,22,C.INK,1)
            var brief:=C.label(page,steps[i][1],134.,y+44.,side-215.,62.,18,C.MUTED)
            brief.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
            C.divider(page,65.,y+118.,side-125.)
        C.button(page,"外设与按键",64.,size.y-103.,231.,57.,func():configure_inputs.emit(),"primary","settings--adjust")
    elif section in [1,3]:
        var diagram:=ILLUSTRATION.new()
        diagram.tab=section
        diagram.scale_value=preferences.resolution
        C.place(page,diagram,48.,192.,side-96.,size.y-335.)
        C.label(page,"联机大厅" if section==1 else "画面与声音",57.,95.,side-124.,77.,37,C.INK,1)
        var note_text:="房间由服务器同步飞行状态。飞行员可以接管 Agent 驾驶的座位。" if section==1 else RenderingServer.get_video_adapter_name()
        C.label(page,note_text,61.,size.y-104.,side-92.,46.,17,C.MUTED,2)
        C.label(page,"WEBSOCKET   /   120 HZ" if section==1 else "VULKAN   /   "+RenderingServer.get_current_rendering_method().to_upper(),
            61.,size.y-60.,side-95.,36.,15,C.PALE,2)
        if section==3:
            C.button(page,"外设与按键",side-282.,110.,224.,51.,func():configure_inputs.emit(),"primary","settings--adjust",17)
            var sites:=["随机"]
            for place in PLACES:sites.append(place[0])
            _field_title("主页位置",66.,size.y-225.,245.)
            _field_title("主页天气",342.,size.y-225.,191.)
            _field_title("主页时刻",548.,size.y-225.,191.)
            C.field(page,sites,preferences.scene_location,66.,size.y-190.,260.,46.,func(i):preferences.scene_location=i;settings_changed.emit())
            C.field(page,["随机"]+WEATHER,preferences.scene_weather,342.,size.y-190.,190.,46.,func(i):preferences.scene_weather=i;settings_changed.emit())
            C.field(page,["随机","06:30","09:30","12:00","15:00","17:30","20:00"],preferences.scene_hour,
                548.,size.y-190.,180.,46.,func(i):preferences.scene_hour=i;settings_changed.emit())

func redraw_page()->void:
    if not ready_ui or size.x<430. or size.y<320.:return
    if page!=null:
        remove_child(page)
        page.queue_free()
    drag=false
    page=Control.new()
    C.full(self,page)
    width_=clampf(size.x*.312,482.,578.)
    side=size.x-width_
    view_area=Control.new()
    view_area.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    view_area.gui_input.connect(_view_input)
    C.place(page,view_area,0.,64.,side,size.y-64.)
    _hero()
    C.divider(page,side,62.,width_,size.y-62.,Color("17191dfb"))
    C.divider(page,side,64.,1.,size.y-64.,Color("ffffff17"))
    C.divider(page,0.,.0,size.x,64.,C.BASE)
    C.divider(page,0.,63.,size.x,1.,Color("41454c"))
    var brand:=TextureRect.new()
    brand.texture=preload("res://aircombat.svg")
    brand.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    brand.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    C.place(page,brand,26.,14.,38.,38.)
    C.label(page,"AirCombat",78.,7.,163.,48.,26,C.INK,1)
    C.divider(page,243.,18.,1.,27.,Color("515256"))
    var dx:=268.
    for i in [0,6,5,1,2,4,3]:
        var w:=117.
        if i==4:dx=size.x-350.
        var b:=C.button(page,TABS[i],dx,0.,w,63.,_navigate.bind(i),"nav" if section==i else "ghost",
            ["plane","user--multiple","cube","settings","help","map","settings--adjust"][i],18)
        b.name="tab_"+str(i)
        dx+=w
    var close:=C.button(page,"退出",size.x-116.,0.,116.,63.,func():leave.emit(),"ghost","close",18)
    close.tooltip_text="退出模拟器"
    match section:
        0:_flight()
        1:_network()
        2:_hangar()
        3:_settings()
        4:_guide()
        5:_scenarios()
        6:_configure()

func clear_connection()->void:
    connection.key=""
    if section==1:redraw_page()

func _configure()->void:
    var x:=side+32.
    var w:=width_-64.
    _title("机型配置",x,94.,w)
    _field_title("驾驶机型",x,176.,w)
    C.field(page,aircraft_options,aircraft_options.find(config.aircraft),x,207.,w,48.,func(i):_select_model(aircraft_options[i]))
    _field_title("挂载预设",x,281.,w)
    for i in STORES.size():
        C.button(page,STORES[i],x,317.+i*54.,w,50.,func():config.loadout=i;redraw_page();preview.emit(model,display),
            "selected" if config.loadout==i else "default","checkmark" if config.loadout==i else "cube",17)
    _field_title("内油",x,566.,w)
    C.field(page,["25 %","50 %","75 %","100 %"],roundi(config.fuel*4.)-1,x,600.,w,48.,
        func(i):config.fuel=.25*(i+1);preview.emit(model,display))
    C.label(page,"F  襟翼      B  减速板      G  起落架      K  舱盖",x,701.,w,47.,16,C.MUTED)
    primary=C.button(page,"应用并返回",side,size.y-76.,width_,76.,_navigate.bind(0),"primary","arrow--right",22)
    _call_to_action(primary)

func _scenarios()->void:
    var x:=side+32.
    var w:=width_-64.
    _title("任务场景",x,94.,w)
    C.label(page,"任务库",61.,114.,side-106.,73.,42,C.INK,1)
    var col:=(side-134.)/3.
    for i in MISSION.size():
        var px:=58.+(i%3)*(col+6.)
        var py:=225.+(i/3)*164.
        var idx:=i
        var target:=C.button(page,MISSION[i],px,py,col,157.,func():config.scenario=idx;redraw_page(),
            "selected" if i==int(config.scenario) else "default","plane" if i<4 else "compass",21)
        C.label(target,"0%d"%(i+1),16.,10.,71.,29.,15,C.PALE,2)
    C.label(page,MISSION[config.scenario],x,197.,w,45.,26,C.INK,1)
    C.label(page,config.aircraft+"   /   "+fields[config.runway].name,x,254.,w,41.,19,C.MUTED)
    _field_title("本地飞行计划",x,334.,w)
    var saves:=ConfigFile.new()
    saves.load("user://sorties.ini")
    for i in 3:
        var key:="plan"+str(i)
        var saved:Dictionary=saves.get_value("tasks",key,{})
        var row:=384.+102.*i
        var title:="空存档" if saved.is_empty() else str(saved.aircraft)+"   /   "+str(MISSION[int(saved.scenario)])
        C.label(page,title,x,row,w,27.,17,C.INK)
        C.button(page,"保存",x,row+32.,128.,41.,func():
            saves.set_value("tasks",key,config.duplicate(true))
            if saves.save("user://sorties.ini")==OK:redraw_page()
            else:notice.emit("无法保存飞行计划"),"secondary","checkmark",16)
        var read:=C.button(page,"载入",x+135.,row+32.,128.,41.,func():
            if not saved.is_empty():
                config.merge(saved,true)
                _navigate(0),"default","arrow--right",16)
        read.disabled=saved.is_empty()
    primary=C.button(page,"使用此场景",side,size.y-76.,width_,76.,_navigate.bind(0),"primary","arrow--right",22)
    _call_to_action(primary)

