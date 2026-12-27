# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Search and browse large manuals and preferences without recreating the
## active text field, losing keyboard focus, or changing the active sortie.
const C=preload("res://carbon.gd")
signal picked(key:String)
signal query_changed(value:String)
var entries:Array=[]
var deep_rows:Array=[]
var active:=""
var query:LineEdit
var scroll:ScrollContainer
var list:VBoxContainer
var count:Label
var light:=false
var first:=""
signal toggle_requested
var hidden_groups:Dictionary={}
var items:Dictionary={}
var compact:=false
var toggle:Button
var restore_y:=-1

static func folded(value:String)->String:
    var out:=""
    for ch in value.to_lower():
        var u:=ch.unicode_at(0)
        if u>=65281 and u<=65374:
            ch=String.chr(u-65248).to_lower()
        if not ch in " -–—－_.,。·/\\+()（）\t":out+=ch
    return out

static func rank(value:String,key:String)->int:
    if key.is_empty():return 0
    if key==value:return 1000
    var pos:=value.find(key)
    if pos>=0:return 800-mini(200,pos)-mini(100,value.length()-key.length())
    # Ordered fragments, followed by a one-character editing allowance
    # for words of at least four characters. Keep short model IDs exact.
    var start:=-1
    var at:=-1
    var matched:=true
    for ch in key:
        at=value.find(ch,at+1)
        if at<0:
            matched=false
            break
        if start<0:start=at
    if matched:return 480-mini(at-start,300)
    if key.length()>=4:
        for i in key.length():
            if key[i].is_valid_int():continue
            if value.contains(key.erase(i,1)):return 120
            if i+1<key.length() and value.contains(key.left(i)+key[i+1]+key[i]+key.substr(i+2)):return 150
    return -1

static func score(entry:Array,query_:String)->int:
    var total:=0
    for token in query_.strip_edges().split(" ",false):
        var key:=folded(token)
        var points:=maxi(rank(folded(entry[2]),key)+1,rank(folded(entry[1]+" "+entry[3]),key))
        if points<=0:return -1
        total+=points
    return total

func setup(title:String,rows:Array,selection:String,value:String,day:bool)->void:
    name="Directory"
    light=day
    entries=rows
    active=selection
    toggle=C.button(self,"",8. if compact else size.x-54.,11.,44.,43.,
        toggle_requested.emit,"ghost","menu" if compact else "arrow--left")
    toggle.name="ToggleDirectory"
    toggle.tooltip_text="展开"+title+"目录" if compact else "收起目录"
    toggle.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    if compact:return
    C.label(self,title,19.,8.,size.x-84.,47.,23,C.INK,1)
    query=LineEdit.new()
    query.name="Search"
    query.placeholder_text="搜索名称、缩写或关键词"
    query.clear_button_enabled=true
    query.text=value
    query.add_theme_stylebox_override("normal",C.rect(Color("e0e0e0") if light else Color("303238"),11.,1,C.MUTED))
    query.add_theme_color_override("font_color",Color("161616") if light else C.INK)
    query.add_theme_color_override("font_placeholder_color",Color("555555") if light else C.MUTED)
    C.place(self,query,14.,62.,size.x-28.,42.)
    query.text_changed.connect(func(text_:String):query_changed.emit(text_);render())
    query.text_submitted.connect(func(_s):if not first.is_empty():picked.emit(first))
    count=C.label(self,"",18.,106.,size.x-34.,31.,14,C.MUTED,2)
    scroll=ScrollContainer.new()
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,10.,139.,size.x-14.,size.y-146.)
    list=VBoxContainer.new()
    list.size_flags_horizontal=SIZE_EXPAND_FILL
    list.add_theme_constant_override("separation",1)
    scroll.add_child(list)
    render()
    if restore_y>=0:scroll.set_deferred("scroll_vertical",restore_y)

func select(key:String)->void:
    active=key
    for id in items:
        var button:Button=items[id]
        var chosen:bool=id==key
        C.skin(button,"selected" if chosen else "ghost")
        button.icon=C.icon("checkmark") if chosen else null
        if light:C._light(button)

func _flip(category:String)->void:
    var y:=scroll.scroll_vertical
    hidden_groups[category]=not hidden_groups.get(category,false)
    render()
    scroll.set_deferred("scroll_vertical",y)

func render()->void:
    if compact:return
    items.clear()
    for b in list.get_children():
        list.remove_child(b)
        b.queue_free()
    var filtered:=[]
    var searching:=not query.text.strip_edges().is_empty()
    var source:=entries+deep_rows if searching else entries
    var counts:={}
    for row in source:
        var score_:=score(row,query.text)
        if score_<0:continue
        filtered.append([score_,row])
        counts[row[1]]=counts.get(row[1],0)+1
    if searching:filtered.sort_custom(func(a,b):return a[0]>b[0])
    first=""
    var category:=""
    for match_ in filtered:
        var row:Array=match_[1]
        if not searching and category!=row[1]:
            category=row[1]
            var collapsed:=bool(hidden_groups.get(category,false))
            var head:=C.button(list,category+"    "+str(counts[category]),0.,0.,size.x-36.,34.,
                _flip.bind(category),"inline","arrow--right" if collapsed else "chevron--down",14)
            head.custom_minimum_size.y=34.
            head.alignment=HORIZONTAL_ALIGNMENT_LEFT
            head.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            head.tooltip_text="展开" if collapsed else "收起"
        if not searching and hidden_groups.get(category,false):continue
        var label_:String=row[1]+"  /  "+row[2] if searching else row[2]
        if first.is_empty():first=row[0]
        var btn:=C.button(list,label_,0.,0.,size.x-36.,39.,picked.emit.bind(row[0]),"ghost","",16)
        if row[0].begins_with("air/"):
            var limit:=size.x-90.
            var font_size:=16
            while font_size>13 and C.font(0).get_string_size(label_,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x>limit:font_size-=1
            btn.add_theme_font_size_override("font_size",font_size)
            if C.font(0).get_string_size(label_,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x>limit:
                btn.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
                btn.custom_minimum_size.y=57.
        btn.custom_minimum_size.y=maxf(39.,btn.custom_minimum_size.y)
        btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
        btn.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        btn.tooltip_text=row[2]
        items[row[0]]=btn
    count.text=("%d 项匹配" if searching else "%d 项")%filtered.size() if filtered.size() else "没有匹配项，试试更短的关键词"
    if light:C._light(list)
    select(active)
    scroll.scroll_vertical=0
