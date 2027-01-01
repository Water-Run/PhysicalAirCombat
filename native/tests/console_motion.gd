# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Isolated command flow against a real paused F-20 frame. Pass --frames
## after -- with --fixed-fps 60 to keep the actual frames for review.
const C=preload("res://carbon.gd")
const MOTION=preload("res://motion.gd")
const SYNTAX=preload("res://console/syntax.gd")
const FIXTURE=preload("res://tests/dsh_headless.gd")
var app:=FIXTURE.Host.new()
var dsh:=FIXTURE.RUNTIME.new()
var page:=preload("res://command_page.gd").new()
var pane:=preload("res://console/panel.gd").new()
var checks:=0
var failures:=0
var folder:=""
var lights:=false
var capture:=false
var count:=0
var rendered:=false

func _initialize()->void:
    if OS.get_environment("PAC_DSH_TEST")!="isolated":
        push_error("Use an isolated profile and set PAC_DSH_TEST=isolated")
        quit(2)
        return
    lights=OS.get_cmdline_user_args().has("--light")
    rendered=DisplayServer.get_name()!="headless"
    capture=rendered and OS.get_cmdline_user_args().has("--frames")
    folder=ProjectSettings.globalize_path("res://../build/pictures/console-motion/")+("light/" if lights else "dark/")
    if rendered:DirAccess.make_dir_recursive_absolute(folder)
    run.call_deferred()

func check(ok:bool,why:String)->void:
    checks+=1
    if ok:return
    failures+=1
    push_error("Console: "+why)

func advance(n:int,still:="")->void:
    for i in n:
        if rendered:
            await RenderingServer.frame_post_draw
            if capture or (i==n-1 and not still.is_empty()):
                var image:=root.get_texture().get_image()
                if capture:
                    if image.save_png(folder+"%05d.png"%count)!=OK:push_error("Frame write failed")
                if i==n-1 and not still.is_empty():image.save_png(folder+still+".png")
        else:await process_frame
        count+=1

func key(code:Key)->void:
    var e:=InputEventKey.new()
    e.pressed=true
    e.keycode=code
    check(pane.receive(e),"unhandled key "+str(code))

func check_problem_pixels()->void:
    if not rendered:return
    var shot:=root.get_texture().get_image()
    var field:=pane.command
    var pos:=Vector2i(field.global_position)
    var y:=pos.y+int(field.size.y)-7
    var end:=pos.x+roundi(field.get_caret_draw_pos().x)
    var size:=field.get_theme_font("font").get_string_size("-Limit 0",HORIZONTAL_ALIGNMENT_LEFT,-1,field.get_theme_font_size("font"))
    var first:=end-roundi(size.x)
    var count_red:=0
    for x in range(first,end):
        for dy in range(pos.y+4,y-3):
            if shot.get_pixel(x,dy).is_equal_approx(Color.TRANSPARENT):continue
            var pixel:=shot.get_pixel(x,dy)
            var ink:=SYNTAX.ink(SYNTAX.ERROR)
            if absf(pixel.r-ink.r)+absf(pixel.g-ink.g)+absf(pixel.b-ink.b)<.14:count_red+=1
    check(count_red>=12,"error metadata did not recolour the actual glyphs")
    for x in [first+4,end-5,first-6]:
        var pixel:=shot.get_pixel(x,y)
        var delta:=absf(pixel.r-C.DANGER.r)+absf(pixel.g-C.DANGER.g)+absf(pixel.b-C.DANGER.b)
        check((delta<.10)==(x>=first),"error underline missed glyph boundary "+str(x))

func type_text(value:String,interval:=3)->void:
    for ch in value:
        pane.command.insert_text_at_caret(ch)
        pane._sync_edit()
        await advance(interval)

