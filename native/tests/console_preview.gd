# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const PANEL=preload("res://console/panel.gd")
const C=preload("res://carbon.gd")
class Host extends Node:
    signal config_changed(value)
    signal show_console
    var config={"mcp_mode":0}
    var commands=preload("res://console/commands.gd").new()
    func has_tool(_key):return false

var pane:=PANEL.new()
var fixture:=Host.new()
var passed:=true

func expect(test:bool,note:String)->void:
    if not test:push_error(note);passed=false

func _initialize()->void:
    call_deferred("run")

func show_text(value:String)->void:
    pane.command.text=value
    pane.command.caret_column=value.length()
    pane._changed(value)
    await process_frame
    await process_frame

func tab(reverse:=false)->void:
    var key:=InputEventKey.new()
    key.keycode=KEY_TAB
    key.pressed=true
    key.shift_pressed=reverse
    pane.receive(key)

func photo(key:String)->void:
    if DisplayServer.get_name()=="headless":return
    for i in 3:await RenderingServer.frame_post_draw
    var image:=root.get_texture().get_image()
    var folder:=ProjectSettings.globalize_path("res://../build/pictures/console/")
    DirAccess.make_dir_recursive_absolute(folder)
    image.save_png(folder+key+".png")
    print("Photo ",key," rect ",pane.command.get_rect_at_line_column(0,pane.command.caret_column)," caret ",pane.command.get_caret_draw_pos())

func run()->void:
    root.add_child(fixture)
    fixture.commands.setup(fixture,fixture)
    root.add_child(pane)
    pane.size=Vector2(960.,600.)
    pane.setup(fixture)
    pane.activate()
    await show_text("Set-Can")
    expect(pane.command.text=="Set-Can","unaccepted text was inserted")
    expect(pane.command.suggestion=="opy","canopy preview")
    await photo("prefix")
    tab()
    await process_frame
    expect(pane.command.text=="Set-Canopy","tab did not accept displayed command")
    expect(pane.command.suggestion=="","preview remained after Tab")
    await show_text("Set-Canopy -V")
    expect(pane.command.suggestion=="alue","argument preview")
    await photo("flag")
    tab()
    expect(pane.command.text=="Set-Canopy -Value","flag acceptance")
    pane.history.append("Set-Canopy -Value 1")
    await show_text("set-")
    expect(pane.command.suggestion=="Canopy","history rank")
    await photo("list")
    tab()
    tab(true)
    expect(pane.command.text!= "Set-Canopy","reverse cycle")
    await show_text("Set-Ca -Value 1")
    pane.command.caret_column=6
    pane._changed(pane.command.text)
    tab()
    expect(pane.command.text=="Set-Canopy -Value 1","tail preserved")
    await show_text("no-match")
    expect(pane.command.suggestion.is_empty(),"unexpected preview")
    await show_text("")
    expect(pane.offered.is_empty(),"stale matches after clearing")
    print("Console preview checks ",passed)
    quit(0 if passed else 1)
