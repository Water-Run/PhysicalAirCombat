# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const DEVICES=preload("res://hardware.gd")
var failure:=false

func check(test:bool,why:String)->void:
    if not test:
        push_error(why)
        failure=true

func key(router:DEVICES,code:Key,pressed:bool,control:=false,shift:=false)->void:
    var e:=InputEventKey.new()
    e.keycode=code
    e.pressed=pressed
    e.ctrl_pressed=control
    e.shift_pressed=shift
    router.handle(e)

func state(name_:String)->Dictionary:
    return {"name":name_,"axes":[0.,0.,0.,0.,0.,0.,0.,0.],"pressed":[],"mask":255,"ready":true}

func check_keyboard(r:DEVICES,events:Array)->void:
    var defaults:Dictionary=r.buttons.duplicate(true)
    for alternate in [true,false]:
        r.reset_profile(alternate)
        var seen:={}
        for item in r.buttons:
            for token in r.buttons[item]:
                check(token not in seen,"competing actions "+token)
                seen[token]=item
        for role in DEVICES.FALLBACK_KEYS:
            var token:String=DEVICES.FALLBACK_KEYS[role]
            check(r.lookup.get(token)==role,"missing keyboard alternative "+token)
        check(r.lookup["Ctrl+L"]=="toggle_labels" and r.lookup["Alt+J"]=="mouse_stick","label or mouse key overwritten")
    check(defaults==r.buttons,"profile reset changed default")
    check(r.lookup.get("C")=="cannon" and r.lookup.get("Shift+C")=="store" and
        r.lookup.get("Ctrl+C")=="store_station" and r.lookup.get("Ctrl+Shift+C")=="default_weapon","weapon keys collide")
    events.clear()
    key(r,KEY_C,true,true,true)
    key(r,KEY_C,false,true,true)
    check(events==["default_weapon"] and not r.down("cannon"),"reset fired a cannon")
    var existing:=r.buttons.cannon.duplicate() as Array
    var quick:=r.buttons.store.duplicate() as Array
    r.unassign("default_weapon","Ctrl+Shift+C")
    r.assign("default_weapon","Ctrl+Shift+Y")
    events.clear()
    key(r,KEY_Y,true,true,true)
    key(r,KEY_Y,false)
    key(r,KEY_C,true,false,true)
    key(r,KEY_C,false)
    check(events==["default_weapon","store"] and r.buttons.cannon==existing and r.buttons.store==quick and
        not r.down("cannon") and not r.lookup.has("Ctrl+Shift+C"),"reset rebind stole gun or quick cycle")
    r.reset_profile()
    events.clear()
    key(r,KEY_C,true)
    key(r,KEY_SPACE,true)
    check(r.down("cannon") and r.down("trigger"),"independent keyboard triggers")
    key(r,KEY_C,false)
    key(r,KEY_SPACE,false)
    var profile:=ConfigFile.new()
    var old:={"store":["C","VKB:B6"],"cannon":["VKB:B2","Shift+Space"],"center":["Kp 5","VKB:B20","T16:B2","Shift+C"],
        "default_weapon":[],"store_station":[],"custom":["Ctrl+C"]}
    for action in ["store","cannon","center","custom"]:profile.set_value("buttons",action,old[action].duplicate())
    DEVICES.migrate_stores(old,profile)
    check("C" in old.cannon and "Shift+C" in old.store and "Shift+C" not in old.center and
        old.store_station.is_empty() and old.custom==["Ctrl+C"],"migration stole a custom key")
    var owner:=ConfigFile.new()
    owner.set_value("controls","layout_version",11)
    for binding in ["store_station","default_weapon"]:
        old[binding]=[] if binding=="store_station" else ["Ctrl+Shift+Y"]
        owner.set_value("buttons",binding,old[binding].duplicate())
    DEVICES.migrate_stores(old,owner)
    check(old.store_station.is_empty() and old.default_weapon==["Ctrl+Shift+Y"],"reset profile restored over a pilot choice")
    key(r,KEY_SPACE,true,false,true)
    check(r.down("cannon") and not r.down("trigger"),"modifier leaked to stores")
    key(r,KEY_SHIFT,false)
    key(r,KEY_SPACE,false)
    check(not r.down("cannon") and not r.down("trigger"),"trigger stuck across modifier release")
    events.clear()
    key(r,KEY_ENTER,true,false,true)
    key(r,KEY_ENTER,false)
    key(r,KEY_M,true,false,true)
    key(r,KEY_M,false)
    check(events==["unlock","reset_mirror"],"keyboard-only shortcuts")
    var cfg:=ConfigFile.new()
    cfg.set_value("controls","layout_version",9)
    var previous:={"afcs_off":["VKB:B5"],"reset_mirror":["Meta+M"],"cannon":["VKB:B2"],
        "trigger":["Shift+Space"],"look_up":[],"mode_prev":["U"]}
    for k in previous:cfg.set_value("buttons",k,previous[k].duplicate())
    DEVICES.migrate_keyboard(previous,cfg)
    check(previous.afcs_off==["VKB:B5","Ctrl+A"] and "Shift+M" in previous.reset_mirror,"default controls not extended")
    check(previous.cannon==["VKB:B2"] and previous.trigger==["Shift+Space"] and previous.look_up.is_empty() and
        previous.mode_prev==["U"],"pilot choices replaced")
    var migrated:=previous.duplicate(true)
    DEVICES.migrate_keyboard(previous,cfg)
    check(previous==migrated,"additive migration repeated a binding")
    r.assign("lock","Shift+Enter")
    check(r.lookup["Shift+Enter"]=="lock" and "Shift+Enter" not in r.buttons.unlock,"collision on rebind")
    r.unassign("lock","Shift+Enter")
    r.reset_profile()
    events.clear()

