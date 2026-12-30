# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const SPD=preload("res://airspeed_units.gd")
## Envelope of actual stored samples. A one-tick peak must survive reduction
## to screen pixels. Never interpolate damage across a discontinuity.
const C=preload("res://carbon.gd")
const H=preload("res://flight_history.gd")
const TITLES:=["法向过载","结构完整度","高度","真空速","元件温度","独立电源","相对响应"]
const UNITS:=[" g"," %"," m"," km/h"," °C"," %"," %"]
var aircraft_id:=""
var ticks:PackedInt64Array
var samples:=PackedVector4Array()
var sensors:=PackedVector4Array()
var breaks:=PackedByteArray()
var marks:Array=[]
var cursor:=0
var channel:=0
var tick_mode:=false
var hz:=120.
var hover:=-1
var dirty:=true
var minimum:=PackedFloat32Array()
var maximum:=PackedFloat32Array()
var low:=0.
var high:=1.
signal requested(index:int)

func _value(i:int)->float:
    if channel>=4:
        if i>=sensors.size() or sensors[i].w<0.:return NAN
        return sensors[i][channel-4]
    # Recorded overview.w is in km/h on all historical tapes.
    if channel==3:return samples[i].w*SPD.factor(aircraft_id)/3.6
    return samples[i][channel]*(100. if channel==1 else 1.)

func _at(x:float)->int:
    var t:=lerpf(ticks[0],ticks[-1],clampf((x-66.)/maxf(1.,size.x-78.),0.,1.))
    return clampi(ticks.bsearch(roundi(t),false)-1,0,ticks.size()-1)

func _fraction(t:float)->float:
    return (t-ticks[0])/maxf(1.,ticks[-1]-ticks[0])

func select(index:int)->void:
    channel=index
    dirty=true
    queue_redraw()

func _gui_input(e:InputEvent)->void:
    if e is InputEventMouseMotion:
        hover=_at(e.position.x)
        queue_redraw()
        if e.button_mask&MOUSE_BUTTON_MASK_LEFT:requested.emit(hover)
    if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and e.pressed:
        requested.emit(_at(e.position.x))
    if e is InputEventScreenDrag:requested.emit(_at(e.position.x))

func _rebuild(width:int)->void:
    minimum.resize(width)
    maximum.resize(width)
    minimum.fill(INF)
    maximum.fill(-INF)
    low=0.
    high=1.
    breaks.resize(width)
    breaks.fill(0)
    for i in mini(samples.size(),ticks.size()):
        var j:=roundi(_fraction(ticks[i])*(width-1))
        var value:=_value(i)
        if not is_finite(value):continue
        if channel>=4 and i>0 and sensors[i-1].w!=sensors[i].w:breaks[j]=1
        low=minf(low,value)
        high=maxf(high,value)
        minimum[j]=minf(minimum[j],value)
        maximum[j]=maxf(maximum[j],value)
    dirty=false

func _draw()->void:
    if ticks.is_empty():return
    var width:=maxi(2,int(size.x)-78)
    if dirty or minimum.size()!=width:_rebuild(width)
    var h:=size.y-32.
    draw_rect(Rect2(Vector2.ZERO,size),C.CANVAS)
    for j in 3:
        var y:=24.+h*j*.5
        draw_line(Vector2(66.,y),Vector2(size.x-12.,y),C.RULE)
        draw_string(C.font(2),Vector2(1.,y+4.),"%.1f"%lerpf(high,low,j*.5),HORIZONTAL_ALIGNMENT_RIGHT,57.,12,C.MUTED)
    var last:=Vector2(-1.,0.)
    for i in width:
        if minimum[i]==INF:continue
        var a:=Vector2(i+66.,24.+h*(high-minimum[i])/(high-low))
        var b:=Vector2(a.x,24.+h*(high-maximum[i])/(high-low))
        if last.x>0. and not breaks[i]:draw_line(last,a,C.PALE,1.3,true)
        if a.y-b.y>.01:draw_line(a,b,C.PALE,1.3,true)
        last=b
    for row in marks:
        var event:Dictionary=row[1]
        if event.key not in ["direct","proximity","separation","structural_loss","water","impact","breakup","structure","inert_contact"]:continue
        var x:=66.+_fraction(event.tick+event.get("fraction",0.))*(width-1)
        draw_line(Vector2(x,23.),Vector2(x,size.y-6.),C.TRAJECTORY,1.5)
    var selected:=hover if hover>=0 else cursor
    var title:String=C.UI.text(TITLES[channel])+"   "
    if selected<samples.size():
        var value:=_value(selected)
        title+=("%.2f"%value+(" "+SPD.unit(aircraft_id) if channel==3 else UNITS[channel])) if is_finite(value) else C.UI.text("无读数")
        if channel>=4 and is_finite(value):title+="    "+C.UI.text("挂点")+" %02d"%(int(sensors[selected].w)+1)
    title+="      "+("Tick %d"%ticks[selected] if tick_mode else H.event_stamp({"tick":ticks[selected]},hz))
    if samples.size()<ticks.size():title+="      读取记录  %d %%"%roundi(100.*samples.size()/ticks.size())
    draw_string(C.font(2),Vector2(66.,16.),title,HORIZONTAL_ALIGNMENT_LEFT,-1,13,C.INK)
    for i in [cursor,hover]:
        if i<0:continue
        var x:=66.+_fraction(ticks[i])*(width-1)
        draw_line(Vector2(x,20.),Vector2(x,size.y-5.),C.INK if i==cursor else C.MUTED,1.5)
