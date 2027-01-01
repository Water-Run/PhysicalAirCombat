# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## One set of notes per open article. Original catalogue strings stay plain
## for search, the index, model tabs and saved references.
const C=preload("res://carbon.gd")
const B=preload("res://handbook.gd")
const GLOSSARY=preload("res://wiki_glossary.gd")
const N=preload("res://designations.gd")
const SUPERSCRIPT:="¹²³⁴"
var items:Array[Dictionary]=[]
var scroll:ScrollContainer
var origin:=-1
var active:Button
var terms:Array[Dictionary]=[]

func prepare(code:String,reader:ScrollContainer)->void:
    scroll=reader
    terms=GLOSSARY.terms(code,N.locale)

func _jump(i:int)->void:
    origin=scroll.scroll_vertical
    active=items[i].button
    scroll.scroll_vertical=int(items[i].top)-9
    items[i].back.grab_focus()

func back()->bool:
    if origin<0:return false
    scroll.scroll_vertical=origin
    origin=-1
    if is_instance_valid(active) and active.is_visible_in_tree():active.grab_focus()
    return true

func _return(i:int)->void:
    if active==items[i].button and back():return
    origin=-1
    scroll.scroll_vertical=maxi(0,roundi(items[i].line.position.y-12.))
    items[i].button.grab_focus()

func _marker(label:Label,i:int)->void:
    var item:=items[i]
    var rect:=label.get_character_bounds(item.pos)
    var button:=Button.new()
    button.flat=true
    button.name="NoteMark"+str(i+1)
    button.tooltip_text=item.title+"\n"+item.body
    button.accessibility_name=B.words("注","註","Note ")+str(i+1)+" · "+item.title
    button.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    button.pressed.connect(_jump.bind(i))
    button.add_theme_stylebox_override("normal",StyleBoxEmpty.new())
    var width:=maxf(19.,rect.size.x+8.)
    C.place(label,button,clampf(rect.get_center().x-width*.5,0.,label.size.x-width),
        maxf(0.,rect.position.y),width,minf(24.,rect.size.y))
    item.button=button
    item.line=label

func prose(parent:Control,text:String,x:float,y:float,w:float,heights:Array[Label],px:=18,spacing:=7)->float:
    if N.locale=="zh_TW":text=C.UI.text(text)
    var first:=items.size()
    var out:=""
    var normalized:=text.replace("‑","-")
    var start:=0
    # Annotate the first occurrence only, in reading order. No split between
    # the word and its raised numeral, including when the line wraps.
    while items.size()<SUPERSCRIPT.length() and items.size()-first<2 and start<text.length():
        var at:=-1
        var found:Dictionary={}
        for term in terms:
            if term.has("pos"):continue
            var position:=normalized.findn(term.match_text,start)
            if position<0:continue
            if not N.locale.begins_with("zh"):
                var finish:int=position+term.match_text.length()
                if position>0 and normalized[position-1].to_upper()!=normalized[position-1].to_lower():continue
                if finish<normalized.length() and normalized[finish].to_upper()!=normalized[finish].to_lower():continue
            if at<0 or position<at or (position==at and term.match_text.length()>found.match_text.length()):
                found=term
                at=position
        if at<0:break
        var end_of_term:int=at+found.match_text.length()
        out+=text.substr(start,end_of_term-start)+"\u202f"
        found.body=GLOSSARY.SCRIPT.convert(found.cn,N.locale) if N.locale.begins_with("zh") else found.en
        found.pos=out.length()
        out+=SUPERSCRIPT[items.size()]
        items.append(found)
        start=end_of_term
    out+=text.substr(start)
    var end:=B.prose(parent,out,x,y,w,heights,px,C.INK,false,spacing)
    if items.size()>first:
        var label:Label=heights.back()
        for i in range(first,items.size()):_marker(label,i)
    return end

func draw(parent:Control,y:float,w:float,heights:Array[Label])->float:
    if items.is_empty():return y
    y=B.chapter(parent,B.words("注释","註釋","Notes"),0.,y,w,heights)
    heights.back().name="NotesTitle"
    for i in items.size():
        var item:=items[i]
        item.top=y
        var label:="%d   %s"%[i+1,item.title]
        var back_label:=B.words("返回原文","返回原文","Back to text")
        var right:=minf(145.,w*.34)
        var bottom:=B.prose(parent,label,0.,y+4.,w-right-8.,heights,18,C.PALE,true,3)
        heights.back().name="NoteTitle"+str(i+1)
        var button:=C.button(parent,back_label,w-right,y,right,37.,_return.bind(i),"ghost","arrow--left",14)
        button.name="NoteReturn"+str(i+1)
        item.back=button
        y=B.prose(parent,item.body,0.,maxf(bottom,y+37.)+2.,w,heights,17,C.INK,false,5)+5.
        heights.back().name="NoteBody"+str(i+1)
        for source in item.sources:y=B.source(parent,source,0.,y,w)
        y+=15.
    return y
