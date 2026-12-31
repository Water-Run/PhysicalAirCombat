# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## A local session and generated fixtures only. No clipboard read,
## external model connection or change to the user's clipboard.
const PANEL=preload("res://agent_panel.gd")
const SESSION=preload("res://dsh/dsh_session.gd")
class LocalLoop extends RefCounted:
    func is_running()->bool:return false
class LocalHost extends Node:
    var session=SESSION.new()
    var config:={"max_context_images":4}
    var loop=LocalLoop.new()
var failures:=0
var intercepted:=false

func check(ok:bool,note:String)->void:
    if not ok:
        failures+=1
        push_error(note)

func _initialize()->void:call_deferred("run")

func run()->void:
    var panel:=PANEL.new()
    root.add_child(panel)
    panel._panel=Control.new()
    panel.add_child(panel._panel)
    var host:=LocalHost.new()
    panel.add_child(host)
    panel.dsh=host
    host.session.qa_mode=true
    var editor:=PANEL.Composer.new()
    panel._input=editor
    panel._panel.add_child(editor)
    editor.intercept=func():intercepted=true;return true
    editor.grab_focus()
    var key:=InputEventKey.new()
    key.keycode=KEY_V
    # Command on macOS, Control elsewhere.
    key.command_or_control_autoremap=true
    key.pressed=true
    editor._input(key)
    check(intercepted,"paste before TextEdit")
    var image:=Image.create_empty(23,31,false,Image.FORMAT_RGB8)
    image.fill(Color.CORNFLOWER_BLUE)
    var png:=ProjectSettings.globalize_path("user://agent-paste-test.png")
    var source:=ProjectSettings.globalize_path("user://agent-paste-test.txt")
    check(image.save_png(png)==OK,"fixture")
    var file:=FileAccess.open(source,FileAccess.WRITE)
    file.store_string("test message")
    file.close()
    check(panel._paste_objects(PackedStringArray(),image),"bitmap")
    check(panel._paste_objects(PackedStringArray([source,png]),null),"files")
    check(editor.text.contains("test message") and not editor.text.contains(source),"editable draft")
    check(panel.pending_images.size()==2,"pending images")
    check(not panel._paste_objects(PackedStringArray(),null),"ordinary text")
    check(host.session.events.is_empty(),"paste must not send")
    var full:=Image.create(3200,2000,false,Image.FORMAT_RGB8)
    full.fill(Color("5c89b3"))
    panel._paste_bitmap(full)
    panel._paste_bitmap(full)
    var cycles:=0
    while panel._reading_bitmap and cycles<2000:
        await process_frame
        cycles+=1
    check(not panel._reading_bitmap and cycles>0,"bitmap did not yield to the event loop")
    check(panel.pending_images.size()==3 and panel.pending_images.back().width==1280,"one pending image per paste")
    check(host.session.events.is_empty(),"async paste must not send")
    var preview:=host.session.load_attachment_texture(panel.pending_images.back())
    check(preview!=null and preview.get_width()<=336 and preview.get_height()<=192,"cached preview")
    print("Screenshot paste 3200 x 2000, responsive frames ",cycles)
    panel._on_dsh_event("step/start",{"stepIndex":2,"maxSteps":8})
    panel._turn_bar(0.,540.)
    var begin:=panel._turn_start
    panel._update_activity(begin+900)
    var x:=panel._turn_pulse.position.x
    panel._update_activity(begin+65000)
    check(panel._turn_elapsed.text=="01:05","elapsed timer")
    check(x!=panel._turn_pulse.position.x,"visible animation")
    panel._on_dsh_event("turn/end",{})
    check(panel._turn_start<0 and not panel.is_processing(),"timer stopped")
    if OS.get_name()=="Windows":
        check(ClassDB.class_has_method("FlightRuntime","clipboard_files"),"native file list binding")
    panel.free()
    print("Agent clipboard and progress: ",failures," errors")
    quit(1 if failures else 0)
