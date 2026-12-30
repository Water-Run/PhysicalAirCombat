# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## An illustrated contents page. Links are catalogue keys, never mission changes.
const C=preload("res://carbon.gd")
const N=preload("res://designations.gd")
const B=preload("res://handbook.gd")
const ARCHIVE=preload("res://wiki_history.gd")
const PHOTO=preload("res://handbook_photo.gd")
signal follow(key:String)
signal configure
var scroll:=ScrollContainer.new()
var sheet:=Control.new()
var heights:Array[Label]=[]

static func _key(bindings:Dictionary,action:String)->String:
    var keys:Array=bindings.get(action,[])
    if keys.is_empty():return "—"
    return str(keys[0]).replace("Slash","/").replace("Backslash","\\")

func _links(entries:Array,x:float,y:float,w:float)->float:
    for row in entries:
        C.divider(sheet,x,y,w)
        var b:=B.link(sheet,row[0],x,y+1.,w,follow.emit.bind(row[1]))
        y+=b.size.y+2.
    return y

func setup(book:B,plan:Dictionary,runway:Dictionary,catalog:RefCounted,bindings:Dictionary)->void:
    name="HandbookHome"
    var pad:=clampf(size.x*.036,26.,56.)
    var w:=size.x-pad*2.
    C.divider(self,0.,0.,size.x,size.y,B.paper())
    var index:=B.words("总目录","總目錄","Contents")
    var counts:=B.words("%d 篇模型条目    ·    %d 篇知识与操作条目","%d 篇模型條目    ·    %d 篇知識與操作條目",
        "%d model entries    ·    %d reference entries")%[book.models.size(),book.rows.size()-book.models.size()-1]
    B.header(self,index,B.words("卷首","卷首","PREFACE"),counts,false,pad,w,195.)
    C.button(self,B.words("外设与按键","周邊與按鍵","Input bindings"),size.x-pad-184.,42.,184.,44.,
        configure.emit,"secondary","settings--adjust",16).name="HandbookBindings"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,pad,119.,size.x-pad-5.,size.y-122.)
    sheet.size_flags_horizontal=SIZE_EXPAND_FILL
    scroll.add_child(sheet)
    var id:String=plan.aircraft
    var wide:=w>=630.
    var gap:=clampf(w*.05,28.,68.)
    var left:=floorf(w*.505) if wide else w
    var right:=w-left-gap if wide else w
    var aside:=left+gap if wide else 0.
    var y:=PHOTO.draw(sheet,id,0.,24.,left,clampf(size.y*.43,225.,397.),heights,follow.emit.bind("air/"+id),"Cover")
    var aux:=24. if wide else y+12.
    var heading:=N.full_name(id)
    var chapter:=B.words("本次飞行","本次飛行","IN THIS FLIGHT PLAN")
    C.divider(sheet,aside,aux+13.,34.,2.,C.PALE)
    C.label(sheet,chapter,aside+46.,aux,right-47.,27.,15,C.PALE,1)
    aux=B.prose(sheet,heading,aside,aux+36.,right,heights,27,C.INK,true,4)+9.
    var history:=ARCHIVE.aircraft(id,N.locale)
    if not history.is_empty():aux=B.prose(sheet,history[0][1],aside,aux,right,heights,18,C.INK)+10.
    var open:=C.button(sheet,B.words("阅读机型条目","閱讀機型條目","Read aircraft entry"),aside,aux,minf(right,228.),45.,
        follow.emit.bind("air/"+id),"primary","arrow--right",17)
    open.name="PlannedAircraft"
    open.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    aux+=65.
    aux=_links([[B.words("起降机场","起降機場","Airfield")+"     "+preload("res://airfield_guide.gd").field_name(runway,true)+"   "+str(runway.end),"map/"+str(plan.runway)]],
        aside,aux,right)
    y=maxf(y,aux)+23.
    aux=y
    y=B.chapter(sheet,B.words("机体与设备","機體與設備","Aircraft and equipment"),0.,y,left,heights)
    var entries:=[[heading,"air/"+id]]
    for target in catalog.equipment.get(id,{}).values():
        if catalog.articles.has(target):entries.append([catalog.title_for(target),"wiki/"+target])
    y=_links(entries,0.,y,left)
    if not wide:aux=y+21.
    aux=B.chapter(sheet,B.words("飞行原理","飛行原理","Principles of flight"),aside,aux,right,heights)
    entries=[]
    for topic in ["aoa","aileron","gear","thrust","radar","escape"]:
        var info:Dictionary=catalog.articles[topic]
        entries.append([info.term if N.locale=="en" else info.title,"wiki/"+topic])
    aux=_links(entries,aside,aux,right)
    y=maxf(y,aux)+25.
    y=B.chapter(sheet,B.words("操纵速查","操縱速查","Flight controls"),0.,y,w,heights)
    y=B.prose(sheet,B.words("自由飞行从空中开始。选择冷舱启动，可在停机位接通电源、启动发动机，再滑向跑道。",
        "自由飛行從空中開始。選擇冷艙啟動，可在停機位接通電源、啟動發動機，再滑向跑道。",
        "Free flight starts in the air. For a full ground start, select Cold start and begin at the parking stand."),
        0.,y,w,heights,18,C.INK)+14.
    var steps:=[
        [B.words("启动与滑行","啟動與滑行","Ground"),B.words("启动 %s    驻车 %s    油门 %s / %s",
            "啟動 %s    駐車 %s    油門 %s / %s","Start %s    Parking brake %s    Throttle %s / %s")%
            [_key(bindings,"start"),_key(bindings,"parking"),_key(bindings,"increase"),_key(bindings,"decrease")]],
        [B.words("空中操纵","空中操縱","Flight"),B.words("横滚 %s / %s    俯仰 %s / %s    方向舵 %s / %s",
            "滾轉 %s / %s    俯仰 %s / %s    方向舵 %s / %s","Roll %s / %s    Pitch %s / %s    Yaw %s / %s")%
            [_key(bindings,"left"),_key(bindings,"right"),_key(bindings,"pitch_down"),_key(bindings,"pitch_up"),_key(bindings,"yaw_l"),_key(bindings,"yaw_r")]],
        [B.words("观察与回放","觀察與重播","View"),B.words("环视 %s    切换显示 %s    Esc 暂停并查看回放",
            "環視 %s    切換顯示 %s    Esc 暫停並查看重播","Look around %s    Display mode %s    Esc Pause and replay")%
            [_key(bindings,"camera2"),_key(bindings,"inspection")]]]
    for row in steps:
        C.divider(sheet,0.,y,w)
        C.label(sheet,row[0],0.,y+4.,128.,36.,16,C.PALE,1)
        y=B.paragraph(sheet,row[1],139.,y+10.,w-141.,16,C.INK,heights)+8.
    var recent:=[]
    for key in book.recent:
        if book.titles.has(key):recent.append([book.titles[key],key])
        if recent.size()==5:break
    if not recent.is_empty():
        y=B.chapter(sheet,B.words("最近阅读","最近閱讀","Recently read"),0.,y+20.,w,heights)
        y=_links(recent,0.,y,w)
    sheet.custom_minimum_size.y=y+28.

func save_reader()->Dictionary:
    return {"scroll":scroll.scroll_vertical}

func restore_reader(state:Dictionary)->void:
    B.restore_scroll(scroll,state.get("scroll",0))
