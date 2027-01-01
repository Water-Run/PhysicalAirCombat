# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## The trajectory, trigger, section work and ring endpoints come from the
## native solver. Playback changes only how much of that record is visible.
const C=preload("res://carbon.gd")
const UI=preload("res://ui_language.gd")
const VIEW=preload("res://inspection.gd")
const HISTORY=preload("res://flight_history.gd")
const MODES:=["近炸引信","仅接触起爆","未起爆"]
const OUTCOME:={"proximity":"近炸触发","direct":"直接命中","inert":"未起爆接触","miss":"未触发"}
const FIELDS:=["碰撞做功","战斗部做功","穿出余能"]

var runtime:RefCounted
var article:Dictionary
var record:Dictionary
var state:Dictionary
var chart:=Rect2()
var stats:=Rect2()
var polar:=Rect2()
var shapes:Array=[]
var totals:Dictionary={}
var ranked:Array=[]
var modes:Array[Button]=[]
var replay:Button
var marker:=Vector2.ZERO
var busy:=false
var dragging:=false
var metres:=1.
var middle:=Vector2.ZERO
signal sample_changed
var clock_slider:HSlider
var elapsed:Label
var max_ms:=0.
var altitude:Button
var shown:=PackedFloat64Array()
var visible_hits:Dictionary={}
var direct_j:=0.
var spread_j:=0.
var arrival:Label

# Only identify a sensing principle where the cited historical article
# supports it. This text never drives the geometric game trigger.
static func fuze_note(code:int)->String:
    match code:
        10:return "AIM-9B 采用红外近炸与接触引信。资料见 Designation-Systems 的响尾蛇沿革。"
        2:return "AIM-9L 采用主动光学近炸探测器。资料见 Designation-Systems 的响尾蛇沿革。"
        16,37:return "早期 AMRAAM 兼有近炸和接触探测。资料见 Designation-Systems 的 AIM-120 沿革。"
        7,15:return "R-27R1 与 T1 的出口资料列出雷达近炸与接触探测。展品批次待核。"
        35,39:return "MBDA 的 MICA 资料列出射频近炸与接触引信，采用何种导引头是另一项配置。"
    return "该批次的近炸探测方式尚待核实。"

func setup(engine:RefCounted,subject:Dictionary,values:Dictionary)->float:
    name="PayloadBench"
    runtime=engine
    article=subject
    state=values
    if not state.has("mode"):state.merge({"mode":0,"x":0.,"y":0.,"phase":1.,"paused":false})
    if article.kind=="unknown":state.mode=2
    if not state.has("height"):state.height=0.
    var split:=size.x<737.
    var pitch:=minf(141.,(size.x if split else size.x-422.)/3.)
    for k in MODES.size():
        var b:=C.button(self,MODES[k],k*pitch,0.,pitch-3.,34.,select.bind(k),"secondary","",15)
        b.disabled=article.kind=="unknown" and k!=2
        b.name="PayloadMode"+str(k)
        modes.append(b)
    var y:=38. if split else 0.
    var right:=size.x-291.
    altitude=C.button(self,"0 m",maxf(0.,right-122.),y,minf(right-3.,118.),34.,_height,"secondary","",14)
    altitude.name="PayloadAir"
    altitude.tooltip_text=UI.text("切换同一试件周围的空气密度")
    altitude.disabled=article.kind=="unknown"
    replay=C.button(self,"重放",right,y,94.,34.,toggle,"secondary","",15)
    replay.name="PayloadReplay"
    C.button(self,"落空对照",right+97.,y,97.,34.,move_to.bind(Vector2(0.,12.)),"secondary","",15)
    C.button(self,"复位",right+197.,y,94.,34.,reset,"secondary","",15)
    y+=40.
    var stack:=size.x<738.
    var left:=size.x if stack else floorf(size.x*.53)
    var side:=clampf(left*.25,108.,151.) if left>=415. else 0.
    chart=Rect2(0.,y,left-side,182.)
    polar=Rect2(chart.end.x,y,side,chart.size.y)
    stats=Rect2(0.,chart.end.y+5.,left,182.) if stack else Rect2(left+17.,y,size.x-left-17.,chart.size.y)
    var row_y:=stats.end.y+2.
    clock_slider=HSlider.new()
    clock_slider.name="PayloadTime"
    clock_slider.min_value=0.
    clock_slider.max_value=1.
    clock_slider.step=.001
    clock_slider.value_changed.connect(_seek)
    C.place(self,clock_slider,0.,row_y,size.x-189.,32.)
    elapsed=C.label(self,"",size.x-185.,row_y,185.,32.,14,C.MUTED,2)
    elapsed.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    arrival=C.label(self,"",0.,row_y+32.,size.x,27.,14,C.MUTED,2)
    arrival.name="TransferWindow"
    size.y=stats.end.y+62.
    shown.resize(32)
    middle=chart.get_center()+Vector2(0.,3.)
    metres=minf((chart.size.x-24.)/13.2,(chart.size.y-25.)/7.4)
    mouse_default_cursor_shape=Control.CURSOR_CROSS
    mouse_filter=Control.MOUSE_FILTER_PASS
    tooltip_text="拖动图中的十字，改变弹体经过的位置"
    _solve()
    return size.y

