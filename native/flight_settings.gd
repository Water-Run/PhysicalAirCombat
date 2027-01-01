# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Flight settings reuse the same live values and command handlers as the
## normal menu. Only the search and scrolling position belong to this sheet.
const C=preload("res://carbon.gd")
const NAMES=preload("res://designations.gd")
const CHART=preload("res://chart_overlays.gd")
const LEVELS:=["静音","25 %","50 %","75 %","100 %"]
const GAINS:=[0.,.25,.5,.75,1.]
const DISTANCES:=[1,3,5,10,20,50,80,100,150,180]
var sheet
var state:Dictionary
var search:LineEdit
var scroll:ScrollContainer
var list:Control
var count:Label
var pins:=PackedStringArray()
var entries:Array=[]
var controls_count:=0

func setup(owner_sheet:Control,cache:Dictionary)->void:
    sheet=owner_sheet
    state=cache
    pins=str(sheet.options.get("flight_pins","")).split(",",false)
    var caps:Array=sheet.PLAN.FRAME_LIMITS.duplicate()
    if not sheet.options.frame_limit in caps:
        caps.append(sheet.options.frame_limit)
        caps.sort()
    entries=[
        ["frame_limit","帧率上限","画面 FPS 锁帧",caps.map(func(n):return "不限帧" if n==0 else "%d FPS"%n),caps],
        ["vsync","垂直同步","画面 刷新率 VSync"],
        ["resolution","三维渲染比例","画面 分辨率",["67 %","80 %","90 %","100 %","115 %"],[.67,.8,.9,1.,1.15]],
        ["upscaler","三维超分（低于 100%）","画面 FSR 重建 放大 双线性",preload("res://upscaling.gd").MODES],
        ["taa","时间抗锯齿","画面 TAA"],
        ["fov","座舱垂直视场角","镜头 FOV",["52°","58°","64°","70°","78°"],[52.,58.,64.,70.,78.]],
        ["head_motion","座舱振动与过载位移","镜头 乘员"],
        ["volume","模拟声场","声音 音量 发动机",LEVELS,GAINS],
        ["external_cabin","机外舱内反馈声","声音 机外",["真实","座舱"],[false,true]],
        ["bgm","主题音乐","声音 音量",LEVELS,GAINS],
        ["ui_gain","界面提示音","声音 音量",LEVELS,GAINS],
        ["units","速度与信息条单位","界面 节 千米",["跟随机型","公制 · km/h","英制 · kt"]],
        ["all_vision","红视和黑视","乘员 过载",["仅第一人称","全部视角"],[false,true]],
        ["axes","显示操纵轴","控制"],
        ["gyro","陀螺仪操纵","控制"],
        ["touch","触屏控制面板","控制"],
        ["observe_objects","观察离架挂载","相机 观察主体"],
        ["observe_attached","观察在架挂载","相机 观察主体"],
        ["observe_fragments","观察残件","相机 观察主体"],
        ["labels","画面内标记","界面 标签"],
        ["edges","画面外方向提示","界面 态势"],
        ["edge_detail","方向箭头旁的信息","界面 态势"],
        ["label_filter","标记对象范围","标记 阵营",["所有阵营","仅其他阵营","仅己方"]],
        ["label_view","标记显示视角","标记",["全部","仅座舱","仅机外"]],
        ["label_distance","标记距离上限","标记",DISTANCES.map(func(n):return "%d km"%n),DISTANCES],
        ["only_tracks","仅标记已知航迹","传感器 目视"],
        ["label_objects","显示离架挂载","标记"],
        ["own_marker","显示本机标记","标记"],
        ["feedback","命中与损伤提示","信息"],
        ["feedback_level","提示内容","损伤 信息",["简洁","含部件","时间与完整度"]],
        ["feedback_condition","推送条件","损伤 信息",["全部相关事件","仅本机受损","仅命中反馈","仅严重故障"]],
        ["feedback_view","通知视角","损伤 信息",["全部视角","仅机外","关闭"]],
        ["feedback_life","提示停留时间","损伤 信息",["2 秒","4 秒","6 秒","10 秒"],[2,4,6,10]],
        ["palette","界面明暗","外观",["深色","浅色","跟随系统","跟随日出日落"]],
        ["accent","主题色","外观",C.NAMES],
        ["military_icons","军标样式","航图 军事标记 北约 NATO",CHART.SYMBOLS],
        ["naming","机型与挂载代号","命名",NAMES.OPTIONS],
        ["localized_names","名称跟随语言","命名"],
        ["local_place_names","显示地区本地语言名称","航图 地名 站名 原文"],
        ["domestic_aliases","本国机体别名","命名"]]
    if RenderingServer.get_current_rendering_method()!="forward_plus":
        entries=entries.filter(func(item):return item[0]!="upscaler")
    for layer in CHART.SPEC:
        entries.append(["map/"+layer,"航图 · "+str(CHART.SPEC[layer]),"地图 图层 交通"])
    for pair in [["marker_fields",["机型","距离","高度","速度","过载 G","机体状态","飞行员状态"]],["strip_fields",["表速","真空速","马赫数","海拔高度","离地高度","升降率","航向","迎角","过载","发动机","燃油"]]]:
        for i in pair[1].size():
            entries.append([pair[0]+"/"+str(i),("标记 · " if pair[0]=="marker_fields" else "信息条 · ")+pair[1][i],"界面 字段"])
    var views:Array=preload("res://camera.gd").NAMES
    for i in views.size():
        entries.append(["view_strip/"+str(i),"信息条 · "+str(views[i])+"视角","界面 镜头 底部"])
    var w:=size.x
    C.label(self,"飞行时设置",0.,0.,204.,44.,24,C.INK,1)
    count=C.label(self,"",180.,0.,maxf(0.,w-714.),43.,15,C.MUTED)
    count.visible=w>771.
    var edit:=C.button(self,"小应用编辑",w-509.,0.,146.,41.,func():sheet.action.emit("edit_layout",1.),"secondary","settings",16)
    edit.name="EditFlightApps"
    edit.tooltip_text="调整飞行仪表和布局    Ctrl+Shift+U"
    var dump:=C.button(self,"导出飞行 Dump",w-351.,0.,189.,41.,
        func():sheet.action.emit("dump_flight",1.),"secondary","arrow--right",16)
    dump.name="DumpFlight"
    dump.disabled=sheet.online
    dump.tooltip_text="将当前记录复制到本机 exports 文件夹，保留原架次。"
    C.button(self,"返回暂停",w-150.,0.,150.,41.,sheet._quick,"primary","arrow--left",16).name="BackToPause"
    search=LineEdit.new()
    search.name="FlightSettingsSearch"
    search.placeholder_text="搜索当前可调整的设置，例如 帧率、声音、标记"
    search.clear_button_enabled=true
    search.text=cache.get("query","")
    search.add_theme_font_override("font",C.font(0))
    search.add_theme_font_size_override("font_size",16)
    search.add_theme_stylebox_override("normal",C.rect(C.FIELD,12.,2.,C.MUTED))
    search.add_theme_color_override("font_color",C.INK)
    C.place(self,search,0.,54.,w,43.)
    scroll=ScrollContainer.new()
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,0.,109.,w,maxf(90.,size.y-109.))
    list=Control.new()
    list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroll.add_child(list)
    search.text_changed.connect(func(text):
        state.query=text
        state.offset=0
        render())
    scroll.get_v_scroll_bar().value_changed.connect(func(value):state.offset=int(value))
    render()

