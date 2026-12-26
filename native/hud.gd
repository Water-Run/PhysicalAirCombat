# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Collimation uses angular directions through the camera. The combiner
## defines the clipping aperture, never the position of the flight-path vector.
const FONT=preload("res://fonts/IBMPlexMono-Medium.ttf")
const MODES_EN:=["NAV","RWS","VSL","BST","HMS","SKR","A/G"]
const MODES_RU:=["МРШ","ДВБ","ВЕРТ","ОПТ","ШЛМ","ТО","ЗМЛ"]
const STORES:=["—","GUN","9L","9M","R60","R73","7","27","POD","TRN"]
var ink:=Color("74ff92")
var glow:=Color(.061,1.,.26,.17)
var own:Dictionary
var s:Dictionary
var center:Vector2
var velocity:Vector2
var aperture:Vector2
var mig:=false
var focal:=510.
var unit:=1.
var world:Basis
var camera:Camera3D
var lens:Control
var full_size:=Vector2.ZERO
var time:=0.

func attach(parent:Control) -> void:
    lens=Control.new()
    lens.clip_contents=true
    lens.mouse_filter=Control.MOUSE_FILTER_IGNORE
    parent.add_child(lens)
    lens.add_child(self)
    mouse_filter=Control.MOUSE_FILTER_IGNORE

func _screen(point:Vector3) -> Vector2:
    return camera.unproject_position(point)*full_size/camera.get_viewport().get_visible_rect().size

func sync(eye:Camera3D,pose:Dictionary,state:Dictionary,resolution:Vector2,enabled:bool) -> void:
    camera=eye
    s=state
    own=pose
    time=s.time
    var active:bool=enabled and s.powered and camera.inside() and own.end==0
    lens.visible=active
    if not active:return
    full_size=resolution
    mig=s.id=="MiG-29A"
    ink=Color("8dff8c") if mig else Color("6bffad")
    glow=Color(ink,.182)
    world=camera.seat_basis
    var ref:Vector3=camera.optics_origin
    var z:=-.63 if mig else -.602
    var width:=.317 if mig else .305
    var glass:=ref+world*Vector3(0,-.021,z)
    if camera.is_position_behind(glass) or -camera.basis.z.dot(world.z)>-.354:
        lens.hide()
        return
    var left:=_screen(glass-world.x*width*.49)
    var right:=_screen(glass+world.x*width*.49)
    var half_width:=left.distance_to(right)*.5
    aperture=Vector2(2.*half_width,half_width*1.446)
    lens.position=_screen(glass)-aperture*.5
    lens.size=aperture
    size=aperture
    if lens.position.x>resolution.x or lens.position.y>resolution.y or half_width>resolution.x:
        lens.hide()
        return
    unit=aperture.x/420.
    focal=resolution.y*.5/tan(deg_to_rad(camera.fov*.5))
    center=_screen(camera.position-world.z*1540.)-lens.position
    var actual:=Vector3(pose.velocity[0],pose.velocity[1],pose.velocity[2])
    velocity=center
    if actual.length()>12. and actual.dot(-camera.basis.z)>8.:
        velocity=_screen(camera.position+actual*7.)-lens.position
    queue_redraw()

func _line(a:Vector2,b:Vector2,weight:=1.0) -> void:
    var stroke:=maxf(1.13,1.774*unit)*weight
    draw_line(a,b,Color(.012,.14,.069,.39),stroke+2.24,true)
    draw_line(a,b,glow,stroke+3.81,true)
    draw_line(a,b,ink,stroke,true)

func _symbol(points:Array,width:=1.) -> void:
    for i in range(1,points.size()):
        _line(points[i-1],points[i],width)

func _ring(p:Vector2,r:float,shaded:=false) -> void:
    if shaded:draw_circle(p,r,Color(.06,.25,.072,.144))
    draw_arc(p,r,0,TAU,58,glow,4.72*unit,true)
    draw_arc(p,r,0,TAU,58,ink,maxf(1.17,unit*1.768),true)

func _text(value:String,p:Vector2,h:=19.,align:=0) -> void:
    var px:=maxi(11,roundi(h*unit))
    var w:=FONT.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    var v:=p+Vector2(-w*.5*(align+1),px*.33)
    draw_string_outline(FONT,v,value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,maxi(1,roundi(unit*2.)),Color(.012,.144,.066,.61))
    draw_string(FONT,v,value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,ink)

