# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Collimation uses angular directions through the camera. The combiner
## defines the clipping aperture, never the position of the flight-path vector.
const FONT=preload("res://fonts/IBMPlexMono-Medium.ttf")
const CJK=preload("res://fonts/NotoSansSC.ttf")
const MODES_EN:=["NAV","RWS","VSL","BST","HMS","SKR","A/G"]
const MODES_RU:=["МРШ","ДВБ","ВЕРТ","ОПТ","ШЛМ","ТО","ЗМЛ"]
const MODES_ZH:=["导航","搜索","竖扫","格斗","头瞄","截获","对地"]
const STORES:=["—","GUN","9L","9M","R60","R73","7","27R","POD","TRN","9B","R3S","PL2","PL5E","PL8","27T","120",
    "EXT","EXT","EXT","EXT","EXT","EXT","EXT","EXT","EXT","PL12","EXT","EXT","TC1","TC2","9P4","—","—","—","EM","TRN","120B","120C5","M-IR","MAG2","9X"]
var ink:=Color.WHITE
var glow:=Color(1.,1.,1.,.141)
var own:Dictionary
var s:Dictionary
var center:Vector2
var velocity:Vector2
var aperture:Vector2
var mig:=false
var chinese:=false
var fulcrum:=preload("res://mig_display.gd").new()
var focal:=510.
var unit:=1.
# Glyphs and cue outlines have a different scale from angular positions.
# Keep all projected rays, the eye box and the glass aperture unchanged.
const GLYPH:=.865
var world:Basis
var time:=0.
var slopes:=Vector2(.208,.156)
var datum:=-.028
var track_heading:=0.
var has_path:=false
var active:=false

static func body_slope(ray:Vector3) -> Vector2:
    if ray.z>=-.0001:return Vector2.INF
    return Vector2(ray.x,-ray.y)/(-ray.z)

static func direction(course:float,elevation:float) -> Vector3:
    var az:=deg_to_rad(course)
    var p:=deg_to_rad(elevation)
    return Vector3(sin(az)*cos(p),sin(p),-cos(az)*cos(p))

func _project(ray:Vector3)->Vector2:
    return center+body_slope(world.transposed()*ray)*focal

func configure(bounds:Vector2,offset:float,pixels:Vector2i)->void:
    slopes=bounds
    datum=offset
    aperture=Vector2(pixels)
    size=aperture
    unit=aperture.x/420.
    focal=aperture.x*.5/slopes.x
    center=aperture*.5+Vector2(0,datum*focal)
    mouse_filter=MOUSE_FILTER_IGNORE

func sync(pose:Dictionary,state:Dictionary) -> void:
    s=state
    own=pose
    time=s.time
    active=s.powered and int(pose.end)==0
    chinese=s.id in ["J-7G","J-8I","J-10A"]
    mig=chinese or s.id=="MiG-29A"
    var head:float=deg_to_rad(s.heading)
    world=Basis.from_euler(Vector3(deg_to_rad(s.pitch),-head,-deg_to_rad(s.roll)))
    var actual:=Vector3(pose.velocity[0],pose.velocity[1],pose.velocity[2])
    has_path=actual.length()>12. and actual.dot(-world.z)>8.
    velocity=_project(actual) if has_path else center
    track_heading=rad_to_deg(atan2(actual.x,-actual.z)) if has_path else s.heading
    queue_redraw()

func _line(a:Vector2,b:Vector2,weight:=1.0) -> void:
    var stroke:=maxf(1.13,1.56*unit)*weight
    draw_line(a,b,glow,stroke+2.25*unit,true)
    draw_line(a,b,ink,stroke,true)

func _symbol(points:Array,width:=1.) -> void:
    for i in range(1,points.size()):
        _line(points[i-1],points[i],width)

func _ring(p:Vector2,r:float,shaded:=false) -> void:
    if shaded:draw_circle(p,r,Color(.06,.25,.072,.144))
    draw_arc(p,r,0,TAU,58,glow,4.72*unit,true)
    draw_arc(p,r,0,TAU,58,ink,maxf(1.17,unit*1.768),true)

