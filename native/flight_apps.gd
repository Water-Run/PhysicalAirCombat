# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Panel state belongs to the user, never to a physics packet or replay.
## The same registered action is used by hotkeys, the editor and touch.
const C=preload("res://carbon.gd")
const SPEC=preload("res://app_catalog.gd")
const MONITOR=preload("res://frame_monitor.gd")
const GAUGE=preload("res://flight_gauge.gd")
var dispatcher:Callable
const MODEL=preload("res://rig.gd")
const SELECTOR=preload("res://inspect_menu.gd")
const EDITOR=preload("res://app_editor.gd")
const FILE:="user://flight-panels-v2.cfg"
const LEGACY_FILE:="user://flight-panels.cfg"
const ICONS:=["settings","activity","connection-signal","game--console","pilot","power","location","chart--line","analytics","view","plane"]
var panels:Array[Dictionary]=[]
var titles:Array=[]
var active:=0
var hud:Control
var prefs:Dictionary
var inputs:Node
var applets:Dictionary={}
var picker:=SELECTOR.new()
var inspection:=SELECTOR.new()
var editor:Control
var remembered_view:=-1
var testing:=false
var captured:Dictionary={}
var legacy_mask:=0
var legacy_axes:=false
var previous_assists:Dictionary={}
var requested_rate:=1.
var achieved_rate:=-1.
var rate_window:=0.
var solved_time:=0.

func rate_sample(wall:float,solved:float,selected:float)->void:
    if requested_rate!=selected or wall==0.:
        requested_rate=selected
        rate_window=0.
        solved_time=0.
        achieved_rate=-1.
    rate_window+=wall
    solved_time+=solved
    if rate_window>=.48:
        achieved_rate=solved_time/rate_window
        rate_window=0.
        solved_time=0.


func _initial(index:int)->Dictionary:
    var out:={"title":SPEC.LAYOUTS[index][0],"items":{}}
    for key in SPEC.ITEMS:
        var enabled:bool=key in SPEC.LAYOUTS[index][1]
        if index==0 and key=="axes":enabled=prefs.axes
        if index==0 and key=="sim_rate":enabled=int(hud.mission.get("sandbox",0))>0
        var mask:=4095 if enabled else 0
        if index==0 and key=="view_strip":mask=int(prefs.view_strip)
        out.items[key]={"enabled":enabled,"views":mask,"scale":1.,"anchor":SPEC.ITEMS[key][4],"condition":"always"}
        if key in GAUGE.KEYS:
            out.items[key].merge(GAUGE.defaults(GAUGE.KEYS.find(key)))
            out.items[key]["auto_place"]=true
    return out

func _load()->void:
    var cfg:=ConfigFile.new()
    var legacy:=false
    if not testing and cfg.load(FILE)!=OK:
        legacy=cfg.load(LEGACY_FILE)==OK
    _restore_panels(cfg,legacy)

func _restore_panels(cfg:ConfigFile,legacy:bool)->void:
    panels.clear()
    titles.clear()
    for i in SPEC.LAYOUTS.size():
        var p:=_initial(i)
        # Old slot 2, including customized names, anchors and view masks,
        # is available at the end of the long-press menu. Leave v1 intact.
        var source:=2 if legacy and i==10 else i
        var prev={} if legacy and i==2 else cfg.get_value("panels",str(source),{})
        if prev is Dictionary:
            p.title=str(prev.get("title",p.title)).strip_edges().left(16)
            if p.title.is_empty():p.title=SPEC.LAYOUTS[i][0]
            var items=prev.get("items",{})
            if items is Dictionary:
                for key in p.items:
                    var saved=items.get(key,{})
                    if not saved is Dictionary:continue
                    var record:Dictionary=p.items[key]
                    if saved.get("condition","") in GAUGE.WHEN:record.condition=saved.condition
                    if key in GAUGE.KEYS:
                        record.auto_place=bool(saved.get("auto_place",true))
                        var check:=record.duplicate()
                        if GAUGE.configure(check,saved):record.merge(check,true)
                    if saved.get("enabled") is bool:record.enabled=saved.enabled
                    if saved.get("views") is int:record.views=int(saved.views)&4095
                    var z=saved.get("scale",1.)
                    if (z is int or z is float) and is_finite(z):record.scale=clampf(z,.62,1.65)
                    var v=saved.get("anchor")
                    if v is Vector2 and v.is_finite():record.anchor=v.clamp(Vector2.ZERO,Vector2.ONE)
        panels.append(p)
        titles.append(p.title)

func persist()->void:
    if testing:return
    var file:=ConfigFile.new()
    for i in panels.size():file.set_value("panels",str(i),panels[i])
    if file.save(FILE)!=OK:hud.announce("未能保存小程序布局")

