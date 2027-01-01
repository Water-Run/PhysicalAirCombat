# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Index state is independent of the active plan, rig, input profile and
## simulation. Keep only stable catalogue keys on disk, never search text.
const FILE:="user://handbook.cfg"
const FILTERS:=["全部","模型","知识","收藏","最近"]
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
    if filter==Filter.TOPICS:return entries.filter(func(row):return row[0]!="start" and row[0] not in models)
    var out:=[]
    for key in (starred if filter==Filter.SAVED else recent):
        if rows.has(key):out.append(rows[key])
    return out

static var roman:Font
static var roman_bold:Font

static func words(cn:String,tw:String,en:String)->String:
    return preload("res://ui_language.gd").choose(cn,tw,en)

const SUBJECTS:={
    "四发涡桨重型运输机":["四發渦槳重型運輸機","Heavy turboprop freighter"],
    "双排对转涡桨发动机":["雙排對轉渦槳發動機","Contra-rotating turboprop"],
    "机体":["機體","Aircraft"], "机体图鉴":["機體","Aircraft"], "可驾驶":["可駕駛","Flyable"],
    "操作":["操作","Controls"], "地图":["地圖","Maps"], "发动机":["發動機","Engines"],
    "雷达":["雷達","Radar"], "挂载图鉴":["掛載","Stores"], "挂载":["掛載","Stores"],
    "救生系统":["救生系統","Escape systems"], "飞行原理":["飛行原理","Flight principles"],
    "操纵面":["操縱面","Flight controls"], "机载系统":["機載系統","Aircraft systems"],
    "仪表与导航":["儀表與導航","Instruments and navigation"], "结构与损伤":["結構與損傷","Structure and damage"],
    "加力涡扇":["後燃渦扇","Afterburning turbofan"],"加力涡喷":["後燃渦噴","Afterburning turbojet"],
    "高涵道比涡扇":["高涵道比渦扇","High-bypass turbofan"],"低涵道比涡扇":["低涵道比渦扇","Low-bypass turbofan"],
    "双发制空战斗机":["雙發制空戰鬥機","Air superiority fighter"], "双发前线战斗机":["雙發前線戰鬥機","Front-line fighter"],
    "单发轻型战斗机原型机":["單發輕型戰鬥機原型機","Light fighter prototype"],
    "单发轻型战斗机":["單發輕型戰鬥機","Light fighter"],"双发轻型战斗机":["雙發輕型戰鬥機","Twin-engine light fighter"],
    "双发窄体客机":["雙發窄體客機","Twin-engine airliner"],"三发窄体客机":["三發窄體客機","Three-engine airliner"],
    "三发中程客机":["三發中程客機","Medium-range airliner"],"四发远程宽体客机":["四發遠程寬體客機","Long-range widebody"],
    "双发全天候截击机":["雙發全天候截擊機","All-weather interceptor"],"单发鸭式战斗机":["單發鴨式戰鬥機","Canard fighter"],
    "红外":["紅外","Infrared"],"红外训练挂载":["紅外訓練掛載","Infrared training store"],
    "雷达训练挂载":["雷達訓練掛載","Radar training store"],"副油箱":["副油箱","External tank"],
    "美国":["美國","United States"],"苏联":["蘇聯","Soviet Union"],"中国":["中國","China"]}

static func subject(term:String)->String:
    var parts:=term.split("    /    ")
    for i in parts.size():
        var label:=parts[i]
        if SUBJECTS.has(label):parts[i]=words(label,SUBJECTS[label][0],SUBJECTS[label][1])
    return "    /    ".join(parts)

static func paper()->Color:
    return Color("fffefa") if C.LIGHT else Color("191c20")

static func serif(bold:=false)->Font:
    if roman==null:
        for heavy in [false,true]:
            var body:=SystemFont.new()
            body.font_names=PackedStringArray(["Georgia","Times New Roman","Liberation Serif","Noto Serif","serif"])
            body.font_weight=700 if heavy else 400
            var chinese:=SystemFont.new()
            chinese.font_names=PackedStringArray(["Songti SC","SimSun","PMingLiU","Noto Serif CJK SC","Source Han Serif SC"])
            chinese.font_weight=700 if heavy else 400
            chinese.fallbacks=[C.font(1 if heavy else 0)]
            body.fallbacks=[chinese]
            if heavy:roman_bold=body
            else:roman=body
    return roman_bold if bold else roman

