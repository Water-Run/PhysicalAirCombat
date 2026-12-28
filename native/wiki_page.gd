# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Reference articles have a continuous reading column. Illustrations,
## when available, use their own controls and do not affect the flight.
const C=preload("res://carbon.gd")
const BOOK=preload("res://handbook.gd")
const CATALOG=preload("res://wiki_catalog.gd")
const FIGURE=preload("res://wiki_figure.gd")
const LABELS=preload("res://designations.gd")
signal follow(key:String)
var sheet:Control
var content_width:=0.
var heights:Array[Label]=[]

func _references(catalog:CATALOG,record:Dictionary,x:float,y:float,w:float)->float:
    for block in [[BOOK.words("相关词条","相關條目","See also"),record.links],
                  [BOOK.words("对应机型","對應機型","Aircraft"),record.aircraft]]:
        if block[1].is_empty():continue
        y=BOOK.chapter(sheet,block[0],x,y+11.,w,heights)
        for target in block[1]:
            var air:bool=target in record.aircraft
            var title:String=LABELS.full_name(target) if air else catalog.title_for(target)
            var button:=BOOK.link(sheet,title,x,y,w,follow.emit.bind(("air/" if air else "wiki/")+target))
            y+=button.size.y+3.
    return y

func setup(catalog:CATALOG,code:String,has_back:bool)->void:
    name="WikiPage"
    var record:Dictionary=catalog.articles[code]
    var pad:=clampf(size.x*.036,26.,56.)
    var span:=size.x-pad*2.
    C.divider(self,0.,0.,size.x,size.y,BOOK.paper())
    BOOK.header(self,catalog.title_for(code),BOOK.words("知识","知識","REFERENCE")+"    /    "+record.group,
        record.term,has_back,pad,span)
    var scroller:=ScrollContainer.new()
    scroller.name="Article"
    scroller.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroller,pad,119.,size.x-pad-5.,size.y-123.)
    sheet=Control.new()
    sheet.size_flags_horizontal=SIZE_EXPAND_FILL
    scroller.add_child(sheet)
    var wide:=span>=732.
    var gutter:=clampf(span*.048,30.,72.)
    var aside:=clampf(span*.38,307.,516.) if wide else span
    var w:=span-aside-gutter if wide else span
    content_width=w
    var x:=span-aside
    var y:=BOOK.prose(sheet,record.lead,0.,24.,w,heights,21,C.INK,false,8)+16.
    var aux:=24. if wide else y
    if not str(record.figure).is_empty():
        var figure:=FIGURE.new()
        C.place(sheet,figure,x,aux,aside,333.)
        figure.setup(record.figure)
        aux+=344.
        var note:String=BOOK.words("图 1    ","圖 1    ","Fig. 1    ")+record.title
        note+=BOOK.words("示意图。滑块控制图中的变化。","示意圖。滑桿控制圖中的變化。","  ·  Interactive diagram")
        aux=BOOK.paragraph(sheet,note,x,aux,aside,15,C.MUTED,heights)+14.
        heights.back().name="DiagramCaption"
    if not wide:y=aux
    var story:=preload("res://wiki_history.gd").concept(code)
    var sections:=[
        [BOOK.words("工作原理","工作原理","Principle"),record.principle],
        [BOOK.words("历史沿革","歷史沿革","History"),story],
        [BOOK.words("模拟观察","模擬觀察","In the simulator"),record.observe],
        [BOOK.words("适用范围","適用範圍","Scope"),record.limits]]
    for row in sections:
        if str(row[1]).is_empty():continue
        y=BOOK.chapter(sheet,row[0],0.,y,w,heights)
        y=BOOK.prose(sheet,row[1],0.,y,w,heights,18,C.INK)+21.
    aux=_references(catalog,record,x,aux if wide else y,aside)
    sheet.custom_minimum_size.y=maxf(y,aux)+29.

func save_reader()->Dictionary:
    var slider:=find_child("DiagramPosition",true,false) as Range
    var figure:=find_child("Diagram",true,false) as FIGURE
    return {"scroll":get_node("Article").scroll_vertical,"position":slider.value if slider!=null else 0.,
        "swept":figure.swept if figure!=null else false}

func restore_reader(state:Dictionary)->void:
    var slider:=find_child("DiagramPosition",true,false) as Range
    if slider!=null:slider.value=state.position
    var sweep:=find_child("Sweep",true,false) as Button
    if sweep!=null and state.get("swept",false):sweep.pressed.emit()
    BOOK.restore_scroll(get_node("Article"),int(state.scroll))
