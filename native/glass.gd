# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The main window while the program loads: no frame and no background, so
## that only what is drawn can be seen on the desktop. Everything else uses
## an ordinary opaque window. Desktop builds start with a clear window, see
## the *.desktop entries in project.godot.
const SIZE:=Vector2i(1440,810)

static func available()->bool:
    return not OS.has_feature("mobile") and DisplayServer.get_name()!="headless" and DisplayServer.is_window_transparency_available()

static func clear(window:Window)->void:
    if not available():return
    if not window.borderless:window.borderless=true
    window.transparent=true
    window.transparent_bg=true

# Leaves the mode alone. A window that is not maximised keeps its drawing
# area, which would otherwise shrink by the frame that is added around it.
static func solid(window:Window)->void:
    if OS.has_feature("mobile") or DisplayServer.get_name()=="headless":return
    pass_clicks(window,Rect2())
    window.transparent_bg=false
    window.transparent=false
    if not window.borderless:return
    var extent:=window.size
    window.borderless=false
    if window.mode==Window.MODE_WINDOWED:window.size=extent

# Only this part of a clear window takes the mouse. The rest of the desktop
# stays usable while something loads. An empty area takes all of it again.
static func pass_clicks(window:Window,area:Rect2)->void:
    window.mouse_passthrough_polygon=PackedVector2Array() if not area.has_area() else PackedVector2Array([
        area.position,Vector2(area.end.x,area.position.y),area.end,Vector2(area.position.x,area.end.y)])