func _point(p:Array)->Vector2:
    # Project the fore-aft axis diagonally. The expansion plane remains
    # circular and the approach path can be read in the same picture.
    return middle+Vector2(float(p[0])+.39*float(p[2]),-float(p[1])+.31*float(p[2]))*metres

func _outline(rows:Array)->void:
    for row in rows:
        var points:=PackedVector2Array()
        for v in row[1]:points.append(_point(v))
        var polygon:=Geometry2D.convex_hull(points)
        if polygon.size()<4:continue
        polygon.resize(polygon.size()-1)
        shapes.append([int(row[0]),polygon])

func _solve()->void:
    busy=false
    var query:={"op":"store_exhibit","type":int(article.id),"mode":int(state.mode),
        "x":state.x,"y":state.y,"height":state.height,"geometry":shapes.is_empty()}
    var result:Variant=JSON.parse_string(runtime.exchange(JSON.stringify(query)))
    if not result is Dictionary or not result.get("ok",false):
        record.clear()
        arrival.text=""
        elapsed.text=""
        replay.disabled=true
        queue_redraw()
        return
    record=result
    if record.has("cells"):
        _outline(record.cells)
        record.erase("cells")
    altitude.text=UI.text("高度")+"  "+("12 km" if state.height>0. else "0 m")
    altitude.tooltip_text=UI.text("切换同一试件周围的空气密度")+"   %.3f kg/m³"%record.density
    C.skin(altitude,"selected" if state.height>0. else "secondary")
    arrival.text=HISTORY.transfer_note(record)
    if arrival.text.is_empty() and record.get("transitMs",0.)>0.:
        arrival.text=UI.text("材料内历时")+"  %.3f ms"%record.transitMs
    arrival.tooltip_text=arrival.text
    elapsed.tooltip_text=arrival.text
    arrival.add_theme_font_size_override("font_size",preload("res://handbook.gd").point_size(arrival.text,C.font(2),size.x-5.,14,11))
    totals.clear()
    max_ms=maxf(float(record.get("transitMs",0.)),float(record.get("spreadMs",0.)))
    for row in record.samples:
        var part:=int(row[0])
        totals[part]=float(totals.get(part,0.))+float(row[2])
    ranked=totals.keys()
    ranked.sort_custom(func(a:int,b:int)->bool:return float(totals[a])>float(totals[b]))
    for k in modes.size():C.skin(modes[k],"primary" if state.mode==k else "secondary")
    marker=middle+Vector2(state.x,-state.y)*metres
    replay.disabled=false
    _sync_replay()
    queue_redraw()

func _height()->void:
    state.height=12000. if state.height<=0. else 0.
    _solve()

func _seek(value:float)->void:
    state.phase=clampf(value,0.,1.)
    state.paused=true
    _sync_replay()
    queue_redraw()

func elapsed_ms()->float:
    if record.is_empty():return 0.
    return max_ms*clampf((float(state.phase)-.42)/.58,0.,1.)

func _shown(row:Array)->bool:
    return state.phase>=.42 and (state.phase>=1. or row.size()<=6 or row[6]<=elapsed_ms()+.000001)

# Keep the section colours, direction sectors and live work display on
# one cursor. Seeking backwards removes all later contacts immediately.
func _accumulate()->void:
    visible_hits.clear()
    shown.fill(0.)
    direct_j=0.
    spread_j=0.
    for sample in record.samples:
        if not _shown(sample):continue
        var id:=int(sample[0])
        var amount:=float(sample[2])
        visible_hits[id]=float(visible_hits.get(id,0.))+amount
        if bool(sample[4]):direct_j+=amount
        else:spread_j+=amount
        if sample.size()>7 and int(sample[7])>=0:shown[int(sample[7])]+=amount
    if state.phase>=1.:
        direct_j=float(record.contactWorkJ)
        spread_j=float(record.burstWorkJ)

