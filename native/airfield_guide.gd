# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const BOOK=preload("res://handbook.gd")
## The handbook has its own camera and never changes the flight plan.
const C=preload("res://carbon.gd")
const GEO=preload("res://geo.gd")
const CHART=preload("res://navmap.gd")
static var folder:=""
static var places:Dictionary={}
static var english:Dictionary={}
static var references:Dictionary={}
static var alt_names:Dictionary={}
var reference_only:=false
static var photos:Dictionary={}
signal select(index:int)
signal expanded(full:bool)
var chart:=CHART.new()
var picture:=TextureRect.new()
var model_picture:=TextureRect.new()
var scroller:=ScrollContainer.new()
var body:=Control.new()
var typeface:Array[Label]=[]
var selected_media:=""
var figure_ids:Dictionary={}
var site_reference:Dictionary={}
var chart_installed:=false
var origin:=GEO.new()
const NAMES=preload("res://designations.gd")
const SCRIPT=preload("res://zh_script.gd")
var readout:=Control.new()
var full_photo:=Control.new()
var full_map:=Control.new()
var chart_area:=Rect2()
var layer_buttons:Array[Button]=[]
static var last_center:=Vector2i(-1,-1)
static var satellite:Texture2D
static var bounds:=Vector4()

# Reuse the same north-up, one-degree surface tiles as the flight renderer.
# Keep just one small local mosaic, including both sides of a tile boundary.
static func _surface(origin:GEO)->void:
    const RES:=1500
    const EDGE:=900
    var middle:=Vector2i(roundi(origin.lon*RES),roundi(origin.lat*RES))
    if middle==last_center:return
    var corner:=middle-Vector2i(EDGE/2,EDGE/2)
    var west:=floori(corner.x/float(RES))
    var south:=floori(corner.y/float(RES))
    var window:=Rect2i(corner,Vector2i(EDGE,EDGE))
    var image:=Image.create_empty(EDGE,EDGE,false,Image.FORMAT_RGB8)
    image.fill(Color("12414e"))
    for x in range(west,west+2):
        for y in range(south,south+2):
            var tile:=Rect2i(x*RES,y*RES,RES,RES)
            if not window.intersects(tile):continue
            var path:=folder.trim_suffix("airfield-guide/")+"surface/N%02dE%03d.webp"%[y,x]
            if not FileAccess.file_exists(path):continue
            var page:=Image.load_from_file(path)
            if page==null or page.get_size()!=tile.size:continue
            page.convert(Image.FORMAT_RGB8)
            var shared:=tile.intersection(window)
            var src:=Vector2i(shared.position.x-tile.position.x,tile.end.y-shared.end.y)
            var dst:=Vector2i(shared.position.x-window.position.x,window.end.y-shared.end.y)
            image.blit_rect(page,Rect2i(src,shared.size),dst)
    image.generate_mipmaps()
    satellite=ImageTexture.create_from_image(image)
    last_center=middle
    bounds=Vector4(corner.x,window.end.y,EDGE,-EDGE)/float(RES)

func _toggle_layer()->void:
    var aerial:=chart.layer_index!=1
    chart.layer(1 if aerial else 0)
    for button in layer_buttons:button.text="看地形" if aerial else "看影像"


static func install(data:String)->void:
    folder=data+"/airfield-guide/"
    places=JSON.parse_string(FileAccess.get_file_as_string(folder+"places.json"))
    photos=JSON.parse_string(FileAccess.get_file_as_string(folder+"photos.json"))
    english={}
    if FileAccess.file_exists(folder+"places-en.json"):
        var records:Variant=JSON.parse_string(FileAccess.get_file_as_string(folder+"places-en.json"))
        if records is Dictionary:english=records
    last_center=Vector2i(-1,-1)
    references.clear()
    alt_names.clear()
    if FileAccess.file_exists(folder+"catalog.json"):
        var data_:Variant=JSON.parse_string(FileAccess.get_file_as_string(folder+"catalog.json"))
        if data_ is Dictionary and data_.get("format")==1:
            for row in data_.entries:
                if not row.scene_id.is_empty():
                    alt_names[row.scene_id]=reference_terms(row)
                else:references[row.key]=row

static func _record(f:Dictionary)->Dictionary:
    var item:Dictionary=places.get(f.id,{})
    if not NAMES.locale.begins_with("zh") and english.has(f.id):return item.merged(english[f.id],true)
    return item

