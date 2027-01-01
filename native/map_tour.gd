# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const SPD=preload("res://airspeed_units.gd")
## Free observer for the same floating origin, atmosphere and district stream.
const C=preload("res://carbon.gd")
const GEO=preload("res://geo.gd")
const SPEEDS:=[95.,9.,680.,8500.,1.,2400.,24000.]
const SPEED_LABELS:=["巡游","慢速","快速","高速","超慢","次快","超快"]
signal closed
var scene:Node3D
var point:Array
var yaw:=0.
var pitch:=-.37
var speed_mode:=0
var motion:=Vector3.ZERO
var clock:=0.
var base_fov:=58.
var keys:Dictionary={}
var places:Array=[]
var picker:OptionButton
var status:Label
var speed:Label
var info:Control
var help:Control
var loading:Label
var mouse_drag:=false
var height:=0.

func setup(flight:Node3D,runways:Array,index:int,preview:Array=[])->void:
    name="MapTour"
    scene=flight
    mouse_filter=MOUSE_FILTER_IGNORE
    var names:=[]
    for f in runways:
        places.append([f.lat,f.lon,f.alt+620.,f.heading])
        names.append(preload("res://airfield_guide.gd").field_name(f,true)+"  "+str(f.end))
    places.append_array([[24.4385,118.060,716.,13.],[26.057,119.31,1170.,130.],[23.47,120.96,5100.,345.],
        [25.103,121.532,1600.,210.],[24.55,119.62,1400.,92.]])
    names.append_array(["厦门 · 鼓浪屿","福州 · 闽江","台湾 · 玉山","台北 · 盆地","台湾海峡 · 海面"])
    if preview.size()==4:
        index=places.size()
        places.append([preview[1],preview[2],preview[3],0.])
        names.append(preview[0])
    info=Control.new()
    C.place(self,info,22.,22.,size.x-44.,54.)
    C.divider(info,0.,0.,info.size.x,54.,C.FLOATING)
    C.divider(info,0.,0.,4.,54.,C.BLUE)
    C.label(info,"地图巡游",19.,0.,106.,54.,21,C.INK,1)
    picker=C.field(info,names,index,134.,6.,254.,42.,go_to)
    picker.name="TourSite"
    status=C.label(info,"",409.,0.,info.size.x-723.,54.,16,C.INK,2)
    speed=C.label(info,"",info.size.x-301.,0.,180.,54.,16,C.PALE,1)
    C.button(info,"退出",info.size.x-109.,5.,103.,44.,closed.emit,"dark","close",16)
    help=Control.new()
    C.place(self,help,22.,size.y-88.,size.x-44.,66.)
    C.divider(help,0.,0.,help.size.x,66.,C.FLOATING)
    C.label(help,"WASD / 方向键  移动    Q / E  降升    右键  转向或锁定    滚轮  变焦    H  隐藏    Esc  解锁 / 退出",17.,2.,help.size.x-32.,31.,15,C.INK)
    C.label(help,"Ctrl + Alt  超慢     Ctrl  慢     Shift  快     Shift + Ctrl  次快     Alt  高速     Shift + Alt  超快",17.,32.,help.size.x-32.,31.,15,C.PALE)
    loading=C.label(self,"载入地景…",26.,83.,390.,37.,16,C.PALE,1)
    loading.hide()
    scene.reset_camera()
    scene.switch(2)
    scene.camera.projection=Camera3D.PROJECTION_PERSPECTIVE
    scene.camera.current=true
    scene.camera.near=.25
    scene.show()
    scene.sound.reset()
    for model in scene.aircraft.values():model.hide()
    for item in [scene.fx,scene.burn_sites,scene.precipitation,scene.deck_sun,scene.deck_fill]:item.hide()
    go_to(index)

func go_to(i:int)->void:
    picker.select(i)
    var site:Array=places[i]
    point=[float(site[0]),float(site[1]),float(site[2])]
    yaw=deg_to_rad(site[3])
    pitch=-.37
    if i<scene.fields.size():
        scene.select_field(i)
        scene.config=scene.config.duplicate()
        scene.config.runway=i
    clear()
    advance(0.)

