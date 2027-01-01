# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Isolated instrument for an actual feed catalogue. Only the C++ feed
## state spends rounds and heat. The page remembers it while browsing.
const C=preload("res://carbon.gd")
const UI=preload("res://ui_language.gd")
const BOOK=preload("res://handbook.gd")
signal focus_changed(index:int)
signal sampled
var session:Dictionary={}
var trigger:Button
var flow:Button
var pause:Button
var toggles:Array[Button]=[]
var selectors:Array[Button]=[]
var timeline:Rect2
var row_height:=58.
var compact:=false
var held:=false
var spent_step:=false
var pending:=0.
var display_time:=0.
var count:=0
const WINDOW:=2.5

func setup(id:String,shared:Dictionary)->float:
    name="GunBench"
    session=shared
    if session.is_empty():
        var device:RefCounted=ClassDB.instantiate("FlightMagazine")
        session.device=device
        session.id=id
        session.index=0
        session.airflow=true
        reset()
    count=session.guns.size()
    if not count:return 0.
    compact=size.x<697.
    var bar_x:=maxf(0.,size.x-434.)
    var bar_y:=40. if compact else 0.
    if compact:bar_x=0.
    var wide:=size.x if compact else size.x-bar_x
    trigger=C.button(self,"按住试射",bar_x,bar_y,wide*.30-3.,35.,Callable(),"primary","",15)
    trigger.name="Cycle"
    trigger.button_down.connect(press)
    trigger.button_up.connect(release)
    trigger.focus_exited.connect(release)
    flow=C.button(self,"来流",bar_x+wide*.30,bar_y,wide*.30-3.,35.,air,"secondary","",14)
    flow.name="Breeze"
    pause=C.button(self,"暂停",bar_x+wide*.60,bar_y,wide*.20-3.,35.,pause_bench,"secondary","",14)
    C.button(self,"复位",bar_x+wide*.80,bar_y,wide*.20,35.,reset,"secondary","",14)
    var y:=bar_y+46.
    var left:=clampf(size.x*.24,145.,267.)
    timeline=Rect2(left,y,size.x-left,row_height*count)
    for i in count:
        var gun:Dictionary=session.guns[i]
        var label:=str(gun.title)
        var py:=y+row_height*i
        var holder:=C.button(self,label,0.,py,left-51.,row_height-5.,select.bind(i),"secondary","",
            BOOK.point_size(label,C.font(),left-69.,15,11))
        holder.name="Muzzle"+str(i)
        holder.tooltip_text=UI.text("查看炮口")+"  ·  "+str(gun.title)
        selectors.append(holder)
        var supply:=C.button(self,"",left-49.,py,42.,row_height-5.,feed.bind(i),"secondary","power",15)
        supply.name="Supply"+str(i)
        supply.tooltip_text=UI.text("切换该组供弹")
        supply.toggle_mode=true
        toggles.append(supply)
    _buttons()
    _animate()
    queue_redraw()
    return timeline.end.y+34.

func reset()->void:
    held=false
    session.guns=session.device.configure(session.id)
    session.enabled=(1<<session.guns.size())-1
    session.paused=false
    session.pulses=PackedVector2Array()
    session.meter=session.device.advance(0,false,session.enabled,session.airflow)
    pending=0.
    _buttons()
    _animate()
    queue_redraw()
    sampled.emit()

func select(k:int)->void:
    if k<0 or k>=count:return
    session.index=k
    _buttons()
    focus_changed.emit(k)
    queue_redraw()

func _buttons()->void:
    if not is_instance_valid(trigger):return
    trigger.disabled=session.paused or not session.enabled
    flow.text=UI.text("有来流" if session.airflow else "静止空气")
    pause.text=UI.text("继续" if session.paused else "暂停")
    for i in count:
        C.skin(selectors[i],"selected" if i==session.index else "secondary")
        var on:bool=(session.enabled&(1<<i))!=0
        toggles[i].set_pressed_no_signal(on)
        C.skin(toggles[i],"selected" if on else "secondary")

func press()->void:
    if session.paused or not session.enabled:return
    held=true
    spent_step=false
    _animate()

func release()->void:
    if not held:return
    if not spent_step and not session.paused:tick(1)
    held=false

func air()->void:
    session.airflow=not session.airflow
    _buttons()

func feed(index:int)->void:
    release()
    session.enabled^=1<<index
    _buttons()
    queue_redraw()

func pause_bench()->void:
    release()
    session.paused=not session.paused
    _buttons()
    _animate()

func _animate()->void:
    var warm:=false
    for entry in session.meter.feeds:
        if entry.heat>.0001:warm=true
    set_process(not session.paused and (held or warm or not session.pulses.is_empty()))