static func article(f:Dictionary)->Dictionary:
    var place:=_record(f)
    var runway:Dictionary=place.get("runways",{}).get(f.end,{})
    return {"place":place.get("place",f.name),"story":place.get("story",""),
        "note":place.get("notes",{}).get(f.end,runway.get("note","")),"photo":runway.get("photo",""),
        "reference":place.get("reference","")}

static func field_name(f:Dictionary,short:=false)->String:
    var site:Dictionary=places.get(f.id,{})
    var original:=str(site.get("local_name",f.name))
    if NAMES.local_place_names:return original
    if NAMES.locale.begins_with("zh"):
        var name_:=str(f.name) if short else original
        return SCRIPT.convert(name_,NAMES.locale)
    var name_en:=str(site.get("english_name",""))
    if name_en.is_empty():return original
    return name_en.trim_suffix(" International Airport").trim_suffix(" Airport") if short else name_en

static func keywords(f:Dictionary)->String:
    var p:=article(f)
    var d:Dictionary=places.get(f.id,{})
    var original:=str(d.get("local_name",f.name))
    return " ".join(PackedStringArray([f.name,original,SCRIPT.convert(original,"zh_CN"),SCRIPT.convert(original,"zh_TW"),
        d.get("english_name",""),d.get("iata",""),d.get("category",""),d.get("status",""),
        f.id,f.end,f.opposite,p.place,p.story,p.note,alt_names.get(f.id,"")]))

static func reference_name(row:Dictionary)->String:
    if NAMES.local_place_names and not row.local_name.is_empty():return row.local_name
    if not NAMES.locale.begins_with("zh") and not row.english_name.is_empty():return row.english_name
    return SCRIPT.convert(row.name,NAMES.locale)

static func reference_terms(row:Dictionary)->String:
    var names:=[row.name,row.local_name,row.english_name," ".join(row.aliases),row.region,row.category,row.status]
    var original:=" ".join(names)
    return original+" "+SCRIPT.convert(original,"zh_CN")+" "+SCRIPT.convert(original,"zh_TW")

func open_reference(row:Dictionary)->void:
    name="AirfieldGuide"
    reference_only=true
    var pad:=clampf(size.x*.036,26.,56.)
    var w:=size.x-2.*pad
    C.full(self,readout)
    C.divider(readout,0.,0.,size.x,size.y,BOOK.paper())
    C.label(readout,"飞行手册    /    机场资料    /    "+str(row.category),pad,8.,w-265.,34.,14,C.PALE,1)
    var title:=C.label(readout,reference_name(row),pad,48.,w,48.,32,C.INK,1)
    title.name="AirportTitle"
    title.add_theme_font_override("font",BOOK.serif(true))
    C.place(readout,scroller,pad,104.,w+18.,size.y-112.)
    body.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroller.add_child(body)
    var y:=_paragraph(str(row.region)+"    ·    "+str(row.status),0.,0.,w,17,C.PALE)+18.
    C.divider(body,0.,y,w)
    y=_paragraph(row.reason,0.,y+20.,w,18,C.INK)+8.
    y=_paragraph("此条目只收录公开资料，飞行计划中没有对应的起降跑道。",0.,y,w,16,C.MUTED)+24.
    var terms:=PackedStringArray()
    for item in [row.local_name,row.english_name]+row.aliases:
        if not item.is_empty() and item!=title.text and not terms.has(item):terms.append(item)
    if not terms.is_empty():
        C.label(body,"其他名称与代号",0.,y,w,34.,16,C.MUTED,1)
        y=_paragraph("    /    ".join(terms),0.,y+40.,w-23.,18)+25.
    C.divider(body,0.,y,w)
    for source in row.sources:
        var domain:=str(source).get_slice("/",2).trim_prefix("www.")
        _source(domain,source,body,0.,y+6.,minf(382.,w))
        y+=43.
    body.custom_minimum_size.y=y+23.
    # Unparented chart and image surfaces are not used for records.
    for unused in [picture,model_picture,chart,full_photo,full_map]:unused.free()

func _paragraph(value:String,x:float,y:float,w:float,px:=16,color:=C.INK)->float:
    if value.is_empty():return y
    var end:=BOOK.paragraph(body,value,x,y,w,px,color,typeface)
    typeface.back().set_meta("body_copy",true)
    return end

