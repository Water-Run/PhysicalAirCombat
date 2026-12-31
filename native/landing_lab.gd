# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## A private 540 Hz landing run. The gauge samples every 12 solver steps.
## Neither the menu's live FlightRuntime nor the active plan is writable here.
const SPD=preload("res://airspeed_units.gd")
const C=preload("res://carbon.gd")
const BAY=preload("res://bay.gd")
const CLOCK:=540
const DURATION:=2.
const STEP:=12
const LIMIT:=int(CLOCK*DURATION)
var bay:BAY
var store:Dictionary
var root_path:=""
var base_field:PackedFloat32Array
var sim:RefCounted
var pending:Dictionary={}
var sliders:Dictionary={}
var gear:OptionButton
var run:Button
var compare:Button
var status:Label
var plot:Control
var rows:=[]
var last_error:=""
var cursor:=-1

static func initial()->Dictionary:
    return {"draft":{"speed":76.,"sink":1.5,"fuel":50.,"gear":true},"current":{},"previous":{},"result":false}

func open(view:BAY,path:String,record:Dictionary)->void:
    bay=view
    root_path=path
    store=record
    base_field=bay.rig.last_lattice.duplicate()
    var w:=size.x
    var col:=(w-352.)/3.
    for i in 3:
        var spec:Array=[["speed","真空速",55.,110.,1.,""],["sink","下沉",0.,15.,.5,"%.1f m/s"],
            ["fuel","内油",10.,100.,1.,"%.0f %%"]][i]
        var key:String=spec[0]
        var x:=col*i
        C.label(self,spec[1],x,3.,57.,31.,15,C.MUTED)
        var value:=C.label(self,"",x+55.,3.,col-70.,31.,16,C.PALE,2)
        value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        var control:=HSlider.new()
        control.min_value=spec[2]
        control.max_value=spec[3]
        control.step=spec[4]
        control.value=store.draft[key]
        control.name="Landing"+key.capitalize()
        control.tooltip_text=spec[1]
        value.text=SPD.format_speed(control.value,bay.rig.id) if key=="speed" else spec[5]%control.value
        control.value_changed.connect(func(v):
            store.draft[key]=v
            value.text=SPD.format_speed(v,bay.rig.id) if key=="speed" else spec[5]%v)
        sliders[key]=control
        C.place(self,control,x,31.,col-16.,28.)
    gear=C.field(self,["收轮","放轮"],int(store.draft.gear),w-348.,11.,108.,42.,
        func(i):store.draft.gear=i==1)
    gear.name="LandingGear"
    gear.add_theme_font_size_override("font_size",15)
    run=C.button(self,"开始试验",w-234.,11.,117.,42.,_start,"primary","",16)
    run.name="RunLanding"
    compare=C.button(self,"看原机",w-111.,11.,111.,42.,_toggle,"secondary","",15)
    compare.name="CompareFrame"
    C.divider(self,0.,64.,w)
    var chart_w:=roundf(w*.35)
    plot=Control.new()
    var bottom:=size.y-35.
    var row_h:=(bottom-68.)/3.
    plot.mouse_filter=MOUSE_FILTER_PASS
    plot.mouse_default_cursor_shape=CURSOR_CROSS
    plot.gui_input.connect(_read_trace)
    plot.mouse_exited.connect(_clear_cursor)
    plot.draw.connect(_draw_plot)
    C.place(self,plot,0.,69.,chart_w,bottom-72.)
    var left:=chart_w+20.
    var labels:=["速度 · 下沉 (m/s) · 内油 · 轮","座舱峰值","最高胎温","完整度","断链数"]
    var edges:=[0.,.41,.578,.735,.902,1.]
    for i in 3:
        var row:=[]
        for j in labels.size():
            var x:float=left+(w-left)*edges[j]
            var width:float=(w-left)*(edges[j+1]-edges[j])
            var text:=C.label(self,labels[j] if i==0 else "—",x,66.+i*row_h,width-3.,row_h-1.,
                14 if i==0 or j==0 else 15,C.MUTED if i!=1 else C.PALE,0 if i==0 or j==0 else 2)
            if j>0:text.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            row.append(text)
        if i>0:rows.append(row)
        if i<2:C.divider(self,left,65.+(i+1)*row_h,w-left)
    C.divider(self,0.,bottom,w)
    status=C.label(self,"",0.,bottom+3.,w,31.,15,C.MUTED)
    status.name="LandingStatus"
    _refresh()
    _pose()