func setup(owner_hud:Control)->void:
    hud=owner_hud
    name="FlightApps"
    prefs=hud.settings
    inputs=hud.input.hotas
    testing=OS.get_cmdline_user_args().has("--qa")
    legacy_mask=int(prefs.view_strip)
    legacy_axes=prefs.axes
    _load()
    for key in SPEC.ITEMS:
        var widget:Control
        match key:
            "meter_a","meter_b","meter_c","meter_d":
                widget=GAUGE.new()
                widget.kind=key
            "attitude":widget=preload("res://attitude_widget.gd").new()
            "combat_stores","combat_tracks","combat_health":
                widget=preload("res://combat_widget.gd").new()
                widget.kind=key
            "alerts":widget=preload("res://status_widget.gd").new()
            "axes":widget=preload("res://axis_widget.gd").new()
            "fps":
                widget=MONITOR.new()
                widget.dismissed.connect(toggle.bind(key))
            "view_strip":widget=hud.strip
            _:
                widget=preload("res://instrument_widget.gd").new()
                widget.kind=key
        widget.name="App_"+key
        widget.size=SPEC.ITEMS[key][3]
        widget.hide()
        widget.mouse_filter=Control.MOUSE_FILTER_IGNORE
        add_child(widget)
        widget.add_to_group("flight_overlay_panels")
        applets[key]=widget
    C.full(self,picker)
    picker.z_index=1950
    picker.setup("界面面板",titles,ICONS,true)
    picker.changed.connect(activate)
    picker.customize.connect(edit)
    C.full(self,inspection)
    inspection.z_index=1950
    inspection.setup("模型显示",MODEL.MODES,["color-palette","cube","grid","temperature","windy","layers","pressure"])
    inspection.changed.connect(_inspect)
    inspection.suffix=func(which:int):
        if which==4 and hud.scene.target<0:return "    ·    动压  %.1f kPa"%(hud.scene.current_qbar*.001)
        if which==3:return "    ·    挂载显示气流温升估计"
        if which==6:return "    ·    挂载显示挂点载荷比"
        return ""
    resized.connect(layout)
    layout()

func _inspect(i:int)->void:
    hud.scene.inspect_mode=i
    for model in hud.scene.aircraft.values():model.inspect(i)

# UI, keyboard, console and agent all submit the same validated patches.
# Never expose the live arrays or a Vector2 to the JSON command layer.
func request(args:Dictionary)->void:
    if not dispatcher.is_valid():
        panel_command(args,true)
        return
    var response:Dictionary=await dispatcher.call("set_flight_panel",args,"ui")
    if not response.get("ok",false):hud.announce(response.get("error","无法修改面板"))

func describe(index:int,key:String="")->Dictionary:
    var entries:={}
    for name_ in panels[index].items:
        if key!="" and key!=name_:continue
        var item:Dictionary=panels[index].items[name_].duplicate(true)
        item.anchor=[item.anchor.x,item.anchor.y]
        entries[name_]=item
    return {"ok":true,"panel":index,"active":active,"title":titles[index],"items":entries,
        "presets":GAUGE.SETS.keys()}

