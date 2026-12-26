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
var group:="全部"
var group_buttons:Array[Button]=[]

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
    C.label(self,title,26.,17.,size.x-52.,57.,31,C.INK,1)
    query=LineEdit.new()
    query.name="Search"
    query.placeholder_text="搜索名称、缩写或关键词"
    query.clear_button_enabled=true
    query.text=value
    query.add_theme_stylebox_override("normal",C.rect(Color("e0e0e0") if light else Color("303238"),16.,1,C.MUTED))
    query.add_theme_color_override("font_color",Color("161616") if light else C.INK)
    query.add_theme_color_override("font_placeholder_color",Color("555555") if light else C.MUTED)
    C.place(self,query,26.,84.,size.x-52.,49.)
    query.text_changed.connect(func(text_:String):query_changed.emit(text_);render())
    query.text_submitted.connect(func(_s):if not first.is_empty():picked.emit(first))
    var categories:=["全部"]
    for r in rows:
        if not r[1] in categories:categories.append(r[1])
    var cell:float=(size.x-52.)/categories.size()
    for i in categories.size():
        var key:String=categories[i]
        var btn:=C.button(self,key,26.+cell*i,151.,cell-2.,39.,func():
            group=key
            for b in group_buttons:
                C.skin(b,"selected" if b.text==group else "ghost")
                if light:C._light(b)
            render(),"selected" if i==0 else "ghost","",15)
        group_buttons.append(btn)
    count=C.label(self,"",27.,197.,size.x-52.,36.,15,C.MUTED,2)
    scroll=ScrollContainer.new()
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,26.,238.,size.x-43.,size.y-248.)
    list=VBoxContainer.new()
    list.size_flags_horizontal=SIZE_EXPAND_FILL
    list.add_theme_constant_override("separation",2)
    scroll.add_child(list)
    render()

func render()->void:
    for b in list.get_children():
        list.remove_child(b)
        b.queue_free()
    var filtered:=[]
    var source:=entries if query.text.strip_edges().is_empty() else (entries+deep_rows)
    for row in source:
        if group!="全部" and group!=row[1]:continue
        var score_:int=score(row,query.text)
        if score_>=0:filtered.append([score_,row])
    if not query.text.is_empty():
        filtered.sort_custom(func(a,b):return a[0]>b[0])
    first=""
    var category:=""
    var focus:Button
    for match_ in filtered:
        var row:Array=match_[1]
        if query.text.is_empty() and category!=row[1]:
            category=row[1]
            var head:=C.label(list,category,0.,0.,size.x-62.,38.,15,C.PALE,1)
            head.custom_minimum_size.y=38.
        var label_:String=row[2] if query.text.is_empty() else row[1]+"    /    "+row[2]
        if first.is_empty():first=row[0]
        var selected:bool=row[0]==active
        var b:=C.button(list,label_,0.,0.,size.x-62.,47.,picked.emit.bind(row[0]),
            "selected" if selected else "default","checkmark" if selected else "",17)
        b.custom_minimum_size.y=47.
        b.alignment=HORIZONTAL_ALIGNMENT_LEFT
        b.tooltip_text=row[2]
        if selected:focus=b
    count.text="%d 项"%filtered.size() if filtered.size() else "没有匹配项，试试更短的关键词"
    scroll.scroll_vertical=0
    if light:C._light(list)
    if is_instance_valid(focus) and query.text.is_empty():
        (func():
            if is_instance_valid(scroll) and is_instance_valid(focus) and scroll.is_ancestor_of(focus):
                scroll.ensure_control_visible(focus)).call_deferred()