func _start()->void:
    cursor=-1
    if sim!=null:
        _stop()
        _refresh()
        _pose()
        return
    last_error=""
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(root_path,preload("res://components/registry.gd").terrain_file(root_path)):
        _failed("无法读取试验数据，请检查机型与飞行模型。")
        return
    var draft:Dictionary=store.draft.duplicate()
    var config:={"aircraft":bay.rig.id,"scenario":0,"sandbox":1,"runway":0,"loadout":3,
        "testGear":draft.gear,"testSpeed":draft.speed,"testSink":draft.sink,"testHeight":6.,"testPitch":4.,
        "testBank":0.,"testCold":false,"fuel":draft.fuel*.01,"physicsHz":CLOCK,
        "assistLevel":0,"assist":false,"weather":0,"seed":20,"weatherSeed":20}
    var start:Variant=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":config})))
    if not start is Dictionary or not start.get("ok",false) or int(start.hz)!=CLOCK or start.own.id!=bay.rig.id:
        _failed("此机型暂时无法建立独立试验。")
        return
    pending={"settings":draft,"tick":int(start.tick),"mass":float(start.state.mass),"peak":0.,"trace":PackedFloat32Array(),
        "heat":-INF,"seat":0.,"health":1.,"broken":0,"contact":-1.}
    _measure(start)
    _refresh()
    _pose()

func _failed(message:String)->void:
    _stop()
    last_error=message
    _refresh()
    _pose()

func _stop()->void:
    if sim!=null:sim.close()
    sim=null
    pending={}

func _measure(frame:Dictionary)->void:
    var state:Dictionary=frame.state
    var load:=0.
    for wheel in state.gearLoad:load+=float(wheel)*.001
    pending.tick=int(frame.tick)
    pending.trace.append(load)
    pending.peak=maxf(pending.peak,load)
    if pending.contact<0. and load>0.:pending.contact=float(frame.tick)/CLOCK
    pending.heat=maxf(pending.heat,float(state.tireC.max()))
    pending.seat=maxf(pending.seat,float(state.peakG))
    pending.health=float(state.integrity)
    pending.broken=int(state.broken)

func _process(_delta:float)->void:
    if sim==null:return
    # Slice the experiment across UI frames so the cancel button remains
    # usable during a costly deformation solve. Sample times never depend
    # on rendering cadence or wall-clock progress.
    var deadline:=Time.get_ticks_usec()+6000
    while sim!=null:
        var tick:=int(pending.tick)
        var request:={"op":"frame","steps":STEP,"since":tick}
        var frame:Variant=JSON.parse_string(sim.exchange(JSON.stringify(request)))
        if not frame is Dictionary or not frame.get("ok",false) or int(frame.tick)!=tick+STEP:
            _failed("试验中断。上次完整测量仍已保留。")
            return
        _measure(frame)
        if int(frame.tick)>=LIMIT:
            pending["shattered"]=bool(frame.state.destroyed)
            if not pending.shattered:
                pending["snapshot"]={"own":frame.own,"state":frame.state,"field":sim.skin_field(0)}
            store.previous=store.current
            store.previous.erase("snapshot")
            store.current=pending
            store.result=not pending.shattered
            _stop()
            _pose()
            break
        if Time.get_ticks_usec()>=deadline:break
    _refresh()

func _toggle()->void:
    cursor=-1
    store.result=not store.result
    _pose()
    _refresh()

func _pose(original:=false)->void:
    if not is_instance_valid(bay) or not is_instance_valid(bay.rig) or not bay.is_inside_tree():return
    var active:bool=not original and sim==null and store.result and store.current.has("snapshot")
    var source:Dictionary=store.current.snapshot if active else bay.frame
    bay.rig.restore_structure()
    bay.rig.load_field(source.field if active else base_field)
    bay.rig.pose(source.own,float(source.state.time),source.state)
    bay.render_target_update_mode=SubViewport.UPDATE_ONCE

func _exit_tree()->void:
    _stop()
    _pose(true)

func _results()->Array:
    return [pending,store.current] if sim!=null else [store.current,store.previous]