func _pin(key:String)->void:
    if key in pins:pins.remove_at(pins.find(key))
    else:pins.insert(0,key)
    state.offset=0
    sheet._setting("flight_pins",",".join(pins))
    render()

func _read(k:String)->Variant:
    if k.begins_with("map/"):return CHART.flags[k.get_slice("/",1)]
    if k.contains("/"):return bool(int(sheet.options[k.get_slice("/",0)])&(1<<int(k.get_slice("/",1))))
    return sheet.options[k]

func _put(k:String,v:Variant)->void:
    if k.begins_with("map/"):
        var data:={}
        data[k.get_slice("/",1)]=v
        if sheet.model.dispatcher.is_valid():sheet.model.dispatcher.call("set_chart_layers",data,"ui")
        else:CHART.configure(data)
        render()
        return
    if k.contains("/"):
        var name_:String=k.get_slice("/",0)
        var bit:int=1<<int(k.get_slice("/",1))
        var old:=int(sheet.options[name_])
        sheet._timing(name_,old|bit if v else old&~bit)
    else:sheet._timing(k,v)

func render()->void:
    var offset:=int(state.get("offset",0))
    for old in list.get_children():
        list.remove_child(old)
        old.queue_free()
    var ordered:=[]
    var query:=search.text.strip_edges().to_lower()
    for k in pins:
        for e in entries:
            if e[0]==k:ordered.append(e)
    for e in entries:
        if not e[0] in pins:ordered.append(e)
    var cols:=3 if size.x>=1450. else 2 if size.x>=810. else 1
    var w:=floorf((size.x-18.-(cols-1)*10.)/cols)
    var i:=0
    for item in ordered:
        var k:String=item[0]
        if not query.is_empty() and not (item[1]+" "+item[2]+" "+k).to_lower().contains(query):continue
        var x:float=(i%cols)*(w+10.)
        var y:float=(i/cols)*65.
        var card:=Control.new()
        card.name="Setting_"+k.replace("/","_")
        C.place(list,card,x,y,w,57.)
        C.divider(card,0.,0.,w,57.,C.LAYER)
        var pinned:=k in pins
        if pinned:C.divider(card,0.,0.,3.,57.,C.BLUE)
        var value:Variant=_read(k)
        var ww:=minf(158.,w*.37)
        var title:=C.label(card,item[1],12.,0.,w-ww-27.,57.,15,C.INK)
        title.clip_text=true
        title.tooltip_text=item[1]
        if item.size()>3 or k=="vsync":
            var labels:Array=item[3] if item.size()>3 else ["关闭","开启"]
            var values:Array=item[4] if item.size()>4 else [false,true] if k=="vsync" else range(labels.size())
            var at:=values.find(value)
            if at<0 and value is float:
                for j in values.size():
                    if is_equal_approx(float(values[j]),value):at=j
            var choice:=C.field(card,labels,maxi(0,at),w-ww-8.,8.,ww,41.,func(j):_put(k,values[j]))
            choice.name="FrameLimit" if k=="frame_limit" else "VSync" if k=="vsync" else "Select"
            choice.add_theme_font_size_override("font_size",15)
        else:
            C.button(card,"已开启" if value else "关闭",w-ww-8.,8.,ww,41.,_put.bind(k,not value),
                "active" if value else "default","",15)
        var pin:=C.button(card,"取消" if pinned else "钉住",w-ww-75.,9.,61.,39.,_pin.bind(k),"secondary","",14)
        pin.name="Pin"
        pin.tooltip_text="取消置顶" if pinned else "钉到列表顶部"
        title.mouse_filter=Control.MOUSE_FILTER_IGNORE
        pin.modulate.a=0.
        card.set_meta("pin_button",pin)
        card.set_meta("caption",title)
        i+=1
    controls_count=i
    if i==0:C.label(list,"没有匹配的设置。清空搜索可恢复全部卡片。",14.,9.,size.x-45.,52.,16,C.MUTED)
    count.text="%d / %d 项    ·    已钉住 %d 项"%[i,entries.size(),pins.size()]
    list.custom_minimum_size=Vector2(size.x-20.,maxf(64.,ceilf(float(i)/cols)*65.))
    scroll.set_deferred("scroll_vertical",offset)

# A fixed control column avoids a moving click target. The hover action
# overlays the end of the label and does not reserve a permanent column.
func _process(_delta:float)->void:
    if not is_instance_valid(list) or not is_visible_in_tree():return
    var mouse:=get_global_mouse_position()
    var focus:=get_viewport().gui_get_focus_owner()
    var in_list:=scroll.get_global_rect().has_point(mouse)
    for card in list.get_children():
        if not card.has_meta("pin_button"):continue
        var pin:Button=card.get_meta("pin_button")
        var reveal:bool=(in_list and card.get_global_rect().has_point(mouse)) or (focus!=null and card.is_ancestor_of(focus))
        if (pin.modulate.a>.5)==reveal:continue
        pin.modulate.a=1. if reveal else 0.
        var caption:Label=card.get_meta("caption")
        caption.size.x=pin.position.x-17. if reveal else pin.position.x+48.
