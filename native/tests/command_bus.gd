# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree

class Host:
    extends Node
    enum State {STARTUP,MENU,OPENING,LOCAL,REMOTE,PAUSE,REPLAY}
    var mode=State.MENU
    var home=preload("res://home.gd").new()
    var fields:Array=[]
    var preferences:Dictionary={"fov":64}
    var selection:Dictionary={"aircraft":"F-15C","hour":16.5,"runway":0,"weather":0,"scenario":0,"fuel":.72}
    var models:Array=["F-20","J-7G","MiG-29A","F-15C"]
    func _plan_changed(_reason):pass

var host:=Host.new()
var dsh:=preload("res://dsh/dsh_runtime.gd").new()
var calls:=0
var failed:=false

func _initialize():
    call_deferred("_test")

func check(flag:bool,note:String)->void:
    if not flag:
        failed=true
        push_error(note)
        quit(2)

func _test()->void:
    root.add_child(host)
    host.fields=JSON.parse_string(FileAccess.get_file_as_string("res://../data/airfields.json"))
    host.home.catalog=host.models
    host.home.charts=JSON.parse_string(FileAccess.get_file_as_string("res://../data/fleet.json"))
    host.home.aircraft_options=host.models
    host.home.wiki.build(host.home.charts,host.models)
    root.add_child(dsh)
    var test_root:=OS.get_environment("PAC_TEST_ROOT")
    if test_root.is_empty() or not test_root.get_file().begins_with("pac-command-"):
        if OS.get_cmdline_user_args().has("mcp"):
            quit(2)
            return
    else:dsh.agent_link.session_path=test_root.path_join("mcp-session.json")
    dsh.boot(host,true)
    var cmd=dsh.commands
    for schema in dsh.kernel.tool_schemas():
        var id:String=schema.name
        check(cmd.NAMES.has(id) and cmd.EXAMPLES.has(id) and cmd.caption(id)!=id,"missing shared command descriptor "+id)
        var sample:Dictionary=cmd.parse(cmd.EXAMPLES[id])
        check(sample.get("id")==id,"example does not parse "+id+" "+str(sample))
        if not sample.ok:continue
        var line:String=cmd.editable_line(id,sample.args)
        check(line!="" and cmd.parse(line).get("args")==sample.args,"receipt round trip "+id+" "+line)
    check(cmd.NAMES.size()==dsh.kernel.tool_schemas().size(),"unregistered command in catalogue")
    var quoted:={"query":"检查 \"襟翼\" | F-20 & 调试"}
    check(cmd.parse(cmd.editable_line("search_manual",quoted)).get("args")==quoted,"quoted receipt not round trippable")
    check(cmd.editable_line("search_manual",{"query":"x".repeat(8192)})=="","oversized line silently truncated")
    check(cmd.editable_line("bogus",{})=="","unknown tool editable")
    check(cmd.complete("Set-Wipers -Value ")==PackedStringArray(["0","1","2"]),"wipers offered invalid values")
    var terminal:=preload("res://console/panel.gd").new()
    root.add_child(terminal)
    terminal.size=Vector2(720.,400.)
    terminal.setup(dsh)
    check(terminal.stage("Invoke-Ejection") and cmd.executed==0 and not terminal.confirm.visible,"staging executed command")
    check(not terminal.stage("Get-Command") and terminal.command.text=="Invoke-Ejection","staging replaced draft")
    await terminal._submit(terminal.command.text)
    check(terminal.confirm.visible and cmd.executed==0,"staged operation bypassed approval")
    host.mode=Host.State.REPLAY
    terminal._confirm()
    check(not terminal.confirm.visible and cmd.executed==0 and terminal.command.text=="Invoke-Ejection","approval crossed scenes")
    host.mode=Host.State.MENU
    await terminal._submit(terminal.command.text)
    terminal.clear()
    check(terminal.pending.is_empty() and cmd.executed==0,"stale approval retained")
    terminal.free()
    check(cmd.complete("GeT-A").has("Get-Aircraft"),"command suggestion")
    check(cmd.complete("cl").has("Clear") and cmd.parse("Get-Command clear").info.commands.has("Clear"),"clear discovery")
    check(not cmd.parse("Clear -Force").ok and cmd.parse("Get-Help Clear").info.example=="Clear","clear command arguments")
    var actions:Array=dsh.kernel.get_tool("aircraft_command").parameters.properties.commands.items.properties.key["enum"]
    check(actions==cmd.SWITCHES.keys(),"tool and console action lists differ")
    for k in actions:
        var name_:String=cmd.SWITCHES[k][0]
        var example:Dictionary=cmd.help_for(name_)
        check(example.ok and cmd.parse(example.example).ok,"bad direct command "+name_)
    check(cmd.parse("Invoke-Ejection").confirm,"alias bypassed approval")
    check(cmd.parse("Set-RollTrim -Value -0.38").args.commands[0].value==-.38,"trim alias")
    check(not cmd.parse("Set-Gear 2").ok,"out of range value")
    check(cmd.parse("Get-FlightTelemetry false").args.include_peers==false,"legacy positional peer filter")
    check(cmd.parse("Invoke-Aircraft -Key GEAR -Value on").args==cmd.parse("Set-Gear on").args,"generic switch alias")
    check(cmd.complete("Invoke-Aircraft -Key flaps -Value ").has("0.5"),"generic switch completion")
    check(cmd.complete("Set-FlightPlan -Weather 台").has("台风"),"weather completion")
    check(cmd.parse("Get-Help Set-SimRate").ok,"numeric enum help")
    for bad in ["Invoke-Aircraft -Key gear -Value 2","Invoke-Aircraft -Key flaps -Value 0.2",
            "Invoke-Aircraft -Key mode -Value 1.5","Invoke-Aircraft -Key eject -Value 0",
            'Invoke-Aircraft -Commands [{"key":"gear","value":2}]',"Invoke-Aircraft -Commands []",
            "Set-Settings -Changes {bad}"]:
        check(not cmd.parse(bad).ok,"generic validation accepted "+bad)
    check(cmd.parse("Set-SimRate 0.25").ok and not cmd.parse("Set-SimRate 48").ok,"sim rate "+str(cmd.parse("Set-SimRate 0.25"))+" "+str(cmd.parse("Set-SimRate 48")))
    check(cmd.parse("Get-Command 配平").info.commands.size()>=3,"help filter")
    check(cmd.complete("Set-FlightPlan -air").has("-Aircraft"),"flag suggestion")
    check(cmd.complete("Set-FlightPlan -Aircraft F").has("F-15C"),"fleet completion")
    check(cmd.parse("Set-FlightControl -Pitch -0.31").ok,"signed number")
    check(cmd.parse("Get-DamageReport -OnlyDamaged").ok,"boolean flag")
    check(cmd.parse('Set-Settings -Changes {"fov": 82}').ok,"JSON object")
    check(cmd.parse("Invoke-Aircraft -Key eject").confirm,"command approval")
    check(cmd.parse("Set-Fault -Part engine1").confirm,"fault approval")
    for bad in ["Get-Settings | dir","Get-Settings; Get-Aircraft","Set-FlightPlan -Hour 31","Get-Settings -Bogus 1","Set-FlightPlan -Hour 7 -hour 9","Set-CameraView -Camera 90","Find-Manual -Query","Get-Secret","Invoke-Aircraft -Commands [{}]"]:
        check(not cmd.parse(bad).ok,"accepted "+bad)
    var query:Dictionary=await cmd.line("Find-Manual -Query '副翼'")
    check(query.ok and query.articles[0].title=="副翼","wiki query")
    var res:Dictionary=await dsh.loop._execute_tool("get_runways",{"query":"厦门"},"test",dsh.config)
    var expected:=host.fields.filter(func(field):return "厦门" in str(field.name)).size()
    check(res.ok and expected>0 and res.count==expected and cmd.executed==2,"DSH routing")
    var old:Dictionary=host.selection.duplicate(true)
    var invalid:Dictionary=await cmd.line("Set-FlightPlan -Aircraft J-7G -Runway INVALID")
    check(not invalid.ok and old==host.selection,"invalid transaction")
    for invalid_plan in ['Set-FlightPlan -Runway ""','Set-FlightPlan -Weather ""',
            "Set-FlightPlan -Fuel 0.5 -FuelKg 300","Set-FlightPlan -FuelKg -0.5","Set-FlightPlan"]:
        var invalid_result:Dictionary=await cmd.line(invalid_plan)
        check(not invalid_result.ok and old==host.selection,"partial change "+invalid_plan)
    host.mode=Host.State.REPLAY
    var fail:Dictionary=await cmd.line("Set-FlightPlan -Hour 7")
    check(not fail.ok,"replay mutated")
    host.mode=Host.State.MENU
    var link:=OS.get_cmdline_user_args().has("mcp")
    if link:
        var cfg:Dictionary=dsh.config.duplicate(true)
        cfg.mcp_mode=1 if OS.get_cmdline_user_args().has("readonly") else 2
        dsh.update_config(cfg,false)
        print("MCP ready ",dsh.agent_link.mode," ",FileAccess.file_exists(dsh.agent_link.session_path)," ", dsh.agent_link.session_path==test_root.path_join("mcp-session.json"))
        var limit:=Time.get_ticks_msec()+24000
        while Time.get_ticks_msec()<limit and not FileAccess.file_exists(test_root.path_join("mcp-test.end")):
            await process_frame
    dsh.agent_link.stop()
    print("Command bus OK ",cmd.executed)
    host.home.free()
    quit(2 if failed else 0)
