# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise real command controls with an isolated synthetic transcript.
const C=preload("res://carbon.gd")
const FIXTURE=preload("res://tests/dsh_headless.gd")
var app:=FIXTURE.Host.new()
var dsh:=FIXTURE.RUNTIME.new()
var panel:=FIXTURE.PANEL.new()
var terminal:=preload("res://console/panel.gd").new()
var page:=preload("res://command_page.gd").new()
var failures:=0
var checks:=0

func _initialize()->void:
    if OS.get_environment("PAC_DSH_TEST")!="isolated":
        push_error("Use an isolated Godot profile and set PAC_DSH_TEST=isolated")
        quit(2)
        return
    run.call_deferred()

func check(ok:bool,why:String)->void:
    checks+=1
    if not ok:
        failures+=1
        push_error(why)

func settle(n:=4)->void:
    for i in n:await process_frame

func photo(key:String)->void:
    if DisplayServer.get_name()=="headless":return
    await RenderingServer.frame_post_draw
    var path:=ProjectSettings.globalize_path("res://../build/pictures/debug/")
    DirAccess.make_dir_recursive_absolute(path)
    check(root.get_texture().get_image().save_png(path+key+".png")==OK,"saving "+key)

func record(kind:String,fields:Dictionary)->void:
    dsh.session.append_event(kind,fields)
    dsh.kernel.emit_event(kind,fields)