func clear()->void:
    keys.clear()
    mouse_drag=false
    motion=Vector3.ZERO
    speed_mode=0

func receive(e:InputEvent)->bool:
    if e is InputEventKey:
        var key:int=e.physical_keycode if e.physical_keycode!=0 else e.keycode
        if e.pressed and not e.echo and key==KEY_ESCAPE:
            closed.emit()
            return true
        if e.pressed and not e.echo and key==KEY_H:
            info.visible=not info.visible
            help.visible=info.visible
        if e.pressed:keys[key]=true
        else:keys.erase(key)
        return true
    if e is InputEventMouseButton:
        if e.button_index==MOUSE_BUTTON_LEFT:
            mouse_drag=e.pressed and (not info.visible or not info.get_global_rect().has_point(e.position))
        elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            base_fov=clampf(base_fov+(4. if e.button_index==MOUSE_BUTTON_WHEEL_DOWN else -4.),15.,97.)
            return true
    if (e is InputEventMouseMotion and mouse_drag) or e is InputEventScreenDrag:
        pan(e.relative)
        return true
    return false

func pan(delta:Vector2)->void:
    yaw=wrapf(yaw+delta.x*.0028,-PI,PI)
    pitch=clampf(pitch-delta.y*.0028,-1.562,1.562)

func direction(axes:Basis)->Vector3:
    var ctrl:=keys.has(KEY_CTRL)
    var alt:=keys.has(KEY_ALT)
    var shift:=keys.has(KEY_SHIFT)
    if ctrl and alt:speed_mode=4
    elif shift and alt:speed_mode=6
    elif shift and ctrl:speed_mode=5
    else:speed_mode=3 if alt else 1 if ctrl else 2 if shift else 0
    var axial:=float(keys.has(KEY_W) or keys.has(KEY_UP))-float(keys.has(KEY_S) or keys.has(KEY_DOWN))
    var lateral:=float(keys.has(KEY_D) or keys.has(KEY_RIGHT))-float(keys.has(KEY_A) or keys.has(KEY_LEFT))
    var climb:=float(keys.has(KEY_E))-float(keys.has(KEY_Q))
    return (-axes.z*axial+axes.x*lateral+Vector3.UP*climb).normalized()*float(SPEEDS[speed_mode])

func advance(dt:float)->void:
    var step:=clampf(dt,0.,.1)
    var axes:=Basis.from_euler(Vector3(pitch,-yaw,0.))
    motion=direction(axes)
    var eye:GEO=scene.tracked
    eye.set_origin(point)
    var moved:=eye.geo(motion*step,false)
    point[0]=clampf(moved[0],GEO.chart_south+.0001,GEO.chart_north-.0001)
    point[1]=clampf(moved[1],GEO.chart_west+.0001,GEO.east-.0001)
    height=maxf(0.,scene.ground.provider.elevation(point[0],point[1]))
    point[2]=clampf(moved[2],height+3.,24000.)
    eye.set_origin(point)
    scene.geo.anchor_cell(point)
    clock+=step
    var view:Camera3D=scene.camera
    view.position=scene.geo.local(point)
    view.basis=axes
    view.fov=base_fov
    scene.landscape(step,clock,clock)
    loading.visible=info.visible and scene.ground.worker!=null
    status.text="N %.5f°   E %.5f°    高度 %.0f m    离地 %.0f m    航向 %03d°"%[
        point[0],point[1],point[2],point[2]-height,posmod(roundi(rad_to_deg(yaw)),360)]
    speed.text="%s    %s"%[SPEED_LABELS[speed_mode],SPD.format_speed(SPEEDS[speed_mode],"")]

func release()->void:
    clear()
    scene.camera.near=.029
    for item in [scene.fx,scene.burn_sites,scene.precipitation]:item.show()
    scene.hide()
    scene.camera.current=false
