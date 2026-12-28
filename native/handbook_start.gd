# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Read-only landing page. Use the selected plan as a starting point, then
## navigate by stable keys without replacing any of the launch settings.
const C=preload("res://carbon.gd")
const N=preload("res://designations.gd")
const BOOK=preload("res://handbook.gd")
signal follow(key:String)
signal configure
var scroll:=ScrollContainer.new()
var sheet:=Control.new()
var heights:Array[Label]=[]

func _link(label:String,path:String,x:float,y:float,width:float,symbol:="arrow--right")->Button:
    var b:=C.button(sheet,label,x,y,width,46.,follow.emit.bind(path),"default",symbol,16)
    b.alignment=HORIZONTAL_ALIGNMENT_LEFT
    b.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    b.tooltip_text=label
    BOOK.fit(b,width,16)
    return b

static func _key(bindings:Dictionary,action:String)->String:
    var keys:Array=bindings.get(action,[])
    if keys.is_empty():return "未绑定"
    return str(keys[0]).replace("Slash","/").replace("Backslash","反斜杠")

func setup(book:BOOK,plan:Dictionary,runway:Dictionary,catalog:RefCounted,bindings:Dictionary)->void:
    name="HandbookHome"
    var pad:=clampf(size.x*.036,26.,56.)
    var w:=size.x-pad*2.
    C.divider(self,0.,0.,size.x,size.y,C.BASE)
    BOOK.header(self,"飞行手册","首页","从飞行计划中的机型与机场开始。手册里的操作只改变展台和图解。",false,pad,w)
    var inputs:=C.button(self,"外设与按键",size.x-pad-176.,41.,176.,46.,configure.emit,"secondary","settings--adjust",16)
    inputs.name="HandbookBindings"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,pad,119.,size.x-pad-7.,size.y-124.)
    sheet.size_flags_horizontal=SIZE_EXPAND_FILL
    scroll.add_child(sheet)
    var stacked:=w<810.
    var left:=w if stacked else floorf(w*.56)
    var right:=w if stacked else w-left-24.
    var aside:=0. if stacked else left+24.
    var id:String=plan.aircraft
    var heading:=N.full_name(id)
    var aircraft:=C.button(sheet,"",0.,20.,left,222.,follow.emit.bind("air/"+id),"selected")
    aircraft.name="PlannedAircraft"
    aircraft.tooltip_text="打开"+heading+"图鉴"
    C.label(aircraft,"计划机型",22.,14.,184.,31.,15,C.PALE,1)
    var size_px:=clampi(floori(25.*(left-46.)/maxf(1.,C.font(1).get_string_size(heading,HORIZONTAL_ALIGNMENT_LEFT,-1,25).x)),17,25)
    C.label(aircraft,heading,22.,45.,left-46.,43.,size_px,C.INK,1)
    var silhouette:=preload("res://silhouette.gd").new()
    silhouette.model=id
    silhouette.active=true
    silhouette.mouse_filter=Control.MOUSE_FILTER_IGNORE
    C.place(aircraft,silhouette,left*.44,89.,left*.52,113.)
    C.label(aircraft,"内油    %.0f %%"%(plan.fuel*100.),22.,107.,left*.42,30.,17,C.MUTED)
    C.label(aircraft,"查看机体图鉴    →",22.,160.,left*.42,35.,18,C.PALE,1)
    var y:=254. if stacked else 20.
    var links:Dictionary=catalog.equipment.get(id,{})
    var entries:=[["起降机场",runway.name+"    "+str(runway.end),"map/"+str(plan.runway)]]
    for key in [2,3,4]:
        if not links.has(key):continue
        var target:String=links[key]
        entries.append([["发动机","雷达","救生"][key-2],catalog.articles[target].title,"wiki/"+target])
    for row in entries:
        var b:=_link(row[0]+"    /    "+row[1],row[2],aside,y,right)
        b.size.y=53.
        y+=56.
    var top:=maxf(266.,y+19.)
    C.label(sheet,"快速入门",0.,top,left,36.,22,C.INK,1)
    var steps:=[
        ["选择任务","自由飞行从空中开始。要从停机位完成启动和滑行，请选择冷舱启动。"],
        ["启动与滑行","启动 %s    ·    驻车开关 %s    ·    增减油门 %s / %s"%[_key(bindings,"start"),_key(bindings,"parking"),_key(bindings,"increase"),_key(bindings,"decrease")]],
        ["空中操纵","横滚 %s / %s    ·    俯仰 %s / %s    ·    方向舵 %s / %s"%[_key(bindings,"left"),_key(bindings,"right"),_key(bindings,"pitch_down"),_key(bindings,"pitch_up"),_key(bindings,"yaw_l"),_key(bindings,"yaw_r")]],
        ["观察与回放","环视 %s    ·    切换机体显示 %s    ·    Esc 暂停后可查看回放。"%[_key(bindings,"camera2"),_key(bindings,"inspection")]]]
    y=top+48.
    for i in steps.size():
        var row:Array=steps[i]
        C.divider(sheet,0.,y,left)
        C.label(sheet,"%02d"%(i+1),0.,y+8.,41.,31.,16,C.PALE,2)
        C.label(sheet,row[0],45.,y+7.,left-49.,32.,17,C.INK,1)
        y=BOOK.paragraph(sheet,row[1],45.,y+41.,left-53.,16,C.MUTED,heights)+8.
    var aux:=y+16. if stacked else top
    C.label(sheet,"原理与演示",aside,aux,right,36.,22,C.INK,1)
    aux+=48.
    for topic in ["aileron","aoa","gear","thrust","radar","escape"]:
        var info:Dictionary=catalog.articles[topic]
        _link(info.title+"    /    "+info.term,"wiki/"+topic,aside,aux,right,catalog.GROUPS[info.group])
        aux+=51.
    y=maxf(y,aux)+19.
    var recent:=book.recent.filter(func(key):return book.titles.has(key))
    if not recent.is_empty():
        C.label(sheet,"最近阅读",0.,y,w,38.,21,C.INK,1)
        y+=45.
        var columns:=2 if stacked else 3
        var cell:=(w+8.)/columns
        for i in mini(columns,recent.size()):
            _link(book.titles[recent[i]],recent[i],cell*i,y,cell-8.)
        y+=64.
    sheet.custom_minimum_size=Vector2(w,y+10.)

func save_reader()->Dictionary:
    return {"scroll":scroll.scroll_vertical}

func restore_reader(state:Dictionary)->void:
    scroll.set_deferred("scroll_vertical",state.get("scroll",0))