func _text(value:String,p:Vector2,h:=19.,align:=0) -> void:
    var px:=maxi(11,roundi(h*unit*GLYPH))
    var font:Font=CJK if value.to_utf8_buffer().size()!=value.length() else FONT
    var w:=font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    var v:=p+Vector2(-w*.5*(align+1),px*.33)
    draw_string(font,v,value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,ink)

func _pitch() -> void:
    # Every ladder point is a direction in the local level frame. This
    # projects a true horizon even at steep bank, high pitch and sideslip.
    var spacing:=5 if not mig else 10
    var course:=track_heading if has_path and not mig else float(s.heading)
    var flight_p:=clampf(s.pitch,-90.,90.)
    for mark in range(-90,91,spacing):
        if absf(float(mark)-flight_p)>17.:continue
        var el:=clampf(float(mark),-89.5,89.5)
        var f:=maxf(.24,cos(deg_to_rad(el)))
        for side in [-1.,1.]:
            var width:=5.55 if mark==0 else 3.76
            var start:=_project(direction(course+side*1.48/f,el))
            var stop:=_project(direction(course+side*width/f,el))
            if not start.is_finite() or not stop.is_finite():continue
            if start.y<41.*unit or start.y>aperture.y-34.*unit:continue
            if minf(stop.y,start.y)<31.*unit or maxf(stop.y,start.y)>aperture.y-26.*unit:continue
            var points:=[]
            for j in 9:
                points.append(_project(direction(course+side*lerpf(1.48,width,j/8.)/f,el)))
            for j in 8:
                if mark>=0 or j%2==0:_line(points[j],points[j+1],.824)
            if mark!=0:
                var label_pos:=_project(direction(course+side*(width+1.05)/f,el))
                var hook:=_project(direction(course+side*width/f,el-signf(el)*.34))
                if hook.is_finite():_line(stop,hook,.84)
                if label_pos.is_finite():_text(str(absi(mark)),label_pos,14.)
    var v:=velocity
    if has_path and not s.wow and absf(v.x-aperture.x*.5)<aperture.x*.45 and absf(v.y-aperture.y*.5)<aperture.y*.46:
        _ring(v,8.61*unit*GLYPH)
        for side in [-1.,1.]:
            _line(v+Vector2(side*8.8,0)*unit*GLYPH,v+Vector2(side*22.,0)*unit*GLYPH)
        _line(v-Vector2(0,8.7)*unit*GLYPH,v-Vector2(0,17.)*unit*GLYPH)
    var marks:=[]
    for p in [Vector2(-25,0),Vector2(-11,0),Vector2(-6,5),Vector2(0,0),Vector2(6,5),Vector2(11,0),Vector2(25,0)]:
        marks.append(center+p*unit*GLYPH)
    _symbol(marks,1.06)

func _tape() -> void:
    var top:=17.*unit
    var cx:=aperture.x*.5
    var start:=int(floor(s.heading/5.))*5
    for h in range(start-15,start+21,5):
        var x:float=cx+tan(deg_to_rad(h-s.heading))*focal*.536
        if absf(x-cx)>119.*unit:continue
        _line(Vector2(x,top+11.*unit),Vector2(x,top+unit*(20. if h%10==0 else 16.)),.826)
        if h%10==0:
            _text("%02d"%(posmod(h,360)/10),Vector2(x,top),16.)
    var marker:=Vector2(cx,top+unit*24.)
    _symbol([marker+Vector2(-5.,5.)*unit,marker,marker+Vector2(5.,5.)*unit])
    var q:float=wrapf(s.bearing-s.heading,-180.,180.)
    var where:=Vector2(cx+clampf(tan(deg_to_rad(clampf(q,-42.,42.)))*focal*.536,-126.*unit,126.*unit),top+unit*26.)
    _line(where,where+Vector2(0.,8.)*unit,1.17)
    var y:=64.*unit
    var speed:=roundi(s.cas*(3.6 if mig else 1.94384))
    var meters:float=s.altitude
    var rad:bool=s.agl<420. and s.gearDown
    if rad:meters=s.agl
    var altitude:=roundi(meters*(1. if mig else 3.28084))
    _text(str(speed),Vector2(43.*unit,y),24.)
    _text(str(altitude)+("R" if rad else ""),Vector2(aperture.x-43.*unit,y),22.)
    for x in [44.,376.]:
        _line(Vector2(x-33.,78.)*unit,Vector2(x+33.,78.)*unit,.874)
    if mig:
        var v:=Vector2(386.,109.)*unit
        _line(v,v+Vector2.DOWN*81.*unit)
        for i in 5:_line(v+Vector2(-4.,i*20.)*unit,v+Vector2(3.,i*20.)*unit,.78)
        var z:=v+Vector2(-3.,40.-clampf(s.climb,-40.,40.))*unit
        _symbol([z+Vector2(-8.,-5.)*unit,z,z+Vector2(-8.,5.)*unit])
    else:
        _text("%+.0f"%(s.climb*196.85),Vector2(374.,91.)*unit,14.)

