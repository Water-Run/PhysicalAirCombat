# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Standalone editor preview for any development survey, even without aircraft or a flight data pack.
const C=preload("res://carbon.gd")
const CATALOG=preload("res://survey/catalog.gd")
const VIEW=preload("res://survey/view.gd")
var view:VIEW
var page:Control
var pack:Dictionary

func _initialize()->void:
    call_deferred("_start")

func _start()->void:
    var options:=CATALOG.discover(ProjectSettings.globalize_path("res://../data"))
    for row in options:
        if OS.get_cmdline_user_args().is_empty() or row.id in OS.get_cmdline_user_args():
            pack=row
            break
    if pack.is_empty():
        push_error("Missing development survey")
        quit(1)
        return
    root.title="PhysicalAirCombat   /   "+pack.name
    page=Control.new()
    C.full(root,page)
    page.theme=C.theme()
    view=VIEW.mount(page,pack,Rect2(0,0,page.size.x-400,page.size.y))
    if not view.loaded:
        quit(1)
        return
    var side:=Control.new()
    side.name="Sidebar"
    C.place(page,side,page.size.x-400,0,400,page.size.y)
    C.divider(side,0,0,400,page.size.y,C.BASE)
    C.label(side,pack.name,25,14,254,61,30,C.INK,1)
    if pack.has("version"):C.label(side,"v"+str(pack.version),148,23,139,42,14,C.MUTED,2).name="ComponentVersion"
    C.button(side,"退出",290,24,86,40,quit,"dark","close",15)
    var settings:=ConfigFile.new()
    var units:=0
    if settings.load("user://display.ini")==OK:units=int(settings.get_value("flight","units",0))
    view.panel(side,25,73,350,page.size.y-21.,"",units)
    page.resized.connect(_layout)

func _layout()->void:
    var side:=page.get_node("Sidebar") as Control
    side.position.x=page.size.x-400
    side.size.y=page.size.y
    side.get_child(0).size.y=page.size.y
    view.size=Vector2(side.position.x,page.size.y)
    view.layout_panel(page.size.y-21.)