func verify_syntax()->void:
    var example:='Set-Settings -Changes {"name":"含 \\"转义\\" & 空格","n":-1.25e-3,"active":false}'
    var parts:=SYNTAX.spans(example)
    var expected:={"Set-Settings":SYNTAX.COMMAND,"-Changes":SYNTAX.OPTION,'"name"':SYNTAX.KEY,
        '"含':SYNTAX.STRING,"-1.25e-3":SYNTAX.NUMBER,"false":SYNTAX.LITERAL,"{":SYNTAX.SYMBOL}
    for token in expected:
        var matched:=false
        for i in range(0,parts.size(),2):
            if parts[i]==example.find(token) and parts[i+1]==expected[token]:matched=true
        check(matched,"wrong role for "+token)
    var rich:=RichTextLabel.new()
    root.add_child(rich)
    var hit:=example.find("Settings")
    SYNTAX.write(rich,example,C.INK,parts,hit,22)
    check(rich.get_parsed_text()==example,"search spanning tokens corrupted input")
    rich.free()
    check(dsh.commands.complete('Get-Frame -Fields ["state.fuel", ').is_empty(),"flag inside JSON")
    check(dsh.commands.complete('Find-Manual -Query "Set- ').is_empty(),"flag inside a string")
    check(dsh.commands.complete('Get-Frame -Fields ["state.fuel", "state.nz"] -T').has("-Tick"),"no flag after closed JSON")
    check(dsh.commands.complete("Get-Frame -Find ").is_empty(),"inserted a flag in place of a value")
    check(not dsh.commands.complete("Get-Frame -Find fuel ").has("-Fields"),"offered incompatible field filter")
    check(dsh.commands.complete("Get-DamageReport -OnlyDamaged -E").has("-EventLimit"),"no flag after boolean switch")
    for example_case in [["Get-Fraem", "Get-Fraem"],["Set-FlightControl -Pitch 4", "-Pitch 4"],
            ["  Get-Frame -Find '含 空格'   -LimiT abc","abc"],["Get-Frame -Limit 4 -Limit 2","-Limit"],
            ["Get-Frame -Fields [bad]","[bad]"],["Get-Frame -Find fuel -Missing 2","-Missing"]]:
        var line:=str(example_case[0])
        var result:=dsh.commands.parse(line)
        var span:=dsh.commands.problem_span(line,result)
        check(not result.ok and span.x==line.rfind(example_case[1]) and line.substr(span.x,span.y-span.x)==example_case[1],"error location "+line)
    var minimum:=100.
    for day in [false,true]:
        for tone in C.ACCENTS.size():
            C.apply_palette(day,tone)
            for role in range(SYNTAX.PREFIX+1):
                for bg:Color in [C.FIELD,C.PANEL,C.TINT.lerp(C.PALE,.10)]:
                    var ratio:=SYNTAX.contrast(SYNTAX.ink(role),bg)
                    minimum=minf(ratio,minimum)
                    check(ratio>=4.5,"low contrast "+str([day,tone,role,ratio]))
    print("Console syntax min contrast ",minimum)
    C.apply_palette(lights,3 if lights else 0)