func panel_command(args:Dictionary,write:bool)->Dictionary:
    var index:=int(args.get("panel",active))
    var key:=str(args.get("item",""))
    if index<0 or index>=panels.size():return {"ok":false,"error":"面板编号应为 0 至 10"}
    if key!="" and not SPEC.ITEMS.has(key):return {"ok":false,"error":"未知小程序"}
    if not write:return describe(index,key)
    # Validate a complete copy before publication. Invalid combinations
    # cannot partially reset, rename or switch an existing layout.
    var plan:Dictionary=_initial(index) if args.get("reset",false) else panels[index].duplicate(true)
    if args.has("title"):
        var title:=str(args.title).strip_edges()
        if title.is_empty() or title.length()>16:return {"ok":false,"error":"名称限 1 到 16 字"}
        plan.title=title
    if args.has("preset"):
        if not args.preset in GAUGE.PRESETS:return {"ok":false,"error":"未知仪表组合"}
        var rows:Array=GAUGE.PRESETS[args.preset]
        for i in GAUGE.KEYS.size():
            var opt:Dictionary=plan.items[GAUGE.KEYS[i]]
            opt.merge(GAUGE.defaults(i),true)
            opt.enabled=i<rows.size()
            opt.scale=1.
            opt.anchor=GAUGE.PLACEMENT[i]
            opt.auto_place=true
            if not opt.enabled:continue
            var row:Array=rows[i]
            opt.source=row[0]
            opt.style=row[1]
            opt.form=row[2]
            if row.size()>3:
                opt.second=row[3]
                opt.third=row[4]
    for prop in GAUGE.OPTIONS+["enabled","x","y","scale","views"]:
        if args.has(prop) and key=="":return {"ok":false,"error":"请指定小程序 -Item"}
    if key!="":
        var opt:Dictionary=plan.items[key]
        if key in GAUGE.KEYS:
            if not GAUGE.configure(opt,args):return {"ok":false,"error":"请检查仪表类型、数据源与单位"}
        else:
            for prop in GAUGE.OPTIONS:
                if prop!="condition" and args.has(prop):return {"ok":false,"error":"请选用自选仪表 A 至 D"}
        if args.has("condition"):
            if not args.condition in GAUGE.WHEN:return {"ok":false,"error":"未知显示条件"}
            opt.condition=args.condition
        for axis in ["x","y","scale"]:
            if not args.has(axis):continue
            var v:=float(args[axis])
            var limits:=Vector2(.62,1.65) if axis=="scale" else Vector2(0,1)
            if not is_finite(v) or v<limits.x or v>limits.y:return {"ok":false,"error":"坐标 0–1，缩放 0.62–1.65"}
            if axis=="scale":opt.scale=v
            elif axis=="x":opt.anchor.x=v
            else:opt.anchor.y=v
        if key in GAUGE.KEYS and (args.has("x") or args.has("y")):opt.auto_place=false
        if args.has("enabled"):
            opt.enabled=bool(args.enabled)
            if key=="view_strip":opt.views=4095 if opt.enabled else 0
        if args.has("views"):
            if key!="view_strip" or int(args.views)<0 or int(args.views)>4095:
                return {"ok":false,"error":"仅数据条支持 12 位视角掩码"}
            opt.views=int(args.views)
            opt.enabled=opt.views!=0
    if not previous_assists.is_empty() and active!=index:hud.set_aids(false)
    panels[index]=plan
    titles[index]=plan.title
    active=index
    picker.choice=active
    layout()
    if not is_instance_valid(editor):persist()
    elif not args.has("x") and not args.has("y") and not args.has("scale") and not args.has("title"):
        editor.refresh()
    return describe(index,key)

func activate(index:int)->void:
    request({"panel":index})

func reset_active()->void:
    request({"reset":true})

func assistance(show:bool)->void:
    if show:
        var keys:=["alerts"]
        if not hud.camera.inside() and not enabled("view_strip"):keys.append_array(["avionics","readings"])
        for key in keys:
            if key not in previous_assists:previous_assists[key]=enabled(key)
            panels[active].items[key].enabled=true
    else:
        for key in previous_assists:panels[active].items[key].enabled=previous_assists[key]
        previous_assists.clear()
    layout()

func enabled(key:String)->bool:
    var item:Dictionary=panels[active].items[key]
    if key=="view_strip":return (item.views&(1<<hud.camera.view))!=0
    return item.enabled

func toggle(key:String)->void:
    var item:Dictionary=panels[active].items[key]
    if key=="view_strip":request({"item":key,"views":int(item.views)^(1<<hud.camera.view)})
    else:request({"item":key,"enabled":not item.enabled})

func legacy()->void:
    # Apply deliberate edits from older settings panels to panel zero.
    if legacy_axes!=prefs.axes:
        legacy_axes=prefs.axes
        panels[0].items.axes.enabled=legacy_axes
    if legacy_mask!=int(prefs.view_strip):
        legacy_mask=int(prefs.view_strip)
        panels[0].items.view_strip.views=legacy_mask
    layout()
    persist()

