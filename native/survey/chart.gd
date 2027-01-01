# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Projected metres in (east, north) order. Geographic readout belongs to the atlas.
const ATLAS=preload("res://survey/atlas.gd")
const C=preload("res://carbon.gd")
const TIERS:=[Color("a5ada7"),Color("ffae58"),Color("ffd077"),Color("fff4c6"),Color("ecdaba"),Color("b6beb9")]
signal selected(index:int)
signal inspect(point:Vector2)
var atlas:ATLAS
var sites:Array
var markers:Dictionary
var seas:Array
var centre:Vector2
var zoom:=1.
var network:=true
var labels:=true
var hover:=-1
var drag_start:=Vector2.INF
var targets:Dictionary={}
var reserved:Array[Rect2]=[]

func open(source:ATLAS,map:Dictionary)->void:
    atlas=source
    sites=map.sites
    markers=map.summary.markers
    seas=map.summary.seas
    clip_contents=true
    texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    show_all()

func show_all()->void:
    centre=atlas.bounds.get_center()
    zoom=1.
    queue_redraw()

func extent()->Rect2:
    var span:=atlas.bounds.size
    var k:=minf((size.x-28)/span.x,(size.y-134)/span.y)*zoom
    var window:=size/maxf(.000001,k)
    return Rect2(centre-window*.5,window)

func screen(p:Vector2)->Vector2:
    return size*.5+(p-centre)*Vector2(1,-1)*size/extent().size

func location(p:Vector2)->Vector2:
    return centre+(p/size-Vector2(.5,.5))*Vector2(1,-1)*extent().size

func move_to(point:Vector2)->void:
    var limit:Vector2=((atlas.bounds.size-extent().size)*.5).max(Vector2.ZERO)
    var mid:=atlas.bounds.get_center()
    centre=point.clamp(mid-limit,mid+limit)
    queue_redraw()

func zoom_at(pos:Vector2,factor:float)->void:
    var before:=location(pos)
    zoom=clampf(zoom*factor,1.,85.)
    move_to(centre+before-location(pos))

func _gui_input(event:InputEvent)->void:
    if event is InputEventMouseButton:
        var key:int=event.button_index
        if event.pressed and key in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            zoom_at(event.position,1.35 if key==MOUSE_BUTTON_WHEEL_UP else 1./1.35)
        if key==MOUSE_BUTTON_LEFT:
            if event.pressed:
                drag_start=event.position
                if event.double_click and atlas.bounds.has_point(location(event.position)):
                    drag_start=Vector2.INF
                    inspect.emit(location(event.position))
            else:
                var index:=_hit(event.position)
                if index>=0 and drag_start.distance_to(event.position)<5:selected.emit(index)
                drag_start=Vector2.INF
        accept_event()
    if event is InputEventMouseMotion:
        if event.button_mask&MOUSE_BUTTON_MASK_LEFT:
            move_to(centre-event.relative/size*extent().size*Vector2(1,-1))
        var hit:=_hit(event.position)
        if hover!=hit:
            hover=hit
            tooltip_text=sites[hit].city+" · "+sites[hit].name if hit>=0 else ""
            queue_redraw()
        mouse_default_cursor_shape=CURSOR_POINTING_HAND if hit>=0 else CURSOR_DRAG

func _hit(p:Vector2)->int:
    for index in targets:
        if targets[index].has_point(p):return index
    return -1

static func draw_roads(canvas:CanvasItem,atlas:ATLAS,window:Rect2,area:Rect2,stroke:float)->void:
    var scale:=area.size/window.size*Vector2(1,-1)
    var offset:=area.position+Vector2(0,area.size.y)-window.position*scale
    var transform:=Transform2D(Vector2(scale.x,0),Vector2(0,scale.y),offset)
    var visible:Array=atlas.roads.visible(window)
    for tier in [0,5,4,3,2,1]:
        for line in visible:
            if line[0]==tier:
                canvas.draw_polyline(transform*line[1],TIERS[tier],stroke*(2.9-.4*tier if tier>0 else .75),true)