func run()->void:
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
    if not rendered:root.size=Vector2i(1280,720)
    root.add_child(app)
    app.home.aircraft_options=app.models
    app.runtime=ClassDB.instantiate("FlightRuntime")
    if not is_instance_valid(app.runtime) or not app.runtime.open(ProjectSettings.globalize_path("res://../data")):
        push_error("Native simulation required")
        quit(1)
        return
    var config:={"aircraft":"F-20","scenario":0,"runway":0,"weather":1,"assist":false,"assistLevel":0,
        "physicsHz":540,"loadout":3,"fuel":.75,"hour":11.,"sandbox":1,"testHeight":1200.,"testSpeed":142.,
        "testSink":0.,"testBank":0.,"testPitch":1.}
    app.packet=app.runtime.exchange(JSON.stringify({"op":"start","config":config,"archive":true}))
    app.frame=JSON.parse_string(app.packet)
    check(app.frame.get("ok",false),"initial frame missing")
    app.mode=app.State.PAUSE
    var initial:=app.frame.duplicate(true)
    root.add_child(dsh)
    dsh.boot(app,true)
    verify_syntax()
    root.add_child(page)
    page.setup()
    page.opened=true
    page.show()
    C.full(page.body,pane)
    pane.setup(dsh)
    pane.activate()
    await pane._submit("Get-Help Set-FlightControl")
    await advance(27,"help")
    await type_text("Get-")
    await advance(12,"matches")
    var frame_index:=pane.offered.find("Get-Frame")
    check(frame_index>0,"frame completion not offered")
    var travelled:=false
    for i in maxi(0,frame_index):
        var start:=pane.pick_marker.position.y
        key(KEY_DOWN)
        check(pane.command.text=="Get-" and pane.command.suggestion==pane.offered[i+1].substr(4),"selection committed characters")
        for j in 10:
            await advance(1)
            var y:=pane.pick_marker.position.y
            if y>start and y<pane.marker_y:travelled=true
        check(is_equal_approx(pane.pick_marker.position.y,pane.marker_y),"indicator missed focused row")
    if not MOTION.still():check(travelled,"no intermediate marker frame")
    key(KEY_TAB)
    check(pane.command.text=="Get-Frame","Tab skipped highlighted entry")
    await advance(4,"accepted")
    if not MOTION.still():check(pane.command.accept_phase>0. and pane.command.accept_phase<1.,"no acceptance pulse")
    await advance(23)
    await type_text(" -Fi")
    await advance(12,"options")
    for i in pane.offered.find("-Fields"):key(KEY_DOWN)
    key(KEY_TAB)
    await advance(18)
    await type_text(' ["state.tas","state.fuel","state.nz"]',2)
    await advance(21,"typed")
    var command:=pane.command.text
    check(command=='Get-Frame -Fields ["state.tas","state.fuel","state.nz"]',"preview leaked into command")
    key(KEY_ENTER)
    await advance(4,"result")
    check(pane.outcome==pane.SUCCEEDED and pane.command.text.is_empty(),"no success signal")
    check(JSON.parse_string(pane.last_result).fields["state.fuel"].value==initial.state.fuel,"wrong fuel echo")
    if not MOTION.still():check(pane.command.response_phase>0. and pane.command.response_phase<1.,"no result transition")
    await advance(42,"readings")
    await type_text("Get-Frame -Find fuel -Limit 0",2)
    key(KEY_ENTER)
    await advance(39,"invalid")
    check(pane.outcome==pane.FAILED and pane.command.text.ends_with("-Limit 0"),"error lost original command")
    var syntax:=pane.command.syntax_highlighter as SYNTAX
    check(syntax.problem.x==pane.command.text.find("-Limit") and syntax.problem.y==pane.command.text.length(),"failed argument not highlighted")
    check(syntax.get_line_syntax_highlighting(0).get(syntax.problem.x,{}).get("color")==SYNTAX.ink(SYNTAX.ERROR),"failed argument colour")
    check_problem_pixels()
    pane.command.backspace()
    await type_text("4")
    check(pane.outcome==pane.IDLE and syntax.problem.x<0,"old error attached to edited text")
    key(KEY_ENTER)
    await advance(55,"corrected")
    check(pane.outcome==pane.SUCCEEDED,"valid retry rejected")
    capture=false
    var output:=pane.transcript.get_parsed_text()
    check("> "+command in output,"echo changed the command")
    pane._open_find(false)
    pane.query.text="Frame -Fields"
    pane._query_changed(pane.query.text)
    await advance(5,"search")
    check(pane.hit_character>=0 and output==pane.transcript.get_parsed_text(),"search lost highlighted text")
    pane._close_find()
    C.apply_palette(not lights,5)
    await advance(3)
    check(output==pane.transcript.get_parsed_text(),"palette lost receipt")
    C.apply_palette(lights,3 if lights else 0)
    pane.command.text="Get-Frame\t-Ti\t0"
    pane.command.caret_column=13
    pane._sync_edit()
    key(KEY_TAB)
    check(pane.command.text=="Get-Frame\t-Tick\t0","tab-delimited completion lost tail")
    pane.command.clear()
    await type_text("Set",1)
    for i in 16:key(KEY_DOWN)
    key(KEY_UP)
    await advance(10)
    check(pane.cursor==15 and pane.command.text=="Set" and pane.pick_marker.visible,"fast scrolling lost selected entry")
    key(KEY_ESCAPE)
    check(not pane.pick_marker.visible,"collapsed menu retained focus indicator")
    MOTION.frozen=true
    pane.muted_input=""
    pane._changed("Set")
    key(KEY_DOWN)
    key(KEY_TAB)
    check(pane.command.accept_phase==1. and pane.command.ghost_phase==1. and pane.pick_marker.position.y==pane.marker_y,"reduced motion ignored")
    check(pane.command.text==pane.offered[1],"reduced motion changed the selected command")
    pane.conceal(false)
    check(not pane.pick_marker.visible and not pane.command.has_meta("accept"),"motion survived tab change")
    check(app.frame==initial and app.captures==0 and dsh.llm.requests_sent==0,"UI changed the frame, captured the viewport or contacted a model")
    pane.conceal(true)
    app.runtime.close()
    app.home.free()
    print("Console motion checks=",checks," failures=",failures," frames=",count," travelled=",travelled)
    quit(1 if failures else 0)