func tick(n:int)->void:
    if n<=0 or session.paused:return
    while n>0:
        var k:=mini(n,360)
        session.meter=session.device.advance(k,held,session.enabled,session.airflow)
        session.pulses.append_array(session.meter.pulses)
        n-=k
    spent_step=true
    var history:PackedVector2Array=session.pulses
    var first:=0
    while first<history.size() and history[first].x<session.meter.time-WINDOW:first+=1
    if first:session.pulses=history.slice(first)

func _process(dt:float)->void:
    if not is_visible_in_tree() or get_window()==null or not get_window().has_focus():
        held=false
        return
    pending+=dt
    var n:=floori(pending/session.meter.period)
    if n>0:
        pending-=n*session.meter.period
        tick(n)
    display_time+=dt
    if display_time<1./45.:return
    display_time=fmod(display_time,1./45.)
    _animate()
    queue_redraw()
    sampled.emit()

func _text(p:Vector2,text:String,width:float,colour:Color,size_:int,mono:=false)->void:
    var font:=C.font(2 if mono else 0)
    draw_string(font,p,text,HORIZONTAL_ALIGNMENT_LEFT,width,BOOK.point_size(text,font,width,size_,11),colour)

func _draw()->void:
    if count<=0:return
    var active:Dictionary=session.guns[session.index]
    var title:="%.0f mm   ·   %d rpm   ·   %s   %.3f kg"%[active.bore,int(active.rpm),
        UI.text("已发射质量"),session.meter.outgoingKg]
    _text(Vector2(0.,24.),title,size.x if compact else size.x-445.,C.INK,16)
    var x:=timeline.position.x
    var y:=timeline.position.y
    var w:=timeline.size.x
    var track:=x+w*.45
    var width:=w*.55-10.
    var rows:Array=session.meter.feeds
    var stop:=maxf(WINDOW,session.meter.time)
    draw_rect(timeline,C.BASE)
    for k in 6:
        var dx:=track+width*k/5.
        draw_line(Vector2(dx,y),Vector2(dx,timeline.end.y-5.),C.RULE)
    for k in rows.size():
        var meter:Dictionary=rows[k]
        var start:=y+row_height*k
        var level:=clampf(float(meter.heat),0.,1.)
        var online:bool=(session.enabled&(1<<k))!=0
        var warn:=not online or level>.95
        var reading:="%d / %d"%[meter.rounds,session.guns[k].count]
        var heat:=UI.text("热负荷")+" %.0f %%"%(level*100.) if online else UI.text("供弹组断开")
        _text(Vector2(x+10.,start+21.),reading,w*.42-12.,C.INK,17,true)
        _text(Vector2(x+10.,start+43.),heat,w*.42-12.,C.WARN if warn else C.MUTED,14)
        var barrels:Array=meter.barrelJ
        var peak:=maxf(.0001,float(barrels.max()))
        var section:=w*.40/barrels.size()
        for i in barrels.size():
            var line:=Rect2(x+10.+section*i,start+48.,section-3.,3.)
            draw_rect(line,C.RULE)
            line.size.x*=clampf(float(meter.heat)*float(barrels[i])/peak,0.,1.)
            draw_rect(line,C.WARN if warn else C.TEAL)
        if k:draw_line(Vector2(x,start),Vector2(timeline.end.x,start),C.RULE)
    # Reconstruct from the retained mechanical index, including after
    # the front of the visible time window has been discarded.
    var next:Array=rows.map(func(entry):return int(entry.nextBarrel))
    for i in range(session.pulses.size()-1,-1,-1):
        var p:Vector2=session.pulses[i]
        var k:=int(p.y)
        var n:=int(session.guns[k].barrels)
        next[k]=(int(next[k])+n-1)%n
        var col:=track+width*(1.-(stop-p.x)/WINDOW)
        var group:=(row_height-18.)/n
        var top:=y+p.y*row_height+8.+group*int(next[k])
        var ink:=C.TRAJECTORY if k==session.index else C.TEAL
        draw_line(Vector2(col,top+1.),Vector2(col,top+group-1.),ink,1.6)
    var cursor:float=track+width*(1.-(stop-session.meter.time)/WINDOW)
    draw_line(Vector2(cursor,y),Vector2(cursor,timeline.end.y-4.),C.INK,1.2)
    var base:=timeline.end.y+16.
    _text(Vector2(x,base),"%.2f s"%session.meter.time,w*.4,C.MUTED,13,true)
    _text(Vector2(track,base),UI.text("逐发记录")+"   /   %.1f s"%WINDOW,width,C.MUTED,13)
