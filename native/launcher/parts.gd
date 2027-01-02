# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Small pieces shared by the launcher's pages.
const C=preload("res://carbon.gd")
const MOTION=preload("res://motion.gd")
# Opacity of the water behind the land, so that the coast reads as a map.
const SEA:=52
static var outlines:Dictionary={}

# Carbon sets the label at the left edge and the symbol at the right. With
# no width given the button is only as wide as its content.
## Whether the last input came from keys or a pad. Only then a frame shows where
## the focus is. A click or a page that opens leaves no frame.
static var by_keys:=false

static func heed(event:InputEvent)->void:
    if event is InputEventKey or event is InputEventJoypadButton:by_keys=true
    elif event is InputEventMouseButton or event is InputEventScreenTouch:by_keys=false

static func focus(control:Control)->void:control.grab_focus(not by_keys)

static func action(parent:Control,text:String,x:float,y:float,w:float,h:float,fn:Callable,kind:String,symbol:String,px:=17)->Button:
    if w<=0.:w=natural(text,px)
    var b:=C.button(parent,text,x,y,w,h,fn,kind,symbol,px)
    b.alignment=HORIZONTAL_ALIGNMENT_LEFT
    b.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    soften(b)
    return b

# The colour of a button moves to its next state instead of jumping. Call
# again after replacing one of its style boxes.
static func soften(b:Button)->void:
    if not b.is_inside_tree():return
    var rest:=b.get_theme_stylebox("normal") as StyleBoxFlat
    var over:=b.get_theme_stylebox("hover") as StyleBoxFlat
    if rest==null or over==null:return
    var live:StyleBoxFlat=rest.duplicate()
    var plain:=rest.bg_color if rest.bg_color.a>0. else Color(over.bg_color,0.)
    live.bg_color=plain
    b.add_theme_stylebox_override("normal",live)
    b.add_theme_stylebox_override("hover",live)
    var turn:=func(on:bool):
        var from:=live.bg_color
        var to:=over.bg_color if on else plain
        MOTION.run(b,&"hover",func(t:float):live.bg_color=from.lerp(to,t),MOTION.FAST if on else MOTION.QUICK)
    b.mouse_entered.connect(turn.bind(true))
    b.mouse_exited.connect(turn.bind(false))

# A switch between off (0) and on (1).
static func pill(canvas:CanvasItem,place:Rect2,on:float)->void:
    var off:=Color("8d8d8d") if C.LIGHT else Color("6f6f6f")
    var box:=StyleBoxFlat.new()
    box.bg_color=off.lerp(Color("24a148"),on)
    box.set_corner_radius_all(12)
    box.corner_detail=12
    canvas.draw_style_box(box,place)
    canvas.draw_circle(place.position+Vector2(lerpf(12.,36.,on),12.),9.,Color.WHITE,true,-1.,true)

# Four bars that follow the level of the music in four octave groups.
static func bars(canvas:CanvasItem,place:Rect2,levels:PackedFloat32Array,ink:Color)->void:
    var step:=place.size.x/levels.size()
    for i in levels.size():
        var tall:=maxf(2.,place.size.y*clampf(levels[i],0.,1.))
        canvas.draw_rect(Rect2(place.position.x+i*step,place.end.y-tall,step-2.,tall),ink)

static func natural(text:String,px:int)->float:
    return ceilf(C.font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)+58.

# One device pixel. A design pixel can vanish when the window is small.
static func hair(item:CanvasItem)->float:
    return maxf(1.,1./maxf(.1,item.get_viewport().get_final_transform().get_scale().y)) if item.is_inside_tree() else 1.

# The plan drawing of an aircraft, reduced to about the size it is shown
# at. The stored picture is many times larger and would shimmer.
static func outline(row:Dictionary,widest:int)->Texture2D:
    if row.problem=="unsafe":return null
    if row.kind=="landscape":return coastline(row,widest)
    var path:String=row.folder+"/"+row.manifest.roles.plan
    var key:="%s %s %d"%[path,row.version,widest]
    if outlines.has(key):return outlines[key]
    if not ResourceLoader.exists(path):return null
    var image:Image=(load(path) as Texture2D).get_image()
    if image.is_compressed():image.decompress()
    image.convert(Image.FORMAT_RGBA8)
    image.clear_mipmaps()
    while image.get_width()>widest:image.resize(image.get_width()/2,maxi(1,image.get_height()/2),Image.INTERPOLATE_BILINEAR)
    image.generate_mipmaps()
    outlines[key]=ImageTexture.create_from_image(image)
    return outlines[key]

# The land of a landscape as a solid shape, read from the overview grid at the
# head of its own elevation atlas. Every map gets its own mark without a
# separate picture. Rows run from the south, columns from the west.
static func coastline(row:Dictionary,widest:int)->Texture2D:
    var path:String=row.folder+"/"+row.manifest.roles.terrain
    var key:="%s %s %d"%[path,row.version,widest]
    if outlines.has(key):return outlines[key]
    outlines[key]=null
    var file:=FileAccess.open(path,FileAccess.READ)
    if file==null or file.get_length()<16 or file.get_buffer(4)!="ACD1".to_ascii_buffer():return null
    var west:=file.get_16()
    var south:=file.get_16()
    var across:=file.get_16()
    var up:=file.get_16()
    file.get_16()
    var step:=file.get_16()
    if across<1 or across>24 or up<1 or up>16 or step<1 or step>900:return null
    file.seek(16+4*(across*up+1))
    var wide:=across*step+1
    var tall:=up*step+1
    var heights:=file.get_buffer(wide*tall*2)
    if heights.size()!=wide*tall*2:return null
    # Only the charted part. The atlas may hold more than the map shows.
    var area:=Rect2(west,south,across,up)
    var about:Variant=JSON.parse_string(FileAccess.get_file_as_string(row.folder+"/"+row.manifest.roles.about))
    var chart:Variant=about.get("chart_bounds_deg",about.get("bounds_deg")) if about is Dictionary else null
    if chart is Dictionary:
        area=area.intersection(Rect2(chart.west,chart.south,chart.east-chart.west,chart.north-chart.south))
    if not area.has_area():return null
    # One degree of longitude is shorter than one of latitude.
    var ratio:=area.size.x*cos(deg_to_rad(area.get_center().y))/area.size.y
    var w:=mini(widest,roundi(area.size.x*step))
    var h:=maxi(1,roundi(w/ratio))
    var corner:=.07*minf(w,h)
    var ink:=PackedByteArray()
    ink.resize(w*h*4)
    ink.fill(255)
    for y in h:
        var line:=clampi(roundi((area.end.y-(y+.5)/h*area.size.y-south)*step),0,tall-1)*wide
        for x in w:
            var at:=2*(line+clampi(roundi((area.position.x+(x+.5)/w*area.size.x-west)*step),0,wide-1))
            var dx:=maxf(0.,maxf(corner-x,x-w+1.+corner))
            var dy:=maxf(0.,maxf(corner-y,y-h+1.+corner))
            if dx*dx+dy*dy>corner*corner:ink[4*(y*w+x)+3]=0
            elif heights.decode_s16(at)<=0:ink[4*(y*w+x)+3]=SEA
    var image:=Image.create_from_data(w,h,false,Image.FORMAT_RGBA8,ink)
    image.generate_mipmaps()
    outlines[key]=ImageTexture.create_from_image(image)
    return outlines[key]