func _progress()->void:
    if record.is_empty():return
    _accumulate()
    clock_slider.set_value_no_signal(state.phase)
    var advancing:bool=state.phase<.42
    var time_ms:=float(record.timeMs)*minf(1.,float(state.phase)/.42)
    elapsed.text="%.2f ms"%time_ms if advancing else "%.2f ms   +%.3f ms"%[time_ms,elapsed_ms()]
    sample_changed.emit()

func _sync_replay()->void:
    _progress()
    replay.text="重放" if state.phase>=1. else "继续" if state.paused else "暂停"
    set_process(state.phase<1. and not state.paused)

func toggle()->void:
    if state.phase>=1.:
        state.phase=0.
        state.paused=false
    else:state.paused=not state.paused
    _sync_replay()
    queue_redraw()

func select(mode:int)->void:
    if mode<0 or mode>=modes.size() or modes[mode].disabled:return
    state.mode=mode
    state.phase=1.
    state.paused=false
    _solve()

func move_to(offset:Vector2)->void:
    state.x=clampf(offset.x,-12.,12.)
    state.y=clampf(offset.y,-12.,12.)
    state.phase=1.
    state.paused=false
    _solve()

func reset()->void:
    state.height=0.
    state.mode=2 if article.kind=="unknown" else 0
    move_to(Vector2.ZERO)

func _input_point(point:Vector2)->void:
    var local:Vector2=(point-middle)/metres
    state.x=clampf(local.x,-12.,12.)
    state.y=clampf(-local.y,-12.,12.)
    state.phase=1.
    state.paused=false
    if not busy:
        busy=true
        _solve.call_deferred()

func _gui_input(event:InputEvent)->void:
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        dragging=event.pressed and chart.has_point(event.position)
        if dragging:
            _input_point(event.position)
            accept_event()
    elif event is InputEventMouseMotion and dragging:
        _input_point(event.position)
        accept_event()
    elif event is InputEventScreenTouch and event.pressed and chart.has_point(event.position):
        _input_point(event.position)
        accept_event()
    elif event is InputEventScreenDrag and chart.has_point(event.position):
        _input_point(event.position)
        accept_event()

func _process(delta:float)->void:
    if record.is_empty() or state.paused:return
    state.phase=minf(1.,float(state.phase)+delta/2.8)
    if state.phase>=1.:_sync_replay()
    else:_progress()
    queue_redraw()

func _text(pos:Vector2,value:String,width:float,ink:Color=C.INK,px:=15,align:=HORIZONTAL_ALIGNMENT_LEFT)->void:
    draw_string(C.font(),pos,value,align,width,px,ink)

func _line(a:Vector2,b:Vector2,ink:Color,thickness:=1.)->void:
    # Keep the orthographic drawing out of the readouts on short panels.
    var cut:=chart.grow(-1.)
    var delta:=b-a
    var lo:=0.
    var hi:=1.
    for k in 2:
        if absf(delta[k])<.000001:
            if a[k]<cut.position[k] or a[k]>cut.end[k]:return
            continue
        var t1:float=(cut.position[k]-a[k])/delta[k]
        var t2:float=(cut.end[k]-a[k])/delta[k]
        lo=maxf(lo,minf(t1,t2))
        hi=minf(hi,maxf(t1,t2))
        if lo>=hi:return
    draw_line(a+delta*lo,a+delta*hi,ink,thickness,true)