func _pitch() -> void:
    var bank:=deg_to_rad(s.roll)
    var flight_p:=clampf(s.pitch,-90.,90.)
    var middle:=velocity.x if not mig else center.x
    var pivot:=Vector2(middle,center.y)
    var spacing:=5 if not mig else 10
    for step_ in range(-90,91,spacing):
        if absf(float(step_)-flight_p)>19.:continue
        var y:=tan(deg_to_rad(flight_p-step_))*focal
        var c:=pivot+Vector2(0,y).rotated(-bank)
        if c.y<41.*unit or c.y>aperture.y-36.*unit:continue
        var arm:=Vector2.RIGHT.rotated(-bank)*unit
        var down:=Vector2.DOWN.rotated(-bank)*unit
        for sign_ in [-1.,1.]:
            var start:Vector2=c+arm*sign_*23.
            var stop:Vector2=c+arm*sign_*(118. if step_==0 else 76.)
            if step_<0:
                for k in 4:
                    _line(start.lerp(stop,k/4.),start.lerp(stop,(k+.643)/4.),.783)
            else:
                _line(start,stop,.856)
            if step_!=0:
                _line(stop,stop+down*(5. if step_>0 else -5.),.81)
                _text(str(absi(step_)),stop+arm*sign_*18.,13.5)
    var v:=velocity
    if not s.wow and absf(v.x-aperture.x*.5)<aperture.x*.45 and absf(v.y-aperture.y*.5)<aperture.y*.46:
        _ring(v,8.61*unit)
        for side in [-1.,1.]:
            _line(v+Vector2(side*8.8,0)*unit,v+Vector2(side*22.,0)*unit)
        _line(v-Vector2(0,8.7)*unit,v-Vector2(0,17.)*unit)
    var marks:=[]
    for p in [Vector2(-25,0),Vector2(-11,0),Vector2(-6,5),Vector2(0,0),Vector2(6,5),Vector2(11,0),Vector2(25,0)]:
        marks.append(center+p*unit)
    _symbol(marks,1.06)

func _tape() -> void:
    var top:=17.*unit
    var cx:=aperture.x*.5
    var start:=int(floor(s.heading/5.))*5
    for h in range(start-15,start+21,5):
        var x:float=cx+(h-s.heading)*7.77*unit
        if absf(x-cx)>119.*unit:continue
        _line(Vector2(x,top+11.*unit),Vector2(x,top+unit*(20. if h%10==0 else 16.)),.826)
        if h%10==0:
            _text("%02d"%(posmod(h,360)/10),Vector2(x,top),16.)
    var marker:=Vector2(cx,top+unit*24.)
    _symbol([marker+Vector2(-5.,5.)*unit,marker,marker+Vector2(5.,5.)*unit])
    var q:float=wrapf(s.bearing-s.heading,-180.,180.)
    var where:=Vector2(cx+clampf(q*7.77,-125.,125.)*unit,top+unit*26.)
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
        if not contact.selected:continue
        var az:=deg_to_rad(contact.bearing)
        var el:=deg_to_rad(contact.elevation)
        var direction:=Vector3(sin(az)*cos(el),sin(el),-cos(az)*cos(el))
        if direction.dot(-camera.basis.z)<.15:continue
        var q:=_screen(camera.position+direction*3100.)-lens.position
        var margin:=23.*unit
        var clamped:=q.clamp(Vector2.ONE*margin,aperture-Vector2.ONE*margin)
        if q.distance_to(clamped)>margin:
            var arrow:=(q-clamped).normalized()
            var side:=arrow.orthogonal()
            _symbol([clamped+side*7.*unit,clamped+arrow*11.*unit,clamped-side*7.*unit])
        elif contact.locked:
            _ring(q,19.*unit,true)
        else:
            var r:=11.*unit
            _symbol([q+Vector2(0,-r),q+Vector2(r,0),q+Vector2(0,r),q+Vector2(-r,0),q+Vector2(0,-r)])
        _text("%.1f"%(contact.distance*(.001 if mig else 1./1852.)),clamped+Vector2(0.,31.)*unit,15.)
    if s.mode>=3 and s.mode<=6:
        var q:=center+Vector2(tan(deg_to_rad(s.cue[0])),-tan(deg_to_rad(s.cue[1])))*focal
        _ring(q,45.*unit)
    if int(s.mode)>1:
        _text(STORES[clampi(int(s.weapon),0,STORES.size()-1)],Vector2(208.,272.)*unit,17.)
        if not s.armed:_text("SAFE",Vector2(208.,291.)*unit,15.)

func _draw() -> void:
    if s.is_empty() or not s.powered:return
    _pitch()
    _tape()
    _tracking()
    _text("M %.2f"%s.mach,Vector2(14.,221.)*unit,16.,-1)
    _text("%.1f G"%s.nz,Vector2(14.,242.)*unit,16.,-1)
    _text((MODES_RU if mig else MODES_EN)[clampi(int(s.mode)-1,0,6)],Vector2(20.,278.)*unit,21.,-1)
    _text("%.1f"%(s.range*(.001 if mig else 1./1852.)),Vector2(401.,278.)*unit,18.,1)
    if (s.stalls or s.overload or s.lowFuel) and fmod(time,.791)<.562:
        _text("STALL" if s.stalls else "G LIMIT" if s.overload else "FUEL",Vector2(210.,231.)*unit,20.)