func _image(key:String)->Texture2D:
    if not key.is_valid_filename() or not photos.has(key):return null
    var path:=folder+key+".jpg"
    if not FileAccess.file_exists(path):return null
    var image:=Image.load_from_file(path)
    if image==null or image.is_empty():return null
    image.generate_mipmaps()
    return ImageTexture.create_from_image(image)

func _plate(view:TextureRect,key:String,caption:String,area:Rect2,tag:String)->void:
    figure_ids[key]=figure_ids.size()+1
    caption=preload("res://handbook_photo.gd").legend(figure_ids[key],C.UI.text(caption))
    var bg:=C.divider(body,area.position.x,area.position.y,area.size.x,area.size.y,C.CANVAS)
    view.texture=_image(key)
    view.name=tag
    view.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    view.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    view.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    C.place(body,view,area.position.x,area.position.y,area.size.x,area.size.y)
    view.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var expand:=Button.new()
    expand.name=tag+"Zoom"
    expand.flat=true
    expand.tooltip_text=caption
    expand.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    expand.pressed.connect(_open_media.bind(key))
    for state in ["normal","hover","pressed"]:expand.add_theme_stylebox_override(state,StyleBoxEmpty.new())
    C.place(body,expand,area.position.x,area.position.y,area.size.x,area.size.y)
    var zoom:=C.button(body,"",area.end.x-42.,area.end.y-42.,35.,35.,_open_media.bind(key),"dark","zoom--in",15)
    zoom.tooltip_text=caption
    zoom.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var label:=C.label(body,caption,area.position.x,area.end.y+2.,area.size.x,32.,
        BOOK.point_size(caption,C.font(),area.size.x-3.,14,11),C.MUTED)
    label.name=tag+"Caption"
    label.tooltip_text=caption
    bg.mouse_filter=Control.MOUSE_FILTER_IGNORE

func _open_media(key:String)->void:
    if not photos.has(key):return
    var tex:=model_picture.texture if key==site_reference.model else picture.texture if key==site_reference.satellite else _image(key)
    if tex==null:return
    selected_media=key
    for child in full_photo.get_children():
        full_photo.remove_child(child)
        child.queue_free()
    var meta:Dictionary=photos[key]
    var w:=size.x-56.
    var h:=size.y
    var large:=TextureRect.new()
    large.texture=tex
    large.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    large.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    large.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    C.place(full_photo,large,28.,62.,w,h-186.)
    var heading:=str(meta.caption)
    if figure_ids.has(key):heading=preload("res://handbook_photo.gd").legend(figure_ids[key],heading)
    C.label(full_photo,heading,28.,10.,w-182.,42.,BOOK.point_size(heading,C.font(1),w-182.,20,12),C.INK,1)
    C.label(full_photo,meta.name,28.,h-120.,w,31.,15,C.MUTED)
    C.label(full_photo,"%s    ·    %s    ·    %s"%[meta.artist,meta.year,meta.license],28.,h-90.,w,31.,16,C.INK)
    _source("图片来源",meta.source,full_photo,28.,h-50.,133.)
    _source("使用许可",meta.terms,full_photo,172.,h-50.,133.)
    C.button(full_photo,"返回机场",size.x-186.,10.,153.,42.,_display.bind(0),"secondary","arrow--left",16)
    _display(1)

func _source(label:String,uri:String,parent:Control,x:float,y:float,w:float)->void:
    var follow:=func():
        if uri.begins_with("https://"):OS.shell_open(uri)
    var link:=C.button(parent,label,x,y,w,38.,follow,"ghost","launch",15)
    link.tooltip_text=uri
    link.disabled=not uri.begins_with("https://")

