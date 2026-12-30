# SPDX-License-Identifier: GPL-3.0-or-later
extends CanvasLayer
## A single full-viewport surface, with two persistent controls. The visible
## child owns keyboard input. Switching tabs never creates another modal.
const C=preload("res://carbon.gd")
signal requested(agent:bool)
signal dismissed
var shell:=Panel.new()
var body:=Control.new()
var agent_tab:Button
var console_tab:Button
var leave:Button
var mark:ColorRect
var line:ColorRect
var current_agent:=false
var opened:=false
var origin_focus:Control
var revision:=0
var replay_owner:Node
var replay_processing:=false
var held_flight:Node
var active_capture:=false
var approval:=false
var running:=false

func setup()->void:
    layer=128
    name="CommandPage"
    hide()
    C.full(self,shell)
    shell.name="FullScreen"
    shell.mouse_filter=Control.MOUSE_FILTER_STOP
    shell.theme=C.theme()
    agent_tab=C.button(shell,"智能体",0.,0.,100.,60.,func():requested.emit(true),"selected","pilot",19)
    console_tab=C.button(shell,"控制台",100.,0.,100.,60.,func():requested.emit(false),"ghost","keyboard",19)
    leave=C.button(shell,"",200.,0.,60.,60.,func():dismissed.emit(),"ghost","close")
    agent_tab.name="AgentTab"
    console_tab.name="ConsoleTab"
    leave.name="ClosePage"
    agent_tab.tooltip_text="切换到智能体  ·  反引号"
    console_tab.tooltip_text="切换到控制台  ·  Alt + 反引号"
    leave.tooltip_text="关闭页面  ·  Esc"
    for tab in [agent_tab,console_tab]:
        tab.text=""
        tab.icon=null
        var icon:=TextureRect.new()
        icon.name="Symbol"
        icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        icon.mouse_filter=Control.MOUSE_FILTER_IGNORE
        icon.texture=C.icon("pilot" if tab==agent_tab else "keyboard")
        tab.add_child(icon)
        C.label(tab,"",0.,0.,120.,56.,19,C.INK,1).name="Title"
        C.label(tab,"反引号" if tab==agent_tab else "Alt + 反引号",0.,0.,102.,56.,14,C.MUTED,0).name="Hotkey"
    for item in [agent_tab,console_tab,leave]:
        item.focus_mode=Control.FOCUS_NONE
        item.accessibility_name=item.tooltip_text
    line=C.divider(shell,0.,0.,1.,1.,C.RULE)
    mark=C.divider(shell,0.,0.,1.,4.,C.BLUE)
    C.full(shell,body)
    body.name="Content"
    body.clip_contents=true
    shell.resized.connect(_layout)
    C.palette_events.changed.connect(_paint)
    _paint()

func _layout()->void:
    var rect:=shell.size
    var height:=50. if rect.y<530. or rect.x<570. else 62.
    var width:=maxf(1.,(rect.x-height)*.5)
    for i in 2:
        var button:=agent_tab if i==0 else console_tab
        button.position=Vector2(i*width,0.)
        button.size=Vector2(width,height)
        var active:bool=(i==0)==current_agent
        var title:=button.get_node("Title") as Label
        var icon:=button.get_node("Symbol") as TextureRect
        var keys:=button.get_node("Hotkey") as Label
        var px:=16 if width<224. else 19
        title.text="智能体" if i==0 else "控制台"
        if i==0 and (approval or running):
            title.text+=("   待确认" if approval else "   进行中") if width>218. else " ●"
        var text_w:=ceilf(C.font(1).get_string_size(C.UI.text(title.text),HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)+2.
        title.add_theme_font_size_override("font_size",px)
        title.add_theme_color_override("font_color",C.INK if active else C.MUTED)
        icon.visible=width>=141.
        icon.modulate=C.PALE if active else C.MUTED
        var icons:=30. if icon.visible else 0.
        var start:=(width-text_w-icons)*.5
        icon.position=Vector2(start,(height-22.)*.5)
        icon.size=Vector2(22.,22.)
        title.position=Vector2(start+icons,0.)
        title.size=Vector2(text_w,height)
        keys.visible=width>371.
        keys.position=Vector2(width-159.,0.)
        keys.size=Vector2(139.,height)
        keys.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        keys.add_theme_color_override("font_color",C.PALE if active else C.MUTED)
    leave.position=Vector2(rect.x-height,0.)
    leave.size=Vector2.ONE*height
    line.position.y=height-1.
    line.size=Vector2(rect.x,1.)
    mark.position=Vector2(0. if current_agent else width,height-4.)
    mark.size=Vector2(width,4.)
    body.offset_top=height

func _paint()->void:
    shell.add_theme_stylebox_override("panel",C.rect(C.BASE,0.))
    C.skin(agent_tab,"selected" if current_agent else "ghost")
    C.skin(console_tab,"ghost" if current_agent else "selected")
    line.color=C.RULE
    mark.color=C.BLUE
    _layout()

func status(waiting:bool,busy:bool)->void:
    approval=waiting
    running=busy
    agent_tab.tooltip_text="有操作等待确认，切换后核对" if approval else "切换到智能体  ·  反引号"
    _layout()

func enter(app:Node,agent:bool)->void:
    if not opened:
        origin_focus=get_viewport().gui_get_focus_owner()
        app._unlock_pointer()
        app.driver.clear_held()
        if app.mode==app.State.REPLAY and is_instance_valid(app.playback):
            replay_owner=app.playback
            replay_processing=replay_owner.is_processing()
            app.playback.held_code=0
            app.playback.drag=false
            app.playback.inspection.cancel()
            replay_owner.set_process(false)
        if app.mode in [app.State.LOCAL,app.State.REPLAY] and is_instance_valid(app.flight):
            held_flight=app.flight
            app.flight.pause(true)
        opened=true
    revision+=1
    current_agent=agent
    shell.show()
    show()
    _paint()

func finish(app:Node)->void:
    if not opened:return
    revision+=1
    opened=false
    hide()
    if is_instance_valid(replay_owner) and app.mode==app.State.REPLAY and app.playback==replay_owner:
        replay_owner.set_process(replay_processing)
    if is_instance_valid(held_flight) and app.flight==held_flight:
        if app.mode==app.State.LOCAL:app.flight.pause(false)
        elif app.mode==app.State.REPLAY and is_instance_valid(replay_owner) and app.playback==replay_owner:
            app.flight.pause(not app.playback.playing)
    replay_owner=null
    held_flight=null
    if is_instance_valid(origin_focus) and origin_focus.is_visible_in_tree() and not origin_focus.is_queued_for_deletion():
        origin_focus.grab_focus()
    origin_focus=null