func _diagram()->void:
    draw_rect(chart,C.BASE)
    for i in range(-12,13,2):
        var x:=middle.x+float(i)*metres
        if x>chart.position.x and x<chart.end.x:draw_line(Vector2(x,chart.position.y),Vector2(x,chart.end.y),C.GRID)
    for i in range(-4,5,2):
        var y:=middle.y+float(i)*metres
        if y>chart.position.y and y<chart.end.y:draw_line(Vector2(0.,y),Vector2(chart.end.x,y),C.GRID)
    var phase:=float(state.phase)
    var reveal:=clampf((phase-.42)/.58,0.,1.)
    var centre:=_point(record.centre)
    var origin:=_point(record.get("origin",record.get("surface",record.centre)))
    var maximum:=float(totals[ranked[0]]) if not ranked.is_empty() else 1.
    for cell in shapes:
        var tint:=C.PALE.lerp(C.BASE,.62)
        if visible_hits.has(cell[0]):tint=tint.lerp(C.TRAJECTORY,.22+.72*sqrt(float(visible_hits[cell[0]])/maximum))
        draw_colored_polygon(cell[1],tint)
    var from:=_point(record.from)
    var flight:=from.lerp(centre,minf(1.,phase/.42))
    var axis:=(centre-from).normalized()
    _line(from,centre,C.PALE,1.5)
    if record.outcome!="miss":_line(flight,flight+axis*float(record.nose)*metres*.5,C.INK,3.)
    if record.has("clearance") and chart.has_point(flight):
        var reach:=float(record.clearance)*metres
        for i in 64:
            if phase>.42 and i%2:continue
            _line(flight+Vector2.from_angle(TAU*i/64.)*reach,flight+Vector2.from_angle(TAU*(i+1)/64.)*reach,C.TEAL)
    if reveal>0. and record.has("arc"):
        var rays:=PackedVector2Array()
        for i in 32:
            var angle:=TAU*i/32.
            var direction:=Vector2(cos(angle),sin(angle))
            var fraction:=clampf(elapsed_ms()/maxf(.000001,float(record.arcMs[i])),0.,1.)
            rays.append(origin+direction*metres*float(record.arc[i])*fraction)
        for i in 32:
            var left:=rays[i]
            var right:=rays[(i+1)%32]
            _line(left,right if record.spread=="continuous" else left.lerp(right,.58),C.TEAL,1.7)
    if phase>=.42:
        for sample in record.samples:
            var target:=_point(sample[1])
            var delta:=target-origin
            var ratio:=clampf(elapsed_ms()/maxf(.000001,float(sample[6])),0.,1.)
            if not sample[4]:_line(origin,origin+delta*ratio,Color(C.TRAJECTORY,.37))
            if not chart.grow(-4.).has_point(target):continue
            if _shown(sample):
                var r:=clampf(sqrt(float(sample[2])/maximum)*5.,1.5,5.)
                draw_circle(target,r,C.INK if sample[4] else C.TRAJECTORY)
        if record.has("origin") and chart.grow(-6.).has_point(origin):
            draw_circle(origin,5.,C.DANGER,false,1.9,true)
    var handle:=marker.clamp(chart.position+Vector2(8.,8.),chart.end-Vector2(8.,8.))
    _line(handle+Vector2.LEFT*7.,handle+Vector2.RIGHT*7.,C.INK,1.5)
    _line(handle+Vector2.UP*7.,handle+Vector2.DOWN*7.,C.INK,1.5)
    _text(chart.position+Vector2(10.,20.),str(record.model)+"   /   "+UI.text("拖动十字"),chart.size.x-20.,C.MUTED,13)
    _text(Vector2(10.,chart.end.y-7.),"%+.1f   %+.1f m"%[state.x,state.y],chart.size.x-20.,C.MUTED,13)

func _distribution()->void:
    if polar.size.x<=0.:return
    draw_rect(polar,C.BASE)
    draw_line(polar.position+Vector2(0.,10.),polar.position+Vector2(0.,polar.size.y-10.),C.RULE)
    var center:=polar.get_center()
    var radius:=minf(62.,polar.size.x*.4)
    for r in [.5,1.]:draw_circle(center,radius*r,C.RULE,false,1.,true)
    draw_line(center+Vector2.UP*radius,center+Vector2.DOWN*radius,C.RULE)
    draw_line(center+Vector2.LEFT*radius,center+Vector2.RIGHT*radius,C.RULE)
    var bins:Array=record.get("directions",[])
    var largest:=0.
    for row in bins:largest=maxf(largest,float(row[0]))
    var heading:="各方向做功" if largest>0. else "未起爆"
    _text(polar.position+Vector2(2.,20.),UI.text(heading),polar.size.x-4.,C.MUTED,13,HORIZONTAL_ALIGNMENT_CENTER)
    if largest<=0.:
        _text(center-Vector2(polar.size.x*.4,-5.),"0 J",polar.size.x*.8,C.MUTED,14,HORIZONTAL_ALIGNMENT_CENTER)
        return
    for i in bins.size():
        var angle:=TAU*float(i)/float(bins.size())-PI*.5
        var width:=PI*.87/float(bins.size())
        for j in 2:
            var amount:=float(bins[i][j]) if j==0 or state.phase>=1. else shown[i]
            var r:=radius*sqrt(amount/largest)
            if r<.1:continue
            var sector:=PackedVector2Array([center,center+Vector2.from_angle(angle-width)*r,
                center+Vector2.from_angle(angle+width)*r])
            draw_colored_polygon(sector,C.PALE if j==0 else C.TRAJECTORY)
    var left:=polar.position.x+polar.size.x*.5
    for i in 2:
        var ink:=C.PALE if i==0 else C.TRAJECTORY
        var at:=Vector2(left+(.25 if i else -.25)*polar.size.x,polar.end.y-10.)
        _text(at-Vector2(polar.size.x*.245,0.),UI.text("吸收" if i else "分配"),polar.size.x*.49,ink,12,HORIZONTAL_ALIGNMENT_CENTER)

