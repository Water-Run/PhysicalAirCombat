# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Reference articles have a continuous reading column. Illustrations,
## when available, use their own controls and do not affect the flight.
const C=preload("res://carbon.gd")
const BOOK=preload("res://handbook.gd")
const CATALOG=preload("res://wiki_catalog.gd")
const FIGURE=preload("res://wiki_figure.gd")
const LABELS=preload("res://designations.gd")
const LANDMARKS=preload("res://wiki_landmarks.gd")
const STUDIES=preload("res://wiki_studies.gd")
const PHOTO=preload("res://handbook_photo.gd")
const PLATES:={"gear":"ng-bay","hydraulic":"ng-bay","radar":"sensor-F-15C","escape":"seat-MiG-29A","chute":"seat-F-15C",
    "canard":"J-10A","mixer":"Mirage-2000-5","inlet":"MiG-29A","turbofan":"engine-CFM56-7B26",
    "turbojet":"engine-J85-GE-13","burner":"engine-F404-GE-100","spool":"engine-RD-33"}
signal follow(key:String)
var sheet:Control
var content_width:=0.
var heights:Array[Label]=[]
var illustration:FIGURE
var enlarged:Control
var expanded_figure:FIGURE
var photo_view:Control
var notes:=preload("res://handbook_notes.gd").new()

func _open_photo(subject:String)->void:
    if is_instance_valid(photo_view):return
    get_node("Article").hide()
    photo_view=PHOTO.viewer(self,subject,step_back,PHOTO.number(sheet,subject))

func _enlarge(event:InputEvent=null)->void:
    if event!=null and not (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT):return
    if is_instance_valid(enlarged) or illustration==null:return
    enlarged=Control.new()
    enlarged.name="DiagramReader"
    C.place(self,enlarged,0.,0.,size.x,size.y)
    C.divider(enlarged,0.,0.,size.x,size.y,BOOK.paper())
    expanded_figure=FIGURE.new()
    var span:=minf(size.x-48.,(size.y-94.)*1.72)
    C.place(enlarged,expanded_figure,(size.x-span)*.5,62.,span,size.y-86.)
    expanded_figure.t=illustration.t
    expanded_figure.setup(illustration.kind)
    if illustration.swept:expanded_figure.get_node("Sweep").pressed.emit()
    var close:=C.button(enlarged,BOOK.words("返回图文","返回圖文","Back"),22.,12.,136.,36.,step_back,"ghost","arrow--left",15)
    close.name="CloseDiagram"
    close.grab_focus()
    get_viewport().set_input_as_handled()

