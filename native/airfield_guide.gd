# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const BOOK=preload("res://handbook.gd")
## The handbook has its own camera and never changes the flight plan.
const C=preload("res://carbon.gd")
const GEO=preload("res://geo.gd")
const CHART=preload("res://navmap.gd")
static var folder:=""
static var places:Dictionary={}
static var photos:Dictionary={}
signal select(index:int)
signal expanded(full:bool)
var chart:=CHART.new()
var picture:=TextureRect.new()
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

static func article(f:Dictionary)->Dictionary:
    var place:Dictionary=places.get(f.id,{})
    var runway:Dictionary=place.get("runways",{}).get(f.end,{})
    return {"place":place.get("place",f.name),"story":place.get("story",""),
        "note":runway.get("note",""),"photo":runway.get("photo",""),
        "reference":place.get("reference","")}

static func keywords(f:Dictionary)->String:
    var p:=article(f)
    return " ".join(PackedStringArray([f.name,f.id,f.end,f.opposite,p.place,p.story,p.note]))

func _text(value:String,x:float,y:float,w:float,h:float,font_size:int)->void:
    var label:=C.label(readout,value,x,y,w,h,font_size,C.INK)
    label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    label.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    label.add_theme_constant_override("line_spacing",5)
    label.set_meta("body_copy",true)

func _source(label:String,uri:String,parent:Control,x:float,y:float,w:float)->void:
    var follow:=func():
        if uri.begins_with("https://"):OS.shell_open(uri)
    var link:=C.button(parent,label,x,y,w,38.,follow,"ghost","launch",15)
    link.tooltip_text=uri
    link.disabled=not uri.begins_with("https://")

