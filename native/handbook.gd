# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Index state is independent of the active plan, rig, input profile and
## simulation. Keep only stable catalogue keys on disk, never search text.
const FILE:="user://handbook.cfg"
const FILTERS:=["全部","模型","原理","收藏","最近"]
enum Filter { ALL, MODELS, TOPICS, SAVED, RECENT }
const C=preload("res://carbon.gd")
var filter:=Filter.ALL
var starred:Array[String]=[]
var recent:Array[String]=[]
var models:Dictionary={}
var titles:Dictionary={}
var rows:Dictionary={}
var opened:=false
var file:=FILE

func open()->void:
    if opened:return
    opened=true
    if OS.get_cmdline_user_args().has("--qa"):file=""
    var cfg:=ConfigFile.new()
    if file.is_empty() or cfg.load(file)!=OK:return
    for key in ["starred","recent"]:
        var stored=cfg.get_value("reader",key,[])
        if not stored is Array:continue
        var into:Array=starred if key=="starred" else recent
        for item in stored:
            if item is String and item.length()<96 and not item in into:into.append(item)

func index(entries:Array,catalog:RefCounted)->void:
    open()
    titles.clear()
    models.clear()
    rows.clear()
    for row in entries:
        var key:String=row[0]
        titles[key]=row[2]
        rows[key]=row
        if key.begins_with("air/") or key.begins_with("load/"):
            models[key]=true
        elif key.begins_with("wiki/") and catalog.articles[key.get_slice("/",1)].has("model"):
            models[key]=true

func store()->void:
    if file.is_empty():return
    var cfg:=ConfigFile.new()
    cfg.set_value("reader","starred",starred)
    cfg.set_value("reader","recent",recent)
    if cfg.save(file)!=OK:push_warning("无法保存手册收藏和阅读记录。")

func visit(key:String)->void:
    open()
    if key=="start" or (not recent.is_empty() and recent[0]==key):return
    recent.erase(key)
    recent.push_front(key)
    if recent.size()>32:recent.pop_back()
    store()

func toggle(key:String)->void:
    if key in starred:starred.erase(key)
    else:starred.push_front(key)
    store()

func filtered(entries:Array)->Array:
    if filter==Filter.ALL:return entries
    if filter==Filter.MODELS:return entries.filter(func(row):return row[0] in models)
    if filter==Filter.TOPICS:return entries.filter(func(row):return row[0].begins_with("wiki/") and row[0] not in models)
    var out:=[]
    for key in (starred if filter==Filter.SAVED else recent):
        if rows.has(key):out.append(rows[key])
    return out

static func header(page:Control,title:String,category:String,description:String,back:bool,
        pad:float,width:float,tools:float=0.)->void:
    var text_width:=maxf(180.,width-tools)
    var px:=clampi(floori(33.*text_width/maxf(1.,C.font(1).get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,33).x)),17,33)
    C.divider(page,0.,0.,page.size.x,119.,C.PANEL)
    C.divider(page,0.,118.,page.size.x,1.,C.RULE)
    C.label(page,"飞行百科    /    "+category,pad,7.,width-260.,30.,15,C.PALE,1).name="ArticlePath"
    var heading:=C.label(page,title,pad-1.,33.,text_width,47.,px,C.INK,1)
    heading.name="ArticleTitle"
    heading.tooltip_text=title
    heading.mouse_filter=Control.MOUSE_FILTER_PASS
    C.label(page,description,pad,79.,text_width,29.,15,C.MUTED).name="ArticleSubtitle"
    if back:
        var btn:=C.button(page,"返回上页",page.size.x-pad-245.,6.,132.,34.,page.follow.emit.bind("back"),"ghost","arrow--left",15)
        btn.name="ArticleBack"
        btn.tooltip_text="返回上一个词条    Esc"

static func paragraph(parent:Control,note:String,x:float,y:float,w:float,px:int,ink:Color,heights:Array[Label])->float:
    if note.is_empty():return y
    var measured:=C.font().get_multiline_string_size(note,HORIZONTAL_ALIGNMENT_LEFT,w-6.,px)
    var text:=C.label(parent,note,x,y,w,ceilf(measured.y)+6.,px,ink)
    text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    text.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    text.add_theme_constant_override("line_spacing",4)
    text.size.y=maxf(text.size.y,(text.get_line_height()+4.)*text.get_line_count()+5.)
    heights.append(text)
    return y+text.size.y

static func fit(button:Button,width:float,px:int,min_px:=13)->void:
    var length:=C.font(0).get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    var available:=width-(58. if button.icon!=null else 27.)
    var adjusted:=clampi(floori(px*available/maxf(1.,length)),min_px,px)
    button.add_theme_font_size_override("font_size",adjusted)
    if C.font().get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,adjusted).x>available:
        button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        button.custom_minimum_size.y=maxf(button.custom_minimum_size.y,53.)
        button.size.y=maxf(button.size.y,53.)
