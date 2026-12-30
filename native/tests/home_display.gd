# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const Card=preload("res://module_card.gd")
const Selector=preload("res://inspect_menu.gd")
const Rig=preload("res://rig.gd")
var failed:=false
var changes:Array[int]=[]
func check(ok:bool,key:String)->void:
    if not ok:
        failed=true
        push_error(key)
func _initialize()->void:call_deferred("_run")
func _run()->void:
    var aware:=preload("res://awareness.gd")
    var label:Dictionary={"type":30,"position":[23.,114.,2671.],"velocity":[300.,400.,0.],"trackState":"tracking","loadG":7.53}
    var live:Dictionary=aware.object_info(label,9.,"F-CK-1A")
    check(live.metrics=="972 kt   高 2671 m   距 9 m   7.53 g" and live.status=="tracking","label field order or units")
    var second:=label.duplicate(true)
    second.trackState="lost"
    second.loadG=0.
    var lost:Dictionary=aware.object_info(second,2200.,"J-7G")
    check(lost.metrics=="1800 km/h   高 2671 m   距 2.2 km   0.00 g" and lost.status=="lost","mixed object IDs")
    second.erase("trackState")
    second.erase("loadG")
    var old:Dictionary=aware.object_info(second,9.,"F-CK-1A")
    check(old.status=="unknown" and old.metrics.ends_with("— g"),"unknown vs measured zero")
    check(aware.object_info(label,9.,"F-CK-1A")==live,"repeated frame changed status")
    var card=Card.new()
    root.add_child(card)
    card.size=Vector2(1152,720)
    card.expanded=false
    card.display_changed.connect(func(i:int):changes.append(i))
    card.setup("F-20",{},[],false,func(_id):pass,func():pass,.2)
    check(card.display_buttons.keys()==[0,5,6,4],"home display order")
    check(not card.has_node("MoreDisplayModes"),"stand modes should be direct")
    for w in [1152.,784.,560.,400.,960.]:
        card.size.x=w
        var right:=0.
        for id in [0,5,6,4]:
            var b:Button=card.get_node("DisplayMode"+str(id))
            check(b.visible and b.position.x>=right-.01,"direct visibility and spacing "+str(id))
            right=b.position.x+b.size.x
            b.pressed.emit()
            check(card.display_mode==id,"did not select "+str(id))
        check(right<=card.music_button.position.x-.1,"music clearance "+str(w))
    check(changes.size()==20,"one signal per selection")
    card.display_buttons[0].pressed.emit()
    check(changes.back()==0,"return to default")
    var menu=Selector.new()
    root.add_child(menu)
    menu.size=Vector2(1024,768)
    menu.setup("模型显示",Rig.MODES,Selector.MODEL_ICONS)
    for i in 5:
        menu.press(1000+i*600)
        menu.update(1050+i*600,false)
        check(menu.choice==[6,4,3,5,0][i],"short tap")
    menu.press(4600)
    menu.update(5040,true)
    check(menu.opened and menu.buttons[1].visible,"hold opens full list")
    menu.select(1)
    menu.press(5700)
    menu.update(5750,false)
    check(menu.choice==0,"return from clay")
    print("Home and in-flight display selectors ",not failed)
    menu.free()
    card.free()
    quit(1 if failed else 0)