func setup(fields:Array,index:int,atlas:Texture2D)->void:
    name="AirfieldGuide"
    var f:Dictionary=fields[index]
    var p:=article(f)
    var photo:Dictionary=photos.get(p.photo,{})
    var pad:=clampf(size.x*.037,22.,48.)
    var w:=size.x-2.*pad
    var narrow:=w<990.
    var left:=floorf((w-20.)*(.566 if narrow else .616))
    var right:=w-20.-left
    var x2:=pad+left+20.
    var h:=size.y
    var top:=112. if h>730. else 92.
    var height:=clampf(h-353.,190.,minf(490.,left*.65))
    var bottom:=top+height
    var font_size:=17 if narrow or h<760. else 19
    var switchers:=[]
    for i in fields.size():
        if fields[i].id==f.id:switchers.append(i)
    C.full(self,readout)
    C.divider(readout,0.,0.,size.x,size.y,BOOK.paper())
    C.label(readout,BOOK.words("飞行手册    /    机场","飛行手冊    /    機場","FLIGHT MANUAL    /    Airfields")+
        "    /    "+p.place+"    ·    "+f.id,pad,12.,left,30.,14,C.PALE,1)
    var title:=C.label(readout,f.name+BOOK.words("机场","機場"," Airport"),pad,39.,left,top-44.,31 if narrow else 35,C.INK)
    title.add_theme_font_override("font",BOOK.serif(true))
    for j in switchers.size():
        var next_index:int=switchers[j]
        var r:Dictionary=fields[next_index]
        var label:="RWY  %s / %s"%[r.end,r.opposite]
        var bw:=minf(162.,(right-4.)/switchers.size())
        var xx:=size.x-pad-(switchers.size()-j)*(bw+3.)+3.
        var button:=C.button(readout,label,xx,top-51.,bw,43.,select.emit.bind(next_index),
            "selected" if index==next_index else "default","",16)
        button.tooltip_text="查看 "+r.name+" "+r.end+" 的场景起点"
        button.name="Runway"+str(r.end)

    var image:=Image.load_from_file(folder+str(p.photo)+".jpg")
    if image!=null and not image.is_empty():picture.texture=ImageTexture.create_from_image(image)
    picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
    C.place(readout,picture,x2,top,right,height)
    picture.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    picture.tooltip_text="查看完整照片与署名"
    picture.gui_input.connect(func(e):
        if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:_display(1))
    C.label(readout,photo.get("caption","")+"   ·   "+str(photo.get("year","")),x2,bottom+3.,right-140.,41.,15,C.MUTED)
    C.button(readout,"查看全图",x2+right-137.,bottom+4.,137.,37.,_display.bind(1),"ghost","zoom--in",15).name="ViewPhoto"

    chart_area=Rect2(pad,top,left,height)
    chart.embedded=true
    C.place(self,chart,pad,top,left,height)
    var origin:=GEO.new()
    origin.set_origin(GEO.field_location(f,f.length*.5))
    chart.open(atlas,fields,origin)
    _surface(origin)
    chart.chart.set_shader_parameter("inset_map",satellite)
    chart.chart.set_shader_parameter("inset_bounds",bounds)
    chart.layer(1)
    chart.span=clampf(f.length*3.1,6900.,13200.)
    chart.sync({"atlas_only":true,"state":{"time":0.},"selected_runway":index})
    layer_buttons.append(C.button(readout,"看地形",pad+left-236.,bottom+4.,98.,37.,_toggle_layer,"ghost","",15))
    C.label(readout,"滚轮缩放   双击回中" if left>=385 else "滚轮缩放",pad,bottom+3.,left-241.,41.,14,C.MUTED)
    C.button(readout,"展开航图",pad+left-137.,bottom+4.,137.,37.,_display.bind(2),"ghost","expand-all",15).name="ViewChart"

    var y:=bottom+59.
    C.divider(readout,pad,y,w)
    _text(p.story,pad,y+21.,left-12.,h-y-69.,font_size)
    C.label(readout,"场景跑道    %s / %s"%[f.end,f.opposite],x2,y+13.,right,34.,16,C.PALE,1)
    C.label(readout,"%.2f°    %d × %d m    标高 %d m"%[f.heading,f.length,f.width,f.alt],
        x2,y+48.,right,35.,16 if narrow else 18,C.INK,2)
    _text(p.note,x2,y+92.,right,h-y-99.,font_size-1)
    _source("机场资料",p.reference,readout,pad,h-49.,132.)
    C.label(readout,"场景数据仅供模拟使用",pad+151.,h-49.,left-151.,38.,14,C.MUTED)

    C.full(self,full_photo)
    var large:=TextureRect.new()
    large.texture=picture.texture
    large.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    large.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    C.place(full_photo,large,pad,63.,w,h-197.)
    C.label(full_photo,photo.get("caption",""),pad,10.,w-190.,41.,23,C.INK,1)
    C.label(full_photo,photo.get("name",""),pad,h-125.,w,32.,15,C.MUTED)
    C.label(full_photo,"%s    /    %s    /    %s"%[photo.get("artist",""),photo.get("year",""),photo.get("license","")],
        pad,h-92.,w,31.,17,C.INK)
    _source("照片来源",photo.get("source",""),full_photo,pad,h-50.,142.)
    _source("使用许可",photo.get("terms",""),full_photo,pad+155.,h-50.,142.)
    C.full(self,full_map)
    full_map.mouse_filter=Control.MOUSE_FILTER_IGNORE
    C.label(full_map,"%s    /    %s    %s / %s"%[f.name,f.id,f.end,f.opposite],pad,12.,w-172.,42.,23,C.INK,1)
    layer_buttons.append(C.button(full_map,"看地形",pad+w-282.,10.,119.,42.,_toggle_layer,"ghost","",16))
    for surface in [full_map,full_photo]:
        C.button(surface,"返回介绍",pad+w-152.,10.,152.,42.,_display.bind(0),"default","arrow--left",16)
    _display(0)

func _display(mode:int)->void:
    expanded.emit(mode!=0)
    readout.visible=mode==0
    full_photo.visible=mode==1
    full_map.visible=mode==2
    chart.visible=mode!=1
    var old_height:=chart.size.y
    var area:=Rect2(18.,68.,size.x-36.,size.y-86.) if mode==2 else chart_area
    chart.position=area.position
    chart.size=area.size
    chart.offset*=area.size.y/maxf(1.,old_height)
    chart.refresh()

func step_back()->bool:
    if readout.visible:return false
    _display(0)
    return true

func save_reader()->Dictionary:
    return {"detail":1 if full_photo.visible else 2 if full_map.visible else 0,
        "scale":chart.span,"offset":chart.offset/float(maxf(1.,chart.size.y)),"layer":chart.layer_index}

func restore_reader(saved:Dictionary)->void:
    _display(saved.get("detail",0))
    if chart.layer_index!=saved.get("layer",1):_toggle_layer()
    chart.span=saved.get("scale",chart.span)
    chart.offset=saved.get("offset",Vector2.ZERO)*chart.size.y
    chart.refresh()
