# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Panel state belongs to the user, never to a physics packet or replay.
## The same registered action is used by hotkeys, the editor and touch.
const C=preload("res://carbon.gd")
const SPEC=preload("res://app_catalog.gd")
const MONITOR=preload("res://frame_monitor.gd")
const MODEL=preload("res://rig.gd")
const SELECTOR=preload("res://inspect_menu.gd")
const EDITOR=preload("res://app_editor.gd")
const FILE:="user://flight-panels.cfg"
const ICONS:=["settings","activity","plane","game--console","pilot","power","location","chart--line","analytics","view"]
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
        out.items[key]={"enabled":enabled,"views":mask,"scale":1.,"anchor":SPEC.ITEMS[key][4]}
    return out

func _load()->void:
    var cfg:=ConfigFile.new()
    if not testing:cfg.load(FILE)
    for i in SPEC.LAYOUTS.size():
        var p:=_initial(i)
        var prev=cfg.get_value("panels",str(i),{})
        if prev is Dictionary:
            p.title=str(prev.get("title",p.title)).strip_edges().left(16)
            if p.title.is_empty():p.title=SPEC.LAYOUTS[i][0]
            var items=prev.get("items",{})
            if items is Dictionary:
                for key in p.items:
                    var saved=items.get(key,{})
                    if not saved is Dictionary:continue
                    var record:Dictionary=p.items[key]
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

func activate(index:int)->void:
    if not previous_assists.is_empty():hud.set_aids(false)
    active=clampi(index,0,9)
    picker.choice=active
    layout()
    if is_instance_valid(editor):editor.refresh()

func reset_active()->void:
    panels[active]=_initial(active)
    titles[active]=panels[active].title
    activate(active)
    persist()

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
    if key=="view_strip":item.views=int(item.views)^(1<<hud.camera.view)
    else:item.enabled=not item.enabled
    layout()
    persist()
    if is_instance_valid(editor):editor.refresh()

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
    for key in applets:
        var node:Control=applets[key]
        var spec:Dictionary=panels[active].items[key]
        node.visible=enabled(key) and not hud.paused
        if key=="fps":node.set_process(node.visible)
        if not node.visible:continue
        var width:=size.x
        if key=="view_strip":
            node.size=Vector2(width,70.)
        var factor:=minf(spec.scale,minf(size.x/maxf(1.,node.size.x),size.y/maxf(1.,node.size.y)))
        node.scale=Vector2.ONE*factor
        var edge:=Vector2.ZERO if key=="view_strip" else Vector2(23.,22.)
        var span:Vector2=(size-node.size*factor-2.*edge).max(Vector2.ZERO)
        if bottom and key!="view_strip" and spec.anchor.y==1.:span.y=maxf(0.,span.y-74.)
        if hud.on_glass and not hud.clean:span.y=maxf(0.,span.y-78.)
        node.position=edge+span*spec.anchor
        node.set_meta("available",Rect2(edge,span))

func move(key:String,pos:Vector2)->void:
    var bounds:Rect2=applets[key].get_meta("available")
    var delta:=pos-bounds.position
    panels[active].items[key].anchor=Vector2(delta.x/maxf(1.,bounds.size.x),delta.y/maxf(1.,bounds.size.y)).clamp(Vector2.ZERO,Vector2.ONE)
    layout()

func resize_widget(key:String,factor:float)->void:
    panels[active].items[key].scale=clampf(factor,.62,1.65)
    layout()

func sync()->void:
    if hud.paused:return
    if remembered_view!=hud.camera.view:layout()
    var gone:=int(hud.p.end)==6
    for key in applets:
        var node:Control=applets[key]
        if key=="fps":continue
        node.visible=(not gone or key=="sim_rate") and enabled(key)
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
