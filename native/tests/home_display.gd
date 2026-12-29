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
    var card=Card.new()
    root.add_child(card)
    card.size=Vector2(1152,720)
    card.expanded=false
    card.display_changed.connect(func(i:int):changes.append(i))
    card.setup("F-20",{},[],false,func(_id):pass,func():pass,.2)
    var extra:Button=card.get_node("MoreDisplayModes")
    for w in [1152.,784.,560.,400.,960.]:
        card.size.x=w
        for open in [false,true]:
            if open:extra.pressed.emit()
            var right:=.0
            for id in Selector.MODEL_ORDER:
                var b:Button=card.get_node("DisplayMode"+str(id))
                check(b.visible==(open or id in Selector.QUICK_MODELS),"visibility "+str(id))
                if not b.visible:continue
                check(b.position.x>=right-.01,"horizontal spacing "+str(w)+" / "+str(id))
                right=b.position.x+b.size.x
            check(extra.position.x>=right-.01 and extra.position.x+extra.size.x<=card.music_button.position.x-.1,"music clearance "+str(w))
            if open:extra.pressed.emit()
    extra.pressed.emit()
    card.display_buttons[1].pressed.emit()
    extra.pressed.emit()
    check(changes==[1] and not card.display_buttons[1].visible and card.display_mode==1,"collapsing preserves clay mode")
    card.display_buttons[0].pressed.emit()
    check(changes==[1,0],"return to default")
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
