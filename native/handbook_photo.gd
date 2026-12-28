# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Real photographs only. The gallery contains simulator renders and is
## intentionally never consulted as a substitute for an absent photograph.
const BOOK=preload("res://handbook.gd")
const C=preload("res://carbon.gd")
const LABELS=preload("res://designations.gd")
const INDEX:="res://aircraft_photos.gd"
static var entries:Dictionary={}
static var checked:=false

static func description(code:String)->Dictionary:
    if not checked:
        checked=true
        if ResourceLoader.exists(INDEX):
            var metadata:=load(INDEX) as Script
            if metadata!=null:entries=metadata.get_script_constant_map().get("DATA",{})
    return entries.get(code,{})

static func texture(code:String)->Texture2D:
    var data:=description(code)
    var path:String=data.get("path","")
    if not path.begins_with("res://reference_aircraft/") or not ResourceLoader.exists(path):return null
    if str(data.get("credit","")).is_empty() or str(data.get("license","")).is_empty():return null
    return load(path) as Texture2D

static func caption(code:String)->String:
    var data:=description(code)
    var key:="caption_en" if LABELS.locale=="en" else "caption_tw" if LABELS.locale=="zh_TW" else "caption"
    var prefix:=BOOK.words("近型实拍","近型實拍","Related variant") if data.get("related",false) else BOOK.words("实拍","實拍","Photograph")
    return prefix+"    "+str(data.get(key,data.get("caption","")))

static func unavailable()->String:
    return BOOK.words("暂无可用实拍，图为模拟机型俯视轮廓。","暫無可用實拍，圖為模擬機型俯視輪廓。","No photograph available. Simulator plan view.")

static func credit(code:String)->String:
    var data:=description(code)
    var note:=BOOK.words("等比缩放，转为 WebP","等比縮放，轉為 WebP","Resized and converted to WebP")
    if not data.get("resized",false):note=BOOK.words("原尺寸转为 WebP","原尺寸轉為 WebP","Converted to WebP at original size")
    return str(data.credit)+"   ·   "+str(data.license)+"   ·   "+note

static func citation(code:String)->String:
    var data:=description(code)
    if data.is_empty():return ""
    return "\n".join([str(data.get("title",code)),credit(code),str(data.source),str(data.license_url)])

static func _browse(url:String)->void:
    if url.begins_with("https://"):OS.shell_open(url)

static func _source(sheet:Control,title:String,url:String,x:float,y:float,w:float)->void:
    if not url.begins_with("https://"):return
    var b:=BOOK.link(sheet,title,x,y,w,_browse.bind(url),"arrow--up-right")
    b.add_theme_font_size_override("font_size",14)
    b.size.y=33.
    b.custom_minimum_size.y=0.
    b.tooltip_text=url

static func draw(sheet:Control,code:String,x:float,y:float,w:float,max_h:float,heights:Array[Label],
        action:Callable=Callable(),ident:="Reference")->float:
    var data:=description(code)
    var tex:=texture(code)
    var h:=minf(max_h,w*.56 if tex==null else w*tex.get_height()/float(tex.get_width()))
    var holder:=C.divider(sheet,x,y,w,h,C.CANVAS)
    holder.name=ident+"Frame"
    if tex==null:
        var silhouette:=preload("res://silhouette.gd").new()
        silhouette.model=code
        silhouette.active=false
        silhouette.mouse_filter=Control.MOUSE_FILTER_IGNORE
        C.place(holder,silhouette,w*.08,h*.09,w*.84,h*.82)
    else:
        var picture:=TextureRect.new()
        picture.name=ident+"Photo"
        picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        picture.mouse_filter=Control.MOUSE_FILTER_IGNORE
        picture.texture=tex
        C.place(holder,picture,0.,0.,w,h)
        if action.is_valid():
            var button:=Button.new()
            button.name=ident+"View"
            button.flat=true
            button.tooltip_text=BOOK.words("打开条目","開啟條目","Read entry") if ident=="Cover" else BOOK.words(
                "放大照片","放大照片","Enlarge photograph")
            button.accessibility_name=button.tooltip_text
            button.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
            for state in ["normal","hover","pressed"]:button.add_theme_stylebox_override(state,StyleBoxEmpty.new())
            button.pressed.connect(action)
            C.place(holder,button,0.,0.,w,h)
            var tint:=C.divider(holder,w-38.,h-38.,32.,32.,Color(0.,0.,0.,.54))
            var icon:=TextureRect.new()
            icon.texture=C.icon("arrow--right" if ident=="Cover" else "zoom--in")
            icon.mouse_filter=Control.MOUSE_FILTER_IGNORE
            icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
            C.place(tint,icon,6.,6.,20.,20.)
    y+=h+10.
    var line:=caption(code) if tex!=null else unavailable()
    y=BOOK.paragraph(sheet,line,x,y,w,15,C.INK,heights)
    heights.back().name=ident+"Caption"
    if tex!=null:
        y=BOOK.paragraph(sheet,credit(code),x,y+1.,w,14,C.MUTED,heights)
        heights.back().name=ident+"Credit"
        var half:=minf((w-41.)*.5,139.)
        var url:=str(data.get("source",""))
        var label:=BOOK.words("照片来源","照片來源","Source")
        if "commons.wikimedia.org" in url and half>=125.:label="Commons"
        _source(sheet,label,url,x,y,half-2.)
        _source(sheet,BOOK.words("使用许可","使用授權","License"),data.get("license_url",""),x+half,y,half-2.)
        if url.begins_with("https://"):
            var copy:=C.button(sheet,"",x+half*2.,y,40.,33.,DisplayServer.clipboard_set.bind(citation(code)),"ghost","link",14)
            copy.name=ident+"Copy"
            copy.tooltip_text=BOOK.words("复制出处和许可","複製出處與授權","Copy credit and license")+"\n"+citation(code)
            copy.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        y+=36.
    return y+10.