static func paint(canvas:CanvasItem,source:ATLAS,window:Rect2,area:Rect2,roads:bool,detail:bool)->void:
    var ratio:=area.size/window.size
    var origin:=Vector2(source.bounds.position.x-window.position.x,window.end.y-source.bounds.end.y)
    var dest:=Rect2(area.position+origin*ratio,source.bounds.size*ratio)
    canvas.draw_texture_rect(source.relief,dest,false)
    if roads:
        if detail:draw_roads(canvas,source,window,area,1.)
        else:canvas.draw_texture_rect(source.network,dest,false,Color("ffebbe"))

func _caption(label:String,p:Vector2,px:int,ink:Color)->Rect2:
    var font:=C.font(1)
    var dims:=font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,px)
    for offset in [Vector2(10,-.5*dims.y),Vector2(-dims.x-10,-.5*dims.y),Vector2(-dims.x*.5,10),Vector2(-dims.x*.5,-dims.y-10)]:
        var r:=Rect2(p+offset,dims)
        if not Rect2(4,56,size.x-8,size.y-102).encloses(r):continue
        if reserved.any(func(q:Rect2):return q.intersects(r)):continue
        reserved.append(r.grow(3.))
        var baseline:=r.position+Vector2(0,font.get_ascent(px))
        draw_string_outline(font,baseline,label,HORIZONTAL_ALIGNMENT_LEFT,-1,px,4,Color("132128"))
        draw_string(font,baseline,label,HORIZONTAL_ALIGNMENT_LEFT,-1,px,ink)
        return r
    return Rect2()

func _scale_bar()->void:
    var metres_per_pixel:=extent().size.x/size.x
    var target:=metres_per_pixel*132.
    var unit:=pow(10.,floorf(log(target)/log(10.)))
    var length:=unit*(5. if target>=5*unit else 2. if target>=2*unit else 1.)
    var a:=Vector2(size.x-24.-length/metres_per_pixel,size.y-57.)
    var b:=Vector2(size.x-24.,a.y)
    var tick:=Vector2(0,6)
    var bar:=PackedVector2Array([a-tick,a,b,b-tick])
    draw_polyline(bar,Color("11212b"),5.)
    draw_polyline(bar,Color.WHITE,2.)
    var label:="%d km"%roundi(length*.001) if length>=1000 else "%d m"%roundi(length)
    var at:=(a+b)*.5-Vector2(C.font(1).get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x*.5,7)
    draw_string_outline(C.font(1),at,label,HORIZONTAL_ALIGNMENT_LEFT,-1,14,4,Color("11212b"))
    draw_string(C.font(1),at,label,HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color.WHITE)

func _draw()->void:
    if atlas==null:return
    draw_rect(Rect2(Vector2.ZERO,size),Color("101e28"))
    var window:=extent()
    paint(self,atlas,window,Rect2(Vector2.ZERO,size),network,zoom>=8.)
    targets.clear()
    reserved.clear()
    _scale_bar()
    reserved.append(Rect2(size.x-165,size.y-84,165,45))
    if not labels:return
    for i in sites.size():
        var pos:Array=markers[sites[i].id]
        var p:=screen(Vector2(pos[0],pos[1]))
        if not Rect2(0,50,size.x,size.y-90).has_point(p):continue
        targets[i]=Rect2(p-Vector2(8,8),Vector2(16,16))
        reserved.append(targets[i])
    for i in targets:
        var p:Vector2=targets[i].get_center()
        var active:bool=i==hover
        draw_circle(p,8. if active else 6.,Color("192d36"),true,-1,true)
        draw_circle(p,6. if active else 4.,Color("ffd16a"),true,-1,true)
        var box:=_caption(sites[i].get("label",sites[i].city),p,16 if active else 14,Color("ffda82") if active else Color.WHITE)
        if box.has_area():targets[i]=targets[i].merge(box)
    for sea in seas:
        var p:=screen(Vector2(sea[1],sea[2]))
        _caption(C.UI.text(sea[0]),p,17,Color("9adaf2"))
    if zoom>1.5:
        for place in atlas.towns:
            if float(place[0])*zoom<480000.:break
            var p:=screen(Vector2(place[2],place[3]))
            if not Rect2(Vector2.ZERO,size).has_point(p):continue
            if targets.values().any(func(r:Rect2):return r.grow(13).has_point(p)):continue
            if _caption(place[1],p,13,Color("dae3e7")).has_area():draw_circle(p,2.,Color.WHITE)