func setup(fields:Array,index:int,atlas:Texture2D)->void:
    name="AirfieldGuide"
    var f:Dictionary=fields[index]
    var entry:=_record(f)
    site_reference=entry
    var p:=article(f)
    var pad:=clampf(size.x*.035,20.,48.)
    var w:=floorf(size.x-2.*pad)
    var h:=size.y
    var compact:=w<815.
    var switchers:=[]
    for i in fields.size():
        if fields[i].id==f.id:switchers.append(i)
    C.full(self,readout)
    C.divider(readout,0.,0.,size.x,size.y,BOOK.paper())
    var code:=str(f.id)
    var iata:=str(entry.get("iata",""))
    if iata!="" and iata!="—":code+="   /   "+iata
    C.label(readout,BOOK.words("飞行手册    /    机场","飛行手冊    /    機場","FLIGHT MANUAL    /    Airfields")+"    /    "+code,
        pad,7.,maxf(162.,w-247.),30.,14,C.PALE,1)
    var name_:=field_name(f)
    var has_photo:bool=not p.photo.is_empty() and p.photo!=entry.get("satellite","") and photos.has(p.photo)
    var buttons_w:=(105. if compact else 130.)*(2 if has_photo else 1)
    var heading:=C.label(readout,name_,pad,40.,w-buttons_w-23.,50.,32,C.INK,1)
    heading.name="AirportTitle"
    heading.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
    heading.add_theme_font_override("font",BOOK.serif(true))
    var fit:=clampi(floori(32.*heading.size.x/maxf(1.,BOOK.serif(true).get_string_size(name_,HORIZONTAL_ALIGNMENT_LEFT,-1,32).x)),18,32)
    heading.add_theme_font_size_override("font_size",fit)
    var bwidth:=105. if compact else 130.
    if has_photo:
        C.button(readout,"历史照片",pad+w-2.*bwidth,46.,bwidth-4.,40.,_open_media.bind(p.photo),"secondary","" if compact else "camera",15).name="ViewPhoto"
    C.button(readout,"查看航图",pad+w-bwidth,46.,bwidth,40.,_display.bind(2),"secondary","" if compact else "location",15).name="ViewChart"
    scroller.name="AirportRecord"
    scroller.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(readout,scroller,pad,102.,w+19.,h-106.)
    body.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroller.add_child(body)
    var gap:=16.
    var left:=floorf((w-gap)*.632)
    var right:=w-gap-left
    var x2:=left+gap
    var height:=roundf(left*.5625)
    chart_area=Rect2(0.,0.,left,height)
    figure_ids.clear()
    _plate(model_picture,entry.model,"游戏内模型    ·    "+str(entry.status),chart_area,"AirportModel")
    var sat:Dictionary=photos.get(entry.satellite,{})
    var photo_h:=minf(height,roundf(right*.5625))
    if height-photo_h<112.:photo_h=height
    _plate(picture,entry.satellite,"卫星影像    ·    "+str(sat.get("year","")),Rect2(x2,0.,right,photo_h),"AirportSatellite")
    if photo_h<height:
        C.divider(body,x2,photo_h+40.,right)
        C.label(body,"Sentinel-2    ·    ESA WorldCover",x2,photo_h+49.,right,26.,14,C.MUTED)
        var label_en:=str(entry.get("english_name",""))
        var other:=label_en if name_!=label_en else str(entry.get("iata",""))
        if height-photo_h>=131. and other!=iata:_paragraph(other,x2,photo_h+80.,right-6.,16,C.INK)
        C.label(body,code,x2,height-3.,right,29.,18,C.PALE,2)
    var y:=height+44.
    C.divider(body,0.,y,w,1.,C.RULE)
    var facts:=[["类别",entry.category],["飞行区标准",entry.standard],["建设时间",entry.construction],["通航时间",entry.opened]]
    var cols:=2 if compact else 4
    var cw:=floorf(w/cols)
    for r in range(0,4,cols):
        var end:=y
        for j in cols:
            var fact:Array=facts[r+j]
            C.label(body,fact[0],j*cw,y+7.,cw-10.,24.,14,C.MUTED)
            var value:=str(fact[1])
            end=maxf(end,_paragraph(value if not value.is_empty() else "未查到可靠记录",j*cw,y+33.,cw-12.,16))
        y=end+8.
    C.divider(body,0.,y,w,1.,C.RULE)
    y+=10.
    var story:=str(entry.story)
    var history:=str(entry.history)
    y=_paragraph(story,0.,y,w-6.,17)+6.
    if history!=story:y=_paragraph(history,0.,y,w-6.,16,C.MUTED)+8.
    C.label(body,"跑道",0.,y,107.,38.,20,C.INK,1)
    var widths:=[.19,.30,.30,.21]
    var headers:=["方向","资料尺寸","场景尺寸","场景标高"]
    y+=40.
    var xx:=0.
    for j in widths.size():
        C.label(body,headers[j],xx+9.,y,w*widths[j]-14.,30.,14,C.MUTED)
        xx+=w*widths[j]
    y+=32.
    for k in switchers:
        var r:Dictionary=fields[k]
        var detail:Dictionary=entry.runways.get(r.end,{})
        var button:=C.button(body,str(r.end)+" / "+str(r.opposite),0.,y,w*widths[0]-6.,43.,select.emit.bind(k),"selected" if k==index else "secondary","",15)
        button.tooltip_text="定位跑道 "+str(r.end)
        button.name="Runway"+str(r.end)
        var values:=[str(detail.get("published","—")),"%d × %d m"%[r.length,r.width],"%d m"%roundi(r.alt)]
        xx=w*widths[0]
        var next_y:=y+47.
        for j in 3:
            next_y=maxf(next_y,_paragraph(values[j],xx+9.,y+10.,w*widths[j+1]-12.,15)+7.)
            xx+=w*widths[j+1]
        y=next_y
        C.divider(body,0.,y,w,1.,C.RULE)
        y+=4.
    if not p.note.is_empty() and p.note not in ["场景尺寸取自模拟器。公开数据按资料原值列出。","Published measurements are shown alongside the dimensions used in the simulation."]:
        y=_paragraph(p.note,0.,y+6.,w-15.,15,C.MUTED)+5.
    var apron:=str(f.id)+"-apron"
    if photos.has(apron):
        var apron_width:=minf(w,620.)
        var apron_height:=apron_width*9./16.
        _plate(TextureRect.new(),apron,C.UI.text("机坪近景"),Rect2(0.,y+10.,apron_width,apron_height),"ApronView")
        y+=apron_height+55.
    var sources:Array=entry.get("sources",[p.reference])
    var x:=0.
    for j in sources.size():
        if x+143.>w:x=0.;y+=40.
        _source("机场资料 "+str(j+1),str(sources[j]),body,x,y,139.)
        x+=141.
    body.custom_minimum_size.y=y+64.
    origin.set_origin(GEO.field_location(f,f.length*.5))
    chart.embedded=true
    chart.source_root=folder.trim_suffix("/airfield-guide/")
    C.place(self,chart,18.,68.,size.x-36.,size.y-86.)
    chart.open(atlas,fields,origin)
    chart.span=clampf(f.length*3.1,6900.,13200.)
    chart.layer(1)
    chart.sync({"atlas_only":true,"state":{"time":0.},"selected_runway":index})
    chart.hide()
    C.full(self,full_photo)
    C.full(self,full_map)
    full_map.mouse_filter=Control.MOUSE_FILTER_IGNORE
    C.label(full_map,"%s    /    %s    %s / %s"%[name_,f.id,f.end,f.opposite],pad,12.,maxf(152.,w-310.),42.,21,C.INK,1)
    layer_buttons.append(C.button(full_map,"看地形",pad+w-282.,10.,119.,42.,_toggle_layer,"ghost","",16))
    C.button(full_map,"返回机场",pad+w-152.,10.,152.,42.,_display.bind(0),"default","arrow--left",16)
    _display(0)