static func prose(parent:Control,text:String,x:float,y:float,w:float,heights:Array[Label],
        px:=19,ink:=C.INK,bold:=false,spacing:=7)->float:
    if text.is_empty():return y
    var face:=serif(bold)
    var label:=C.label(parent,text,x,y,w,28.,px,ink)
    label.add_theme_font_override("font",face)
    label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    label.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    label.add_theme_constant_override("line_spacing",spacing)
    var measured:=face.get_multiline_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,w-4.,px)
    label.size.y=ceilf(maxf(measured.y+spacing*(label.get_line_count()-1),
        (label.get_line_height()+spacing)*label.get_line_count())+4.)
    heights.append(label)
    return y+label.size.y

static func chapter(parent:Control,title:String,x:float,y:float,w:float,heights:Array[Label])->float:
    C.divider(parent,x,y,w,1.,C.RULE)
    C.divider(parent,x,y,42.,3.,C.PALE)
    return prose(parent,title,x,y+12.,w,heights,23,C.INK,true,4)+5.

static func link(parent:Control,title:String,x:float,y:float,w:float,action:Callable,icon:="arrow--right")->Button:
    var b:=C.button(parent,title,x,y,w,42.,action,"ghost",icon,16)
    b.alignment=HORIZONTAL_ALIGNMENT_LEFT
    b.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    b.tooltip_text=title
    fit(b,w,16)
    return b

static func source(parent:Control,entry:Array,x:float,y:float,w:float)->float:
    var url:String=entry[1]
    if not url.begins_with("https://"):return y
    var button:=link(parent,entry[0],x,y,w,OS.shell_open.bind(url),"arrow--up-right")
    button.tooltip_text=url
    return y+button.size.y+2.

static func restore_scroll(scroll:ScrollContainer,offset:int)->void:
    if scroll==null:return
    if scroll.is_inside_tree():
        var pending:WeakRef=weakref(scroll)
        scroll.get_tree().process_frame.connect(func():
            var reader:=pending.get_ref() as ScrollContainer
            if reader!=null and reader.is_inside_tree():reader.scroll_vertical=offset,CONNECT_ONE_SHOT)
    else:scroll.set_deferred("scroll_vertical",offset)

static func header(page:Control,title:String,category:String,description:String,back:bool,
        pad:float,width:float,tools:float=0.)->void:
    var heading_span:=maxf(180.,width-tools)
    var px:=point_size(title,serif(true),heading_span,35,17)
    C.divider(page,0.,0.,page.size.x,119.,paper())
    C.divider(page,pad,118.,width,1.,C.RULE)
    var path:=words("飞行手册","飛行手冊","FLIGHT MANUAL")+"     /     "+subject(category)
    C.label(page,path,pad,7.,maxf(150.,width-260.),30.,14,C.PALE,1).name="ArticlePath"
    var heading:=C.label(page,title,pad-1.,33.,heading_span,47.,px,C.INK)
    heading.add_theme_font_override("font",serif(true))
    heading.name="ArticleTitle"
    heading.tooltip_text=title
    heading.mouse_filter=Control.MOUSE_FILTER_PASS
    C.label(page,subject(description),pad,79.,heading_span,29.,15,C.MUTED).name="ArticleSubtitle"
    if back:
        var btn:=C.button(page,words("返回上页","返回上頁","Back"),page.size.x-pad-245.,6.,132.,34.,
            page.follow.emit.bind("back"),"ghost","arrow--left",15)
        btn.name="ArticleBack"
        btn.tooltip_text=words("返回上一个词条","返回上個詞條","Previous entry")+"    Esc"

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

# The catalogue stores a stable source string. TextServer shapes the
# translated caption, which can be much wider than its source.
static func text_width(caption:String,font:Font,px:int)->float:
    return font.get_string_size(C.UI.text(caption),HORIZONTAL_ALIGNMENT_LEFT,-1,px).x

static func point_size(caption:String,font:Font,width:float,px:int,smallest:int)->int:
    var size:=px
    while size>smallest and text_width(caption,font,size)>width:size-=1
    return size

static func fit(button:Button,width:float,px:int,min_px:=13)->void:
    var length:=text_width(button.text,C.font(),px)
    var available:=width-(58. if button.icon!=null else 27.)
    var adjusted:=clampi(floori(px*available/maxf(1.,length)),min_px,px)
    button.add_theme_font_size_override("font_size",adjusted)
    if text_width(button.text,C.font(),adjusted)>available:
        button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        button.custom_minimum_size.y=maxf(button.custom_minimum_size.y,53.)
        button.size.y=maxf(button.size.y,53.)
