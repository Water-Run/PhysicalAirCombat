# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const CATALOG=preload("res://wiki_catalog.gd")
const FIGURE=preload("res://wiki_figure.gd")
signal follow(key:String)
var sheet:Control
var content_width:=0.
var heights:Array[Label]=[]

func _paragraph(note:String,w:float,x:float,y:float,px:int,ink:Color)->float:
    var wrapped:=C.font(0).get_multiline_string_size(note,HORIZONTAL_ALIGNMENT_LEFT,w-12.,px)
    var h:=ceilf(wrapped.y)+10.
    var text:=C.label(sheet,note,x,y,w,h,px,ink)
    text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    text.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    text.add_theme_constant_override("line_spacing",3)
    # Godot may break CJK and Latin words differently once font fallback
    # and display scaling have been applied. Size from the shaped Label.
    h=maxf(h,(text.get_line_height()+3.)*text.get_line_count()+10.)
    text.size.y=h
    heights.append(text)
    return y+h

func _heading(x:float,y:float,w:float,value:String,symbol:String)->void:
    var icon:=TextureRect.new()
    icon.texture=C.icon(symbol)
    icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    icon.mouse_filter=Control.MOUSE_FILTER_IGNORE
    icon.modulate=C.PALE
    C.place(sheet,icon,x,y+11.,20.,20.)
    C.label(sheet,value,x+31.,y,w-32.,39.,19,C.INK,1)

func setup(catalog:CATALOG,code:String,has_back:bool)->void:
    name="WikiPage"
    var record:Dictionary=catalog.articles[code]
    var pad:=clampf(size.x*.04,26.,64.)
    var span:=size.x-pad*2.
    C.divider(self,0.,0.,size.x,size.y,Color("0e1319"))
    C.label(self,"飞行百科     /     "+record.group,pad,17.,span-126.,32.,16,C.PALE,2)
    if has_back:C.button(self,"返回上页",size.x-pad-141.,13.,141.,40.,follow.emit.bind("back"),"ghost","arrow--left",16)
    C.label(self,record.title,pad-2.,51.,span,56.,36,C.INK,1)
    C.label(self,record.term,pad,108.,span,27.,15,C.MUTED,2)
    C.divider(self,pad,149.,span)
    var scroller:=ScrollContainer.new()
    scroller.name="Article"
    scroller.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroller,pad,150.,size.x-pad-7.,size.y-154.)
    sheet=Control.new()
    sheet.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroller.add_child(sheet)
    var stacked:=span<780.
    var aside:=span if stacked else clampf(span*.373,349.,491.)
    var w:=span if stacked else span-aside-38.
    var x:=span-aside
    var y:=_paragraph(record.lead,w,0.,22.,20,C.INK)+9.
    var aux:=23.
    if record.figure!="":
        var figure:=FIGURE.new()
        if stacked:aux=y
        C.place(sheet,figure,x,aux,aside,345.)
        figure.setup(record.figure)
        aux+=355.
        C.label(sheet,"拖动滑块    /    原理示意，非实测比例",x,aux,aside,25.,14,C.MUTED)
        aux+=42.
        if stacked:y=aux
    var sections:=[["工作原理",record.principle,"layers"],["在模拟器里观察",record.observe,"view"],["读数与限制",record.limits,"information"]]
    var story:=preload("res://wiki_history.gd").concept(code)
    if not story.is_empty():sections.append(["历史沿革",story,"renew"])
    for row in sections:
        C.divider(sheet,0.,y,w)
        _heading(0.,y+6.,w,row[0],row[2])
        y=_paragraph(row[1],w,0.,y+51.,17,C.MUTED)+14.
    if stacked:aux=y
    for block in [["对应机型",record.aircraft],["相关词条",record.links]]:
        if block[1].is_empty():continue
        _heading(x,aux,aside,block[0],"plane" if block[0]=="对应机型" else "link")
        aux+=44.
        for target in block[1]:
            var air:bool=target in record.aircraft
            var title:String=preload("res://designations.gd").full_name(target) if air else catalog.articles[target].title
            var button:=C.button(sheet,title,x,aux,aside,42.,follow.emit.bind(("air/" if air else "wiki/")+target),"dark","arrow--right",16)
            button.alignment=HORIZONTAL_ALIGNMENT_LEFT
            button.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            aux+=44.
        aux+=19.
    sheet.custom_minimum_size.y=maxf(y,aux)+20.

func save_reader()->Dictionary:
    var slider:=find_child("DiagramPosition",true,false) as Range
    return {"scroll":get_node("Article").scroll_vertical,"position":slider.value if slider!=null else 0.}

func restore_reader(state:Dictionary)->void:
    var slider:=find_child("DiagramPosition",true,false) as Range
    if slider!=null:slider.value=state.position
    get_node("Article").set_deferred("scroll_vertical",state.scroll)