func _initialize()->void:
    var r:=DEVICES.new()
    root.add_child(r)
    r.open(true)
    r.active=true
    var events:=[]
    r.operate.connect(func(action):events.append(action))
    check_keyboard(r,events)
    for row in [[KEY_Q,"left"],[KEY_E,"right"],[KEY_W,"pitch_down"],[KEY_S,"pitch_up"],[KEY_A,"yaw_l"],[KEY_D,"yaw_r"]]:
        key(r,row[0],true)
        check(r.down(row[1]),"control "+str(row[1]))
        key(r,row[0],false)
    for row in [[KEY_LEFT,false,"trim_l"],[KEY_RIGHT,false,"trim_r"],[KEY_UP,false,"trim_down"],
        [KEY_DOWN,false,"trim_up"],[KEY_LEFT,true,"rudder_l"],[KEY_RIGHT,true,"rudder_r"],
        [KEY_UP,true,"trim_reset"],[KEY_DOWN,true,"reset_roll"],[KEY_PAGEUP,true,"reset_pitch"],
        [KEY_PAGEDOWN,true,"reset_yaw"],[KEY_E,true,"eject"],[KEY_J,false,"eject_hold"]]:
        events.clear()
        key(r,row[0],true,row[1])
        key(r,row[0],true,row[1])
        check(events==[row[2]],"chord "+str(row)+" "+str(events))
        check(not r.down("right") and not r.down("increase") and not r.down("decrease"),"chord leak")
        key(r,row[0],false)
    events.clear()
    key(r,KEY_F2,true)
    key(r,KEY_F2,false)
    key(r,KEY_F3,true)
    key(r,KEY_F3,false)
    check(events==["camera2","camera1"],"orbit and chase defaults")
    events.clear()
    key(r,KEY_TAB,true)
    key(r,KEY_TAB,false)
    key(r,KEY_TAB,true,true)
    key(r,KEY_TAB,false)
    key(r,KEY_SLASH,true)
    key(r,KEY_SLASH,false)
    check(events==["flight_layout","track","inspection"],"panel, track and model shortcuts")
    events.clear()
    for shifted in [true,false]:
        for code in [KEY_COMMA,KEY_PERIOD]:
            key(r,code,true,false,shifted)
            key(r,code,false)
    check(events==["time_down","time_up","time_down","time_up"],"angle bracket time controls")
    var prior_keys:={"eject":["Ctrl+E","J","Pad:B1"],"eject_hold":["J"],"time_down":["Ctrl+Alt+Shift+Z"],"time_up":["K"],"trim_l":["Comma"]}
    DEVICES.migrate_camera_keys(prior_keys,7)
    check(prior_keys.eject==["Ctrl+E","Pad:B1"] and prior_keys.eject_hold==["J"],"hold migration")
    check(prior_keys.time_down==["Shift+Comma","Ctrl+Alt+Shift+Z"] and prior_keys.time_up==["K"],"custom speed shortcut migration")
    var custom_j:={"eject":["Ctrl+E"],"eject_hold":["J"],"increase":["J"]}
    DEVICES.migrate_camera_keys(custom_j,7)
    check(custom_j.eject_hold.is_empty(),"custom J shortcut collision")
    var old_tab={"track":["Tab","VKB:B28"],"inspection":["Tab"]}
    DEVICES.migrate_camera_keys(old_tab,5)
    check(old_tab.track==["Ctrl+Tab","VKB:B28"] and old_tab.inspection==["Slash"],"track migration")
    var prior:={"camera1":["F2"],"camera2":["F3"]}
    DEVICES.migrate_camera_keys(prior,4)
    check(prior.camera1==["F3"] and prior.camera2==["F2"],"old default did not migrate")
    var custom:={"camera1":["F2","Pad:B1"],"camera2":["F3"]}
    DEVICES.migrate_camera_keys(custom,4)
    check(custom.camera1==["F2","Pad:B1"] and custom.camera2==["F3"],"custom camera keys changed")
    events.clear()
    key(r,KEY_F2,true,false,true)
    key(r,KEY_F2,false)
    key(r,KEY_F3,true,true,false)
    key(r,KEY_F3,false)
    key(r,KEY_F12,true,true,true)
    key(r,KEY_F12,false)
    check(events==["view_next_2","view_prev_1","view_list_11"],"entity modifiers "+str(events))
    events.clear()
    for flags in [[false,true],[true,false],[true,true]]:
        key(r,KEY_F1,true,flags[0],flags[1])
        key(r,KEY_F1,false)
    check(events==["view_next_0","view_prev_0","view_list_0"],"crew seat modifiers "+str(events))
    events.clear()
    for code in [KEY_SHIFT,KEY_CTRL,KEY_ALT,KEY_META,KEY_CAPSLOCK,KEY_NUMLOCK,KEY_SCROLLLOCK]:
        var modifier:=InputEventKey.new()
        modifier.keycode=code
        modifier.pressed=true
        check(not r.handle(modifier),"standalone modifier consumed "+str(code))
        check(not r.down("increase") and not r.down("decrease"),"modifier touched throttle")
    r.buttons.increase=["Shift","PageUp","Z","VKB:B31"]
    r.buttons.decrease=["Ctrl","X","Kp Subtract"]
    r.migrate_modifiers()
    check(r.buttons.increase==["PageUp","Z","VKB:B31"] and r.buttons.decrease==["X","Kp Subtract"],"profile migration")
    r.assign("increase","Meta+Q")
    r.assign("increase","Shift")
    check(not r.lookup.has("Shift") and not r.lookup.has("Meta+Q"),"system binding accepted")
    var meta:=InputEventKey.new()
    meta.keycode=KEY_Q
    meta.meta_pressed=true
    meta.pressed=true
    check(not r.handle(meta) and not r.down("left"),"Win+Q intercepted")
    key(r,KEY_X,true,true)
    check(not r.down("decrease"),"Ctrl+X fell through")
    key(r,KEY_X,false)
    r.reset_profile()
    key(r,KEY_PAGEUP,true)
    check(r.down("increase"),"Page Up missing")
    key(r,KEY_Z,true)
    key(r,KEY_PAGEUP,false)
    check(r.down("increase"),"alternate throttle released too early")
    key(r,KEY_Z,false,true)
    check(not r.down("increase"),"release after pressing Ctrl left key stuck")
    key(r,KEY_PAGEDOWN,true)
    check(r.down("decrease"),"Page Down missing")
    key(r,KEY_PAGEDOWN,false)
    key(r,KEY_X,true)
    check(not r.down("increase") and r.down("decrease"),"Z/X throttle conflict")
    key(r,KEY_X,false)
    key(r,KEY_G,true,true)
    key(r,KEY_G,false)
    check(events==["gear_down"],"combo dispatch")
    r.assign("gear","F7")
    r.assign("gear","Shift+F7")
    check(r.buttons.gear==["G","F7","Shift+F7"],"add multiple bindings")
    r.unassign("gear","Shift+F7")
    check(r.buttons.gear==["G","F7"],"removal changed other bindings")
    var a:=state("VKBsim Gladiator EVO R")
    var b:=state("TWCS Throttle")
    r.ingest([a,b],true)
    check(r.normalized.is_empty(),"plug-in commanded throttle")
    a.axes[0]=.81
    a.axes[1]=-.55
    a.axes[3]=.52
    b.axes[2]=-.929
    b.axes[5]=.028
    b.pressed=[11,129]
    r.ingest([a,b])
    check(r.normalized.roll>.66 and r.normalized.pitch<-.31,"mixed stick lost")
    check(r.normalized.throttle>.95 and not r.normalized.has("yaw"),"throttle calibration or rudder deadzone")
    check(events.has("gear_up"),"gear switch")
    b.axes[5]=.714
    a.pressed=[2]
    r.ingest([a,b])
    check(r.down("cannon") and r.normalized.yaw>.48,"simultaneous pedals and trigger")
    r.ingest([b])
    check(not r.down("cannon") and not r.normalized.has("pitch") and r.normalized.throttle>.95,"hot unplug")
    r.calibrate("TWCS:RZ")
    for v in [-.864,.92,.02]:
        b.axes[5]=v
        r.ingest([b])
    check(r.finish_calibration(),"calibration rejected")
    check(absf(DEVICES.curve(.02,r.axes["TWCS:RZ"]))<.001,"centre adjustment")
    check(DEVICES.curve(.92,r.axes["TWCS:RZ"])>.999,"travel endpoint")
    r.ingest([])
    check(r.normalized.is_empty(),"disconnected controls not neutral")
    print("Input route checks  ",r.buttons.size()," actions, ",r.axes.size()," physical axes, failures ",failure)
    quit(1 if failure else 0)
