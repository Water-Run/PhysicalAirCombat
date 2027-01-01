# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const PANEL=preload("res://console/panel.gd")
const C=preload("res://carbon.gd")
class Host extends Node:
    signal config_changed(value)
    signal show_console
    var config={"mcp_mode":0}
    var commands=preload("res://console/commands.gd").new()
    var session=preload("res://dsh/dsh_session.gd").new()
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

func press(code:Key,ctrl:=false)->void:
    var e:=InputEventKey.new()
    e.keycode=code
    e.command_or_control_autoremap=ctrl
    e.pressed=true
    expect(pane.receive(e),"unhandled navigation")

func pointer(position:Vector2,code:MouseButton,down:bool)->void:
    var move:=InputEventMouseMotion.new()
    move.position=position
    move.global_position=position
    root.push_input(move,true)
    var event:=InputEventMouseButton.new()
    event.position=position
    event.global_position=position
    event.button_index=code
    event.pressed=down
    if code==MOUSE_BUTTON_LEFT:event.button_mask=MOUSE_BUTTON_MASK_LEFT if down else 0
    root.push_input(event,true)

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
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
    if DisplayServer.get_name()=="headless":root.size=Vector2i(960,600)
    root.add_child(fixture)
    fixture.commands.setup(fixture,fixture)
    root.add_child(pane)
    pane.size=Vector2(960.,600.)
    fixture.session.qa_mode=true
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
    await show_text("Set")
    var count:=pane.offered.size()
    expect(count>10 and pane.pick_bar.visible,"no long completion list")
    for i in 10:press(KEY_DOWN)
    expect(pane.cursor==10 and pane.command.text=="Set","down changed unaccepted input")
    expect(pane.command.suggestion==pane.offered[10].substr(3),"inline preview out of sync")
    expect(pane.first_pick==11-pane.visible_picks and pane.pick_bar.value==pane.first_pick,"active item not in view")
    press(KEY_UP)
    var item:=pane.offered[9]
    await photo("navigation")
    tab()
    expect(pane.command.text==item,"Tab skipped arrow selection")
    press(KEY_ESCAPE)
    press(KEY_UP)
    expect(pane.command.text==pane.history[-1],"history did not resume")
    press(KEY_DOWN)
    expect(pane.command.text==item,"unfinished input lost")
    await show_text("Set")
    press(KEY_UP)
    expect(pane.cursor==count-1 and pane.first_pick==count-pane.visible_picks,"reverse wrap")
    press(KEY_DOWN)
    expect(pane.cursor==0 and pane.first_pick==0,"forward wrap")
    var point:=pane.picks[1].get_global_rect().get_center()
    for i in 3:
        pointer(point,MOUSE_BUTTON_WHEEL_DOWN,true)
        pointer(point,MOUSE_BUTTON_WHEEL_DOWN,false)
    await process_frame
    expect(pane.first_pick>0 and pane.command.text=="Set","wheel missed list")
    pane.pick_bar.value=pane.pick_bar.max_value
    expect(pane.first_pick==count-pane.visible_picks,"last item not reachable")
    var last:=pane.offered[-1]
    await photo("scroll-end")
    var bottom:=pane.picks[pane.visible_picks-1].get_global_rect().get_center()
    pointer(bottom,MOUSE_BUTTON_LEFT,true)
    await process_frame
    pointer(bottom,MOUSE_BUTTON_LEFT,false)
    await process_frame
    expect(pane.command.text==last and pane.command.has_focus(),"click did not accept scrolled item")
    await show_text("Cl")
    expect(pane.offered.has("Clear"),"clear omitted from completion")
    expect(fixture.commands.parse("Get-Help Clear").info.command=="Clear","help missing")
    for value in ["Clear","clear","cls","Clear-Host"]:
        await show_text(value)
        pane._out("old transcript")
        await pane._submit(value)
        await process_frame
        expect(pane.history[-1]==value and not "old transcript" in pane.transcript.get_parsed_text(),"clear or history")
    pane._out("old transcript")
    var wipe:=InputEventKey.new()
    wipe.keycode=KEY_L
    wipe.pressed=true
    expect(not pane.receive(wipe),"plain L taken from typing")
    wipe.ctrl_pressed=true
    wipe.alt_pressed=true
    expect(not pane.receive(wipe) and "old transcript" in pane.transcript.get_parsed_text(),"AltGr+L cleared output")
    wipe.alt_pressed=false
    expect(pane.receive(wipe) and not "old transcript" in pane.transcript.get_parsed_text(),"Ctrl+L")
    await show_text("Get-Help 起落架")
    await pane._submit("Get-Help 起落架")
    await process_frame
    expect(pane.history[-1]=="Get-Help 起落架" and "起落架" in pane.transcript.get_parsed_text(),"Chinese input lost")
    expect(pane.command.text=="Get-Help 起落架" and pane.command.has_focus(),"failed command was erased")
    await show_text("未完成的草稿")
    press(KEY_R,true)
    expect(pane.finder.visible and pane.query.has_focus(),"history search did not get focus")
    pane.query.text="起落"
    pane.query.text_changed.emit(pane.query.text)
    expect(pane.history_choice.text=="Get-Help 起落架","history match")
    press(KEY_ESCAPE)
    expect(pane.command.text=="未完成的草稿" and pane.command.has_focus(),"dismissed search changed prompt")
    press(KEY_R,true)
    pane.query.text="canopy"
    pane.query.text_changed.emit(pane.query.text)
    var prior:=pane.output_rows.size()
    press(KEY_ENTER)
    await process_frame
    expect(pane.command.text=="Set-Canopy -Value 1" and prior==pane.output_rows.size(),"history Enter executed or lost result")
    pane.command.undo()
    expect(pane.command.text=="未完成的草稿","history choice discarded original draft")
    pane.pending=pane.command.text
    pane.confirm.show()
    press(KEY_L,true)
    expect(not pane.confirm.visible and pane.pending=="" and pane.last_result.is_empty(),"clear retained an actionable approval")
    for i in 200:pane._out("Get-Command   %03d"%i)
    for i in 4:await process_frame
    var bar:=pane.transcript.get_v_scroll_bar()
    expect(bar.max_value>bar.page and bar.value>=bar.max_value-bar.page-2.,"new lines not visible")
    press(KEY_F,true)
    pane.query.text="get-command   01"
    pane.query.text_changed.emit(pane.query.text)
    for i in 3:await process_frame
    expect(pane.hit_rows.size()==10 and bar.value<bar.max_value*.5,"search failed to reveal first hit")
    press(KEY_UP)
    expect(pane.match_index==9,"reverse search wrap")
    press(KEY_ENTER)
    expect(pane.match_index==0,"forward search wrap")
    await photo("search")
    pane.query.text="no such output"
    pane.query.text_changed.emit(pane.query.text)
    expect(pane.hit_character==-1 and pane.next.disabled,"no-match highlight persisted")
    press(KEY_ESCAPE)
    expect(pane.visible and not pane.finder.visible and pane.command.text=="未完成的草稿","search Escape discarded draft")
    bar.value=183.
    var anchor:=bar.value
    pane._out("arrival")
    for i in 3:await process_frame
    expect(absf(bar.value-anchor)<2. and pane.latest.visible,"reading anchor changed")
    pane.latest.pressed.emit()
    for i in 3:await process_frame
    expect(bar.value>=bar.max_value-bar.page-2. and not pane.latest.visible,"jump to bottom")
    var example:=Image.load_from_file(ProjectSettings.globalize_path("res://../data/surface/strait.webp"))
    if example==null:
        example=Image.create(460,260,false,Image.FORMAT_RGB8)
        example.fill(C.PALE)
    var block:=fixture.session.store_image(example,"航图")
    pane._append(["",0,block])
    for i in 4:await process_frame
    expect(bar.value>=bar.max_value-bar.page-2.,"image not visible")
    expect("查看大图" in pane.transcript.get_parsed_text(),"missing image link")
    await photo("attachment")
    pane.transcript.meta_clicked.emit(block)
    expect(pane.viewer.visible and pane.picture.texture.get_width()==block.width,"no original image")
    press(KEY_ESCAPE)
    expect(not pane.viewer.visible and pane.visible,"image Escape closed console")
    pane._append(["",0,{"type":"image","attachmentId":"missing"}])
    expect("图像加载失败" in pane.transcript.get_parsed_text(),"missing image error")
    await show_text("no-match")
    expect(pane.command.suggestion.is_empty(),"unexpected preview")
    await show_text("")
    expect(pane.offered.is_empty(),"stale matches after clearing")
    bar.value=0
    for i in 650:pane._out("日志 %d"%i)
    for i in 4:await process_frame
    expect(pane.output_rows.size()<=pane.MAX_ROWS and not pane.follow_tail and bar.value<5.,"scrollback while detached")
    expect("日志 649" in pane.transcript.get_parsed_text(),"last result disappeared")
    print("Console preview checks ",passed)
    quit(0 if passed else 1)