func _refresh()->void:
    run.text="停止试验" if sim!=null else "开始试验"
    for control in sliders.values():control.editable=sim==null
    gear.disabled=sim!=null
    compare.disabled=sim!=null or not store.current.has("snapshot")
    compare.text="看原机" if store.result and sim==null else "看试验后"
    var results:=_results()
    for i in 2:
        var item:Dictionary=results[i]
        var cells:=["本次" if i==0 else "上次","—","—","—","—"]
        if not item.is_empty():
            var p:Dictionary=item.settings
            cells[0]+="  %s · %.1f · %.0f%% · %s"%[SPD.format_speed(p.speed,bay.rig.id),p.sink,p.fuel,"放" if p.gear else "收"]
            cells[1]="%.1f g"%item.seat
            cells[2]="%.1f °C"%item.heat
            cells[3]="%.2f %%"%(100.*item.health) if not item.get("shattered",false) else "解体"
            cells[4]="%d"%item.broken
        for j in cells.size():rows[i][j].text=cells[j]
    if cursor>=0 and not results[0].is_empty():
        var values:=PackedStringArray(["%.3f s"%(cursor*float(STEP)/CLOCK)])
        for i in 2:
            if not results[i].is_empty() and results[i].trace.size()>cursor:
                values.append("%s轮载 %.2f kN"%["本次" if i==0 else "上次",results[i].trace[cursor]])
        status.text="    ·    ".join(values)
    elif not last_error.is_empty():status.text=last_error
    elif sim!=null:status.text="试验中    %.2f / %.2f s     ·     每秒 540 个物理步"%[float(pending.tick)/CLOCK,DURATION]
    elif store.current.is_empty():status.text="从离地 6 m、抬头 4° 开始，记录前 2 秒。试验不会改动飞行计划。"
    else:
        var current:Dictionary=store.current
        var contact:="初次测得轮载 %.3f s"%current.contact if current.contact>=0. else "未采到轮载"
        var note:="已解体，展示原机" if current.shattered else "展示试验后机体" if store.result else "展示原机"
        status.text="初始质量 %.1f kg    ·    %s    ·    %s    ·    指向曲线查看轮载"%[current.mass,contact,note]
    plot.queue_redraw()

func _clear_cursor()->void:
    if cursor<0:return
    cursor=-1
    _refresh()

func _read_trace(event:InputEvent)->void:
    if sim!=null or store.current.is_empty():return
    if not (event is InputEventMouseMotion or event is InputEventScreenTouch or event is InputEventScreenDrag):return
    var ratio:=clampf((event.position.x-5.)/(plot.size.x-12.),0.,1.)
    var index:=roundi(ratio*LIMIT/STEP)
    if cursor==index:return
    cursor=index
    _refresh()

func _draw_plot()->void:
    var results:=_results()
    var high:=1.
    for item in results:high=maxf(high,float(item.get("peak",0.)))
    var w:=plot.size.x
    var peak:="本次 %.1f kN"%results[0].peak if not results[0].is_empty() else "每秒采样 40 次"
    plot.draw_string(C.font(),Vector2(0.,19.),"总轮载  /  千牛",HORIZONTAL_ALIGNMENT_LEFT,w*.46,14,C.MUTED)
    plot.draw_string(C.font(2),Vector2(w*.46,19.),peak,HORIZONTAL_ALIGNMENT_RIGHT,w*.54,14,C.PALE)
    var left:=5.
    var width:=w-12.
    var floor_y:=plot.size.y-23.
    var height:=floor_y-27.
    for k in 5:
        var x:=left+width*k*.25
        plot.draw_line(Vector2(x,28.),Vector2(x,floor_y),C.GRID)
    for k in 3:
        var y:=floor_y-k*height*.5
        plot.draw_line(Vector2(left,y),Vector2(left+width,y),C.RULE if k==0 else C.GRID)
    for i in [1,0]:
        if results[i].is_empty():continue
        var trace:PackedFloat32Array=results[i].trace
        var line:=PackedVector2Array()
        for k in trace.size():
            line.append(Vector2(left+width*k*STEP/LIMIT,floor_y-height*trace[k]/high))
        if line.size()>=2:plot.draw_polyline(line,C.PALE if i==0 else C.MUTED,2.3 if i==0 else 1.4,true)
        if cursor>=0 and cursor<line.size():
            var mark:=line[cursor]
            if i==0:plot.draw_line(Vector2(mark.x,25.),Vector2(mark.x,floor_y+2.),C.INK,1.)
            plot.draw_circle(mark,4.,C.PALE if i==0 else C.MUTED,true,-1.,true)
            plot.draw_circle(mark,2.,C.PANEL,true,-1.,true)
    plot.draw_string(C.font(2),Vector2(0.,floor_y+19.),"0 s",HORIZONTAL_ALIGNMENT_LEFT,w,13,C.MUTED)
    plot.draw_string(C.font(2),Vector2(0.,floor_y+19.),"1 s",HORIZONTAL_ALIGNMENT_CENTER,w,13,C.MUTED)
    plot.draw_string(C.font(2),Vector2(0.,floor_y+19.),"2 s",HORIZONTAL_ALIGNMENT_RIGHT,w,13,C.MUTED)