func layout()->void:
    if panels.is_empty() or applets.is_empty():return
    remembered_view=hud.camera.view
    var bottom:=enabled("view_strip")
    # Keep hand-placed panels fixed. Only automatically placed gauges
    # search the edges for a slot, with the centre of the glass left free.
    var occupied:Array[Rect2]=[]
    var automatic:Array[String]=[]
    for key in applets:
        var node:Control=applets[key]
        var spec:Dictionary=panels[active].items[key]
        if key in GAUGE.KEYS:
            node.option=spec
            node.size=GAUGE.dimensions(spec)
        node.visible=enabled(key) and not hud.paused
        if node.visible and is_instance_valid(editor) and key!="fps":node.read(hud)
        if key=="fps":node.set_process(node.visible)
        if not node.visible:continue
        var width:=size.x
        if key=="view_strip":
            node.size=Vector2(width,70.)
        var factor:=minf(spec.scale,minf(size.x/maxf(1.,node.size.x),size.y/maxf(1.,node.size.y)))
        if key in ["combat_stores","combat_tracks","combat_health"]:
            var vertical:=size.y-48.-(74. if bottom else 0.)-(78. if hud.on_glass and not hud.clean else 0.)
            factor=minf(factor,maxf(.25,minf((size.x-60.)/(2.*node.size.x),vertical/node.size.y)))
        if active==2 and key in ["attitude","combat_stores","combat_tracks","combat_health"] and enabled("attitude") and enabled("combat_stores"):
            var room:=size.y-50.-(74. if bottom else 0.)-(78. if hud.on_glass and not hud.clean else 0.)
            factor=minf(factor,maxf(.25,room/575.))
        node.scale=Vector2.ONE*factor
        var edge:=Vector2.ZERO if key=="view_strip" else Vector2(23.,22.)
        var span:Vector2=(size-node.size*factor-2.*edge).max(Vector2.ZERO)
        if bottom and key!="view_strip":span.y=maxf(0.,span.y-74.)
        if hud.on_glass and not hud.clean:span.y=maxf(0.,span.y-78.)
        node.position=edge+span*spec.anchor
        node.set_meta("available",Rect2(edge,span))
        if key in GAUGE.KEYS and spec.auto_place:automatic.append(key)
        else:occupied.append(Rect2(node.position,node.size*node.scale).grow(5.))
    for key in automatic:
        var node:Control=applets[key]
        var limits:Rect2=node.get_meta("available")
        var footprint:=node.size*node.scale
        var best:=node.position
        var score:=INF
        for side in [0.,1.,.21,.79,.4,.6]:
            for row in 25:
                var pos:=limits.position+limits.size*Vector2(side,row/24.)
                var candidate:=Rect2(pos,footprint)
                var cost:=pos.distance_squared_to(node.position)
                if cost>=score:continue
                for block in occupied:
                    if block.intersects(candidate):cost+=1.e7+block.intersection(candidate).get_area()
                if cost<score:
                    best=pos
                    score=cost
        node.position=best
        occupied.append(Rect2(best,footprint).grow(6.))

func move(key:String,pos:Vector2)->void:
    var bounds:Rect2=applets[key].get_meta("available")
    var delta:=pos-bounds.position
    var anchor:=Vector2(delta.x/maxf(1.,bounds.size.x),delta.y/maxf(1.,bounds.size.y)).clamp(Vector2.ZERO,Vector2.ONE)
    request({"item":key,"x":anchor.x,"y":anchor.y})

func resize_widget(key:String,factor:float)->void:
    request({"item":key,"scale":clampf(factor,.62,1.65)})

func sync()->void:
    if hud.paused:return
    if remembered_view!=hud.camera.view:layout()
    var gone:=int(hud.p.end)==6
    for key in applets:
        var node:Control=applets[key]
        var visible_now:bool=(not gone or key=="sim_rate") and enabled(key) and (
            is_instance_valid(editor) or GAUGE.matches(panels[active].items[key].condition,hud))
        if key=="fps":
            if node.visible!=visible_now:node.set_process(visible_now)
            node.visible=visible_now
            continue
        node.visible=visible_now
        if node.visible:node.read(hud)

func selector_key(key:String)->bool:
    if key not in ["flight_layout","inspection"]:return false
    var control:=picker if key=="flight_layout" else inspection
    var other:=inspection if key=="flight_layout" else picker
    other.cancel()
    control.press(Time.get_ticks_msec())
    return true

func trigger(action:String)->bool:
    if SPEC.ITEMS.has(action):
        toggle(action)
        return true
    if action=="edit_apps":
        edit()
        return true
    if selector_key(action):return true
    return false

func edit()->void:
    cancel()
    if is_instance_valid(editor):return
    hud.input.clear_held()
    editor=EDITOR.new()
    editor.z_index=1990
    C.full(self,editor)
    editor.setup(self)
    layout()
    editor.finished.connect(func():
        persist()
        editor.hide()
        editor.queue_free()
        editor=null
        hud.input.clear_held())

func cancel()->void:
    picker.cancel()
    inspection.cancel()
    captured.clear()

func advance_gestures(now:int)->void:
    picker.update(now,inputs.down("flight_layout"))
    inspection.update(now,inputs.down("inspection"))

func receive(e:InputEvent)->bool:
    if is_instance_valid(editor):return editor.receive(e)
    if e is InputEventKey:
        var digit:=SELECTOR.number(e)
        if digit>=0 and captured.has(digit):
            if not e.pressed:captured.erase(digit)
            return true
        if e.pressed and digit>=0:
            var held_menu:=picker if inputs.down("flight_layout") else inspection if inputs.down("inspection") else null
            if held_menu!=null:
                captured[digit]=true
                if not e.echo:held_menu.receive(e)
                return true
    return picker.receive(e) or inspection.receive(e)