func _tracking() -> void:
    for contact in s.tracks:
        if not contact.selected or s.mode==1:continue
        var az:=deg_to_rad(contact.bearing)
        var el:=deg_to_rad(contact.elevation)
        var direction:=Vector3(sin(az)*cos(el),sin(el),-cos(az)*cos(el))
        if direction.dot(-world.z)<.15:continue
        var q:=_project(direction)
        var margin:=23.*unit
        var clamped:=q.clamp(Vector2.ONE*margin,aperture-Vector2.ONE*margin)
        if q.distance_to(clamped)>margin:
            var arrow:=(q-clamped).normalized()
            var side:=arrow.orthogonal()
            _symbol([clamped+side*7.*unit,clamped+arrow*11.*unit,clamped-side*7.*unit])
        elif contact.locked:
            _ring(q,16.*unit,true)
        else:
            var r:=9.5*unit
            _symbol([q+Vector2(0,-r),q+Vector2(r,0),q+Vector2(0,r),q+Vector2(-r,0),q+Vector2(0,-r)])
        _text("%.1f"%(contact.distance*(.001 if mig else 1./1852.)),clamped+Vector2(0.,31.)*unit,15.)
    if s.mode>=3 and s.mode<=6:
        var q:=center+Vector2(tan(deg_to_rad(s.cue[0])),-tan(deg_to_rad(s.cue[1])))*focal
        _ring(q,39.*unit)
    if int(s.mode)>1:
        _text(STORES[clampi(int(s.weapon),0,STORES.size()-1)],Vector2(208.,272.)*unit,17.)
        if not s.armed:_text("保险" if chinese else "SAFE",Vector2(208.,291.)*unit,15.)

# An illuminated optical reticle has no navigation tape, steering
# commands or moving horizon. Lay out the rings in angular coordinates
# about the bore line. The glass shader handles head motion and cropping.
func _reflector()->void:
    var o:=aperture*.5
    var r:=focal*.038
    draw_circle(o,maxf(unit*1.65,1.3),ink)
    for i in 12:
        var a:=i*TAU/12.
        var v:=Vector2(cos(a),sin(a))
        draw_arc(o,r,a+.048,a+TAU/12.-.048,12,ink,unit*1.13,true)
        _line(o+v*r*.87,o+v*r*(1.22 if i%3==0 else 1.075),1.22)
        if i%3==0:
            _line(o+v*r*.26,o+v*r*.65,.91)
            _line(o+v*r*1.4,o+v*r*1.72,.91)

func _draw() -> void:
    if s.is_empty() or not active:return
    if s.id in ["J-8I","J-12","Su-15TM","Lightning-F6"]:
        _reflector()
        return
    if s.id=="MiG-29A":
        fulcrum.draw(self,s,own,aperture*.5,unit,false)
        return
    _pitch()
    _tape()
    _tracking()
    _text("M %.2f"%s.mach,Vector2(21.,221.)*unit,16.,-1)
    _text("%.1f G"%s.nz,Vector2(21.,242.)*unit,16.,-1)
    _text((MODES_ZH if chinese else MODES_RU if mig else MODES_EN)[clampi(int(s.mode)-1,0,6)],Vector2(20.,278.)*unit,21.,-1)
    _text("%.1f"%(s.range*(.001 if mig else 1./1852.)),Vector2(401.,278.)*unit,18.,1)
    if (s.stalls or s.overload or s.lowFuel) and fmod(time,.791)<.562:
        _text(("失速" if s.stalls else "过载" if s.overload else "燃油") if chinese else ("STALL" if s.stalls else "G LIMIT" if s.overload else "FUEL"),Vector2(210.,231.)*unit,20.)
