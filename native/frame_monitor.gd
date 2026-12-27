# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Real frame intervals, independent of simulation speed, pauses and tick rate.
const C=preload("res://carbon.gd")
const SPAN_US:=10000000
const BUCKETS:=116
var at:Array[int]=[]
var times:Array[float]=[]
var costs:Array[float]=[]
var peaks:=PackedFloat32Array()
var physics:=PackedFloat32Array()
var previous:=0
var last_update:=0
var compact:=false
var move:=false
var pointer:=Vector2.ZERO
var fps:=0.
var low:=0.
var span:=0.
var active_time:=0.
var hz:=0
var sim_ticks:=0
var sim_cost:=0.
var shards:=0
var max_ms:=0.
var fold:Button

func _ready()->void:
    add_to_group("flight_overlay_panels")
    size=Vector2(354.,197.)
    z_index=1900
    mouse_filter=Control.MOUSE_FILTER_STOP
    tooltip_text="拖动标题移动 · 1% Low 使用最近 10 秒最慢 1% 帧的平均耗时"
    fold=C.button(self,"",size.x-68,1,34,35,collapse,"ghost","chevron--down",14)
    fold.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    fold.tooltip_text="收起性能面板"
    var close:=C.button(self,"",size.x-34,1,34,35,hide_monitor,"ghost","close",14)
    close.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    close.tooltip_text="关闭性能面板"
    for b in [fold,close]:b.focus_mode=FOCUS_NONE
    peaks.resize(BUCKETS)
    physics.resize(BUCKETS)
    get_viewport().size_changed.connect(_fit)
    _fit()

func _fit()->void:
    position=position.clamp(Vector2(8.,8.),get_viewport_rect().size-size-Vector2(8.,8.))

func collapse()->void:
    compact=not compact
    size.y=79 if compact else 197
    fold.tooltip_text="展开性能面板" if compact else "收起性能面板"
    fold.icon=C.icon("expand-all" if compact else "chevron--down")
    _fit()
    queue_redraw()

func hide_monitor()->void:
    hide()
    queue_free()

func _gui_input(event:InputEvent)->void:
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        move=event.pressed and event.position.y<=37.
        pointer=event.position
    if event is InputEventMouseMotion and move:
        position+=event.position-pointer
        _fit()
    accept_event()

static func one_percent(samples:Array[float])->float:
    if samples.size()<100:return 0.
    var ordered:=samples.duplicate()
    ordered.sort()
    var n:=ceili(ordered.size()*.01)
    var total:=0.
    for i in n:total+=ordered[-1-i]
    return 1000.*n/maxf(.001,total)

func sample_simulation(elapsed_us:int,count:int,rate:int,packet:Dictionary)->void:
    sim_cost+=elapsed_us*.001
    sim_ticks+=count
    hz=rate
    shards=0
    for cloud in packet.get("wreckage",[]):shards+=int(cloud.count)

func _process(_delta:float)->void:
    var now:=Time.get_ticks_usec()
    if previous==0:
        previous=now
        last_update=now
        return
    at.append(now)
    times.append((now-previous)*.001)
    costs.append(sim_cost)
    sim_cost=0.
    previous=now
    if now-last_update<200000:return
    active_time=1.e6*sim_ticks/(now-last_update)
    sim_ticks=0
    last_update=now
    while not at.is_empty() and at[0]<now-SPAN_US:
        at.pop_front()
        times.pop_front()
        costs.pop_front()
    span=times.reduce(func(sum,x):return sum+x,0.)
    fps=1000.*times.size()/maxf(span,.001)
    low=one_percent(times)
    max_ms=33.33
    peaks.fill(0.)
    physics.fill(0.)
    for i in times.size():
        var k:=clampi(BUCKETS-1-int((now-at[i])*BUCKETS/SPAN_US),0,BUCKETS-1)
        peaks[k]=maxf(peaks[k],times[i])
        physics[k]=maxf(physics[k],costs[i])
        max_ms=maxf(max_ms,peaks[k])
    queue_redraw()

func _text(s:String,x:float,y:float,tint:Color,weight:=0,px:=14)->void:
    draw_string(C.font(weight),Vector2(x,y),s,HORIZONTAL_ALIGNMENT_LEFT,-1,px,tint)

func _draw()->void:
    draw_rect(Rect2(Vector2.ZERO,size),Color("10151dea"))
    draw_rect(Rect2(0,0,size.x,2.),C.BLUE)
    _text("性能",14,25,C.INK,1,16)
    _text("最近 %.1f 秒"%minf(10.,span*.001),68,25,C.MUTED)
    _text("%.1f FPS"%fps,14,62,C.INK,2,20)
    _text("1% Low",190,61,C.MUTED,2)
    _text("%.1f"%low if low else "—",268,62,C.GOOD,2,20)
    if compact:return
    var area:=Rect2(14,78,size.x-28,59)
    for i in 3:
        var h:=area.position.y+area.size.y*i*.5
        draw_line(Vector2(area.position.x,h),Vector2(area.end.x,h),Color("394150"))
    for pair in [[peaks,C.PALE],[physics,C.GOOD]]:
        var points:=PackedVector2Array()
        for i in BUCKETS:
            if peaks[i]<=0.:continue
            points.append(area.position+Vector2(i*area.size.x/(BUCKETS-1),area.size.y*(1.-pair[0][i]/max_ms)))
        if points.size()>1:draw_polyline(points,pair[1],1.5,true)
    _text("帧耗时",14,157,C.PALE)
    _text("模拟与记录",83,157,C.GOOD)
    _text("上限 %.1f ms"%max_ms,213,157,C.MUTED,2,13)
    _text("%.0f / %d Hz"%[active_time,hz] if hz else "等待模拟",14,183,C.INK,2)
    _text("碎片 %d"%shards,211,183,C.MUTED,2)