func _display(mode:int)->void:
    expanded.emit(mode!=0)
    readout.visible=mode==0
    full_photo.visible=mode==1
    full_map.visible=mode==2
    chart.visible=mode==2
    if mode==2:
        if not chart_installed:
            _surface(origin)
            chart.chart.set_shader_parameter("inset_map",satellite)
            chart.chart.set_shader_parameter("inset_bounds",bounds)
            chart_installed=true
        chart.refresh()

func step_back()->bool:
    if reference_only or readout.visible:return false
    _display(0)
    return true

func save_reader()->Dictionary:
    if reference_only:return {"scroll":scroller.scroll_vertical}
    return {"detail":1 if full_photo.visible else 2 if full_map.visible else 0,
        "media":selected_media,"scroll":scroller.scroll_vertical,"scale":chart.span,
        "offset":chart.offset/maxf(1.,chart.size.y),"layer":chart.layer_index}

func restore_reader(saved:Dictionary)->void:
    if reference_only:
        BOOK.restore_scroll(scroller,int(saved.get("scroll",0)))
        return
    if saved.get("detail",0)==1:_open_media(saved.get("media",site_reference.model))
    else:_display(saved.get("detail",0))
    if chart.layer_index!=saved.get("layer",1):_toggle_layer()
    chart.span=saved.get("scale",chart.span)
    chart.offset=saved.get("offset",Vector2.ZERO)*chart.size.y
    BOOK.restore_scroll(scroller,int(saved.get("scroll",0)))
    chart.refresh()