func _readings()->void:
    var x:=stats.position.x
    var y:=stats.position.y
    var width:=stats.size.x
    var status:String=UI.text(OUTCOME[record.outcome] if state.phase>=.42 else "行进中")
    var extra:="%.1f ms"%record.timeMs
    if record.has("gap"):extra+="    %.2f m"%record.gap
    _text(Vector2(x,y+17.),status,width*.52,C.PALE if record.outcome=="miss" else C.TRAJECTORY,17)
    _text(Vector2(x+width*.47,y+17.),extra,width*.53,C.MUTED,14,HORIZONTAL_ALIGNMENT_RIGHT)
    for k in 3:
        var left:=x+k*width/3.
        _text(Vector2(left,y+43.),UI.text(FIELDS[k]),width/3.-4.,C.MUTED,13)
        var available:bool=state.phase>=.42 and elapsed_ms()+.000001>=float(record.get("transitMs",0.))
        var value:=HISTORY.energy(direct_j if k==0 else spread_j if k==1 else float(record.exitJ))
        _text(Vector2(left,y+65.),"—" if k==2 and not available else value,width/3.-4.,C.INK,17)
    if visible_hits.is_empty():
        _text(Vector2(x,y+112.),UI.text("没有材料受力"),width,C.MUTED)
    var reached:=ranked.filter(func(id):return visible_hits.has(id))
    var rows:=mini(reached.size(),4)
    for k in rows:
        var part:=int(reached[k])
        var work:=float(visible_hits[part])
        var label:=UI.text(VIEW.label(part,record.model))
        if k==3 and reached.size()>4:
            label=UI.text("其余部件")
            for j in range(4,reached.size()):work+=float(visible_hits[reached[j]])
        var top:=y+80.+24.*k
        _text(Vector2(x,top+13.),label,width*.36,C.INK,14)
        var bar:=Rect2(x+width*.37,top+4.,width*.32,7.)
        draw_rect(bar,C.RULE)
        bar.size.x*=work/maxf(.01,float(record.workJ))
        draw_rect(bar,C.TEAL)
        _text(Vector2(x+width*.7,top+13.),HISTORY.energy(work),width*.3,C.INK,14,HORIZONTAL_ALIGNMENT_RIGHT)

func draw_ledger(area:Control)->void:
    if not record.separated:return
    var top:=3.
    var figures:=[float(record.caseJ),float(record.burstWorkJ),float(record.airJ),float(record.escapedJ)]
    var labels:=["壳体","材料吸收","空气耗散","逸出"]
    var colors:=[C.MUTED,C.TRAJECTORY,C.TEAL,C.PALE]
    var total:=maxf(.01,float(record.caseJ)+float(record.sourceJ))
    var edge:=0.
    for j in 4:
        var w:float=area.size.x*figures[j]/total
        if w>.01:area.draw_rect(Rect2(edge,top,w,5.),colors[j])
        edge+=w
    var cols:=4 if area.size.x>=740. else 2
    if cols==4 and not arrival.visible:
        area.draw_string(C.font(2),Vector2(0.,top+48.),arrival.text,HORIZONTAL_ALIGNMENT_LEFT,
            area.size.x,preload("res://handbook.gd").point_size(arrival.text,C.font(2),area.size.x,14,11),C.INK)
    var width:=area.size.x/float(cols)
    for j in 4:
        var x:=width*(j%cols)
        var y:=top+24.+22.*floorf(float(j)/cols)
        area.draw_rect(Rect2(x,y-9.,8.,8.),colors[j])
        var text:=UI.text(labels[j])+" "+HISTORY.energy(figures[j])
        area.draw_string(C.font(),Vector2(x+14.,y),text,HORIZONTAL_ALIGNMENT_LEFT,width-17.,13,C.INK)

func _draw()->void:
    if record.is_empty():
        _text(chart.position+Vector2(13.,33.),UI.text("当前模拟核心没有战斗部记录"),chart.size.x-25.,C.WARN)
        return
    _diagram()
    _distribution()
    _readings()