func step_back()->bool:
    if is_instance_valid(photo_view):
        remove_child(photo_view)
        photo_view.queue_free()
        photo_view=null
        get_node("Article").show()
        var picture:=find_child("ReferenceView",true,false) as Button
        if picture!=null:picture.grab_focus()
        return true
    if not is_instance_valid(enlarged):return notes.back()
    illustration.get_node("DiagramPosition").value=expanded_figure.t
    if illustration.swept!=expanded_figure.swept:illustration.get_node("Sweep").pressed.emit()
    remove_child(enlarged)
    enlarged.queue_free()
    enlarged=null
    expanded_figure=null
    return true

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
    if not LABELS.locale.begins_with("zh"):
        record=CATALOG.ENGLISH.article(code,record)
        if code=="engine-D30KU154-II":
            record=record.merged({"term":"Tu-154M · Turbofan",
                "lead":preload("res://equipment_stories.gd").intro(code,"en",record.lead),
                "principle":"Each of the three engines has its own duct. A reduction in inlet pressure changes what reaches the fan, even at the same throttle setting.",
                "observe":"Compare the left, centre and right engine indications. The airframe page lists the count and combined static thrust.",
                "limits":"This engine uses a performance table and a generic turbofan diagram. No separate three-dimensional exhibit is installed."},true)
    var pad:=clampf(size.x*.036,26.,56.)
    var span:=size.x-pad*2.
    C.divider(self,0.,0.,size.x,size.y,BOOK.paper())
    var title:=catalog.title_for(code)
    var term:String=record.term
    if title.to_lower().trim_suffix("s")==term.to_lower():term=BOOK.subject(record.group)
    BOOK.header(self,title,BOOK.words("知识","知識","REFERENCE")+"    /    "+record.group,
        term,has_back,pad,span)
    var scroller:=ScrollContainer.new()
    notes.prepare(code,scroller)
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
    var y:=notes.prose(sheet,record.lead,0.,24.,w,heights,21,8)+16.
    var aux:=24. if wide else y
    if not str(record.figure).is_empty():
        var figure:=FIGURE.new()
        C.place(sheet,figure,x,aux,aside,333.)
        figure.setup(record.figure)
        illustration=figure
        figure.mouse_default_cursor_shape=CURSOR_POINTING_HAND
        figure.gui_input.connect(_enlarge)
        var expand:=C.button(sheet,BOOK.words("展开图示","展開圖示","Enlarge"),x+aside-131.,aux+338.,131.,32.,_enlarge,"ghost","expand-all",14)
        expand.name="OpenDiagram"
        aux+=375.
        var note:=PHOTO.legend(PHOTO.number(sheet,"diagram"),BOOK.words("示意图","示意圖","Diagram")+
            "    "+FIGURE.explanation(record.figure,LABELS.locale))
        aux=BOOK.paragraph(sheet,note,x,aux,aside,15,C.MUTED,heights)+14.
        heights.back().name="DiagramCaption"
    var study:=STUDIES.study(code,LABELS.locale)
    var plate:String=PLATES.get(code,"") if study.is_empty() else study[2]
    if PHOTO.available(plate):
        aux=PHOTO.draw(sheet,plate,x,aux,aside,288.,heights,_open_photo.bind(plate))
    if not wide:y=aux
    var story:=preload("res://wiki_history.gd").concept(code,LABELS.locale)
    var sections:=[
        [BOOK.words("工作原理","工作原理","Principle"),record.principle],
        [BOOK.words("资料与沿革","資料與沿革","Reference"),story],
        [BOOK.words("模拟观察","模擬觀察","In the simulator"),record.observe],
        [BOOK.words("适用范围","適用範圍","Scope"),record.limits]]
    if not study.is_empty():sections.insert(1,study)
    for row in sections:
        if str(row[1]).is_empty():continue
        y=BOOK.chapter(sheet,row[0],0.,y,w,heights)
        y=notes.prose(sheet,row[1],0.,y,w,heights)+21.
    y=notes.draw(sheet,y,w,heights)
    var sources:=LANDMARKS.sources(code)
    if sources.is_empty():sources=preload("res://wiki_references.gd").SOURCES.get(code,[])
    if not sources.is_empty():
        y=BOOK.chapter(sheet,BOOK.words("资料来源","資料來源","Sources"),0.,y,w,heights)
        for source in sources:y=BOOK.source(sheet,source,0.,y,w)
    aux=_references(catalog,record,x,aux if wide else y,aside)
    sheet.custom_minimum_size.y=maxf(y,aux)+29.

func save_reader()->Dictionary:
    var slider:=find_child("DiagramPosition",true,false) as Range
    var figure:=find_child("Diagram",true,false) as FIGURE
    if is_instance_valid(expanded_figure):
        figure=expanded_figure
        slider=figure.get_node("DiagramPosition")
    return {"expanded":is_instance_valid(enlarged),"scroll":get_node("Article").scroll_vertical,"position":slider.value if slider!=null else 0.,
        "swept":figure.swept if figure!=null else false}

func restore_reader(state:Dictionary)->void:
    var slider:=find_child("DiagramPosition",true,false) as Range
    if slider!=null:slider.value=state.position
    var sweep:=find_child("Sweep",true,false) as Button
    if sweep!=null and state.get("swept",false):sweep.pressed.emit()
    BOOK.restore_scroll(get_node("Article"),int(state.scroll))
    if state.get("expanded",false):_enlarge()
