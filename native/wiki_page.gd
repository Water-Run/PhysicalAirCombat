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
    for row in sections:
        if row==sections[1] and record.has("bench"):y=_measurements(record.bench,w,y)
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

func _measurements(rows:Array,w:float,y:float)->float:
    C.divider(sheet,0.,y,w)
    _heading(0.,y+7.,w,"游戏实测    /    720 Hz","analytics")
    y+=58.
    var items:=[["初始条件","人椅分离","主伞张开","最大升高"]]
    var labels:=["地面静止","低速平飞","高速平飞"]
    for i in 3:
        var sample:Dictionary=rows[i]
        items.append([labels[i],"%.2f s"%sample.release,"%.2f s"%sample.open,"%.1f m"%sample.rise])
    for i in items.size():
        C.divider(sheet,0.,y,w,35.,Color("19222e") if i%2==0 else Color("131a23"))
        for j in 4:
            var txt:=C.label(sheet,items[i][j],8.+w*j*.25,y,w*.25-16.,35.,15,
                C.PALE if i==0 else C.INK,0 if i==0 or j==0 else 2)
            if j!=0:txt.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        y+=35.
    var note:="晴空，半油，无外挂。两组平飞初高 750 m，真空速分别为 77.17 和 215 m/s。时间从离轨算起，主伞张开按充气比例达到 96%% 记录。地面静止组着地速率 %.1f m/s。"%rows[0].touchdown
    y=_paragraph(note,w,0.,y+10.,14,C.MUTED)
    return y+12.