func run()->void:
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
    if DisplayServer.get_name()=="headless":root.size=Vector2i(1280,760)
    root.add_child(app)
    root.add_child(dsh)
    dsh.boot(app,true)
    var config:=dsh.config.duplicate(true)
    config.merge({"model":"离线测试","protocol":"openai","provider":"custom","base_url":"http://127.0.0.1:1","api_key":"test-only"},true)
    dsh.update_config(config,false)
    var session:=dsh.session
    session.create_session("起落架与油量检查")
    session.bind_service(FIXTURE.CONFIG.service_scope(dsh.config))
    for i in 98:
        session.append_event("assistant/message",{"text":"较早的检查记录 %d"%i})
    root.add_child(page)
    page.setup()
    page.opened=true
    page.current_agent=true
    page.show()
    page._paint()
    C.full(page.body,terminal)
    terminal.setup(dsh)
    C.full(page.body,panel)
    panel.activity_changed.connect(page.status)
    panel.open(dsh,app,"menu",C.LIGHT)
    await settle()
    print("Debug panel viewport=",root.size," shell=",page.shell.size," editor=",panel.size)
    check(panel._feed.get_child_count()<90 and panel._feed.has_node("EarlierMessages"),"unbounded initial chat")
    panel._scroll.scroll_vertical=0
    await panel._earlier_messages()
    await settle()
    check(panel._feed.get_child_count()==98 and panel._scroll.scroll_vertical>0,"loading earlier messages lost the anchor")
    panel._jump_to_end()
    dsh.loop.running=true
    record("turn/start",{"turnId":"test","contextTag":"menu","replay":{}})
    record("user/message",{"turnId":"test","content":[{"type":"text","text":"帮我核对起落架手册和当前机型设置。"}]})
    record("step/start",{"turnId":"test","stepIndex":1})
    await settle()
    var old:=panel._input
    old.text="下一条问题"
    old.set_caret_column(2)
    old.grab_focus()
    var original:=panel._feed.get_child(0)
    panel._scroll.scroll_vertical=112
    var anchor:=panel._scroll.scroll_vertical
    var call:={"turnId":"test","stepIndex":1,"callId":"settings","name":"get_settings","arguments":{}}
    record("tool/call",call)
    await settle()
    var receipt:=call.duplicate()
    receipt.merge({"ok":true,"output":{"aircraft":"F-20","gear":true,"details":"0123456789".repeat(100)+"[url]END"}})
    record("tool/result",receipt)
    for i in 12:
        dsh.kernel.emit_event("answer/partial",{"text":"正在核对手册。".repeat(i+1)})
        await process_frame
    await settle()
    check(old==panel._input and original==panel._feed.get_child(0),"step rebuilt conversation or editor")
    check(old.text=="下一条问题" and old.get_caret_column()==2 and old.has_focus(),"lost active draft")
    check(abs(panel._scroll.scroll_vertical-anchor)<3 and panel._latest.visible,"incoming events moved reading position")
    panel._jump_to_end()
    dsh.loop.running=false
    record("turn/error",{"turnId":"test","error":"服务暂时不可用（HTTP 503）"})
    record("turn/end",{"turnId":"test","steps":2,"status":"error","stats":{"requests":2,"metered":1,"tokens":210,"tools":1,"failedTools":0,"elapsedMs":1790}})
    await settle()
    check(panel._feed.has_node("ResumeAnswer") and panel._feed.has_node("TurnSummary"),"missing receipt recovery or usage")
    await photo("agent")
    panel.expanded_tools[panel._tool_id(call)]=true
    panel._rebuild()
    await settle()
    var detail:=panel.find_child("ToolReceipt",true,false) as RichTextLabel
    check(detail!=null and "[url]END" in detail.get_parsed_text(),"receipt clipped or parsed as markup")
    panel.edit_command.connect(func(line):terminal.stage(line))
    var edit:=panel.find_child("EditInConsole",true,false) as Button
    check(edit!=null and not edit.disabled,"no editable command")
    if edit:edit.pressed.emit()
    check(terminal.command.text=="Get-Settings" and dsh.commands.executed==0,"edit dispatched or dropped a command")
    await photo("receipt")
    panel.suspend()
    page.current_agent=false
    page._paint()
    terminal.activate()
    await terminal._submit(terminal.command.text)
    await settle()
    check("F-20" in terminal.last_result and dsh.commands.executed==1,"staged command readback")
    app.mode=app.State.PAUSE
    app.frame={"tick":704,"hz":540,"own":{"id":"F-20","end":0},"slot":0,
        "state":{"fuel":1280.5,"fuelReleasedKg":0.,"tankKg":null,"tas":105.5,"roll":1.25}}
    var sparse:=dsh.tools._compact_state_after()
    check(sparse.gear_down==null and sparse.integrity_pct==null and sparse.throttle==null,"missing readback was reported as known")
    var fields:='Get-Frame -Fields ["state.fuel","state.fuelReleasedKg","state.tankKg","state.roll","state.missing"]'
    terminal.clear()
    check(terminal.stage(fields),"stage field report")
    await terminal._submit(fields)
    await settle()
    var displayed:=terminal.transcript.get_parsed_text()
    check("第 704 步" in displayed and "1280.5  kg" in displayed and "0.0  kg" in displayed,"missing units or zero in frame display")
    check("未知" in displayed and "缺少字段" in displayed and "1.25  deg" in displayed,"missing and unknown merged or wrong roll unit")
    check(JSON.parse_string(terminal.last_result).fields["state.fuel"].value==1280.5 and app.captures==0,"lost original frame or acquired pixels")
    await terminal._submit("Get-Frame -Find fuel -Limit 1")
    check("-Offset 1" in terminal.transcript.get_parsed_text(),"missing next page hint")
    app.mode=app.State.MENU
    await settle()
    await photo("terminal")
    for language in ["zh_CN","zh_TW","en","fr","de","ja","ko","ru","es"]:
        C.UI.install(language)
        if not language.begins_with("zh"):
            for label in ["查找","复制结果","在控制台编辑","继续回答","加载更早的消息","复制上一次命令的完整文字结果","工具成功 %d/%d","%d 次请求","步率未知"]:
                check(C.UI.text(label)!=label,"missing translation "+language+" "+label)
        # The display is translated before substitution, tokens and raw
        # packets retain the same paths, flags and numbers in every locale.
        app.mode=app.State.PAUSE
        terminal.clear()
        var sample:="Get-Frame -Find fuel -Limit 1"
        await terminal._submit(sample)
        var localized:=terminal.transcript.get_parsed_text()
        var title:=C.UI.text("%s   ·   第 %d 步   ·   %s   ·   %d 项")%[C.UI.text("现场"),704,"540 Hz",1]
        check(title in localized and "-Offset 1" in localized and "> "+sample in localized,"localized frame report "+language)
        check(JSON.parse_string(terminal.last_result).fields["state.fuel"].value==1280.5,"value changed with language "+language)
        await terminal._submit("Get-Frame -Find fuel -Limit 0")
        check(C.UI.text("-Limit 应为 1 至 64 的整数。") in terminal.transcript.get_parsed_text(),"untranslated limit error "+language)
        app.mode=app.State.MENU
        for light in [true,false]:
            C.apply_palette(light,0)
            for extent in [Vector2(720.,350.),Vector2(920.,520.),Vector2(1360.,710.)]:
                terminal.size=extent
                terminal._layout()
                var end:=0.
                for item in [terminal.heading,terminal.state,terminal.find_output,terminal.find_history,terminal.copy_result,terminal.sheet.get_node("CopyMCP"),terminal.sheet.get_node("ClearConsole")]:
                    if not item.visible:continue
                    check(item.position.x>=end and item.get_rect().end.x<=extent.x,"overlapping header "+str(item.name))
                    end=item.get_rect().end.x
                terminal._open_find(true)
                check(terminal.query.has_focus() and terminal.query.get_rect().end.x<=terminal.previous.position.x,"history layout")
                terminal._close_find()
    C.UI.install("zh_CN")
    terminal.conceal(true)
    app.home.free()
    print("Debug panel checks=",checks," failures=",failures)
    quit(1 if failures else 0)
