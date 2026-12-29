# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const SWITCH=preload("res://inspect_menu.gd")
const RIG=preload("res://rig.gd")
const VIEW=preload("res://inspection.gd")
const PILOT=preload("res://input.gd")
const TOUR=preload("res://map_tour.gd")
const AUDIO=preload("res://menu_sound.gd")
var failed:=false
var count:=0

func check(ok:bool,key:String)->void:
    count+=1
    if not ok:
        failed=true
        push_error(key)

func _initialize()->void:call_deferred("verify")

func verify()->void:
    var tour:=TOUR.new()
    for row in [[[],95],[[KEY_CTRL],9],[[KEY_SHIFT],680],[[KEY_ALT],8500],
        [[KEY_CTRL,KEY_ALT],1],[[KEY_SHIFT,KEY_CTRL],2400],[[KEY_SHIFT,KEY_ALT],24000]]:
        tour.keys={KEY_RIGHT:true,KEY_UP:true}
        for key in row[0]:tour.keys[key]=true
        var v:=tour.direction(Basis.IDENTITY)
        check(is_equal_approx(v.length(),row[1]) and v.x>0. and v.z<0.,"tour diagonal")
    tour.free()
    for layout in [false,true]:
        var menu:=SWITCH.new()
        root.add_child(menu)
        menu.size=Vector2(1280,720)
        var names:Array=range(10).map(func(k):return str(k)) if layout else RIG.MODES
        menu.setup("test",names,range(names.size()).map(func(_k):return "cube"),layout)
        menu.press(2000)
        menu.update(2100,false)
        check(menu.choice==(1 if layout else 6),"tap")
        menu.press(2170)
        menu.update(2190,false)
        check(menu.choice==0,"double tap")
        menu.press(3200)
        menu.update(3700,true)
        check(menu.opened,"hold")
        menu.buttons[menu.order[3]].mouse_entered.emit()
        menu.update(3800,false)
        check(not menu.opened and menu.choice==menu.order[3],"hover and release")
        menu.press(4500)
        menu.update(4930,true)
        menu._highlight(1)
        menu.cancel()
        menu.update(5100,false)
        check(menu.choice==menu.order[3],"cancel changed choice")
        menu.press(5800)
        var key:=InputEventKey.new()
        key.pressed=true
        key.keycode=KEY_2
        menu.receive(key)
        menu.update(5850,false)
        check(menu.choice==(2 if layout else 6),"held digit")
        if not layout:
            menu.select(0)
            for i in 6:
                menu.press(7000+i*500)
                menu.update(7090+i*500,false)
                check(menu.choice==[6,4,3,5,0,6][i],"tap skips modelling views")
            menu.press(10200)
            key.keycode=KEY_7
            menu.receive(key)
            check(menu.choice!=1,"clay requires an open menu")
            menu.cancel()
            var labels:=["标准","材料应力","气动载荷","热分布","透明结构","几何面","白模"]
            for i in labels.size():
                menu.press(11000+i*800)
                menu.update(11500+i*800,true)
                key.keycode=KEY_1+i
                menu.receive(key)
                menu.update(11580+i*800,false)
                check(RIG.MODES[menu.choice]==labels[i],"inspection shortcut "+labels[i])
        menu.free()
    var input:=PILOT.new()
    input.state={"rollTrim":0.,"pitchTrim":0.,"yawTrim":0.}
    for row in [["trim_up","trim"],["trim_l","roll_trim"],["rudder_r","yaw_trim"]]:
        input.clear_held()
        input.hotas.held["test"]=row[0]
        input.button(row[0])
        var first:=input.drain()
        check(first.size()==1 and first[0][0]==row[1],"trim tap")
        input._trim_hold(.2)
        check(input.drain().is_empty(),"short tap repeated")
        input._trim_hold(.2)
        check(input.drain().size()==1,"sustained trim")
        input.clear_held()
        input._trim_hold(.3)
        check(input.drain().is_empty(),"trim stuck")
    input.state.flaps=0.
    for op in ["flaps_more","flaps_more","flaps_more","flaps_less","flaps_less","flaps_less","flaps"]:
        input.button(op)
    check(input.drain()==[["flaps",.5],["flaps",1.],["flaps",1.],["flaps",.5],["flaps",0.],["flaps",0.],["flaps",.5]],"independent flap detents")
    check(PILOT.HARDWARE.STICK_PRESET.flaps_more==["Ctrl+F"] and PILOT.HARDWARE.STICK_PRESET.flaps_less==["Shift+F"],"flap chords")
    input.hotas.free()
    input.free()
    var p:={"end":1,"id":"J-7G","damage":[{"id":7,"detached":false,"fire":.86},{"id":3,"detached":true},{"id":4,"detached":true}]}
    check(VIEW.control_loss(p,{})=="双侧主翼脱落","wing alert precedence")
    check(VIEW.control_loss({"end":0},{"wow":false,"tas":142.,"pressure":[0.,0.]})=="","low pressure declared aircraft lost")
    var tunes:=AUDIO.new()
    root.add_child(tunes)
    check(AUDIO.TITLES.size()==18 and AUDIO.TITLES.has("An-22") and AUDIO.TITLES.has("Mirage-2000-5") and AUDIO.TITLES.has("Lightning-F6") and AUDIO.TITLES.has("H-6N") and AUDIO.TITLES.has("B-52H") and not AUDIO.TITLES.has("strait"),"aircraft only")
    for key in AUDIO.TITLES:
        tunes.choose(key)
        check(tunes.selected==key and tunes.decks[tunes.primary].stream.get_length()>18.,"track "+key)
        var index:=tunes.primary
        tunes.choose("strait")
        check(tunes.primary==index and tunes.selected==key,"map replaced track")
    tunes.choose(AUDIO.LOBBY)
    check(tunes.selected==AUDIO.LOBBY and tunes.decks[tunes.primary].stream.get_length()>18.,"lobby cue")
    tunes.choose("F-20")
    check(tunes.selected=="F-20","return from lobby")
    tunes.flush()
    tunes.free()
    await create_timer(.28).timeout
    print("Flight controls ",count," checks, failed=",failed)
    quit(1 if failed else 0)
