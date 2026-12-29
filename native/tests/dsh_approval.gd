# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/dsh_headless.gd"
## Inherit only the isolated profile, mock host, run guard and fixture
## adapters. Replace simulator mutations with a local counter.
const REVIEW=preload("res://dsh/dsh_approval.gd")
const CONSENT:="请在模拟器里给机鼻注入故障。"
var calls:=0
var prompts:=0
var saw_review:=0
var allow:=false
var interrupt:=""
var policy_log:=PackedStringArray()

func accepted(_args:Dictionary)->Dictionary:
	calls+=1
	return {"ok":true,"probe":calls}

func watch(kind:String,data:Dictionary)->void:
	if kind=="tool/approval_required":
		prompts+=1
		policy_log.append(str(data.policy))
		if interrupt=="cancel_prompt":dsh.loop.cancel_turn()
		else:dsh.loop.approve_pending(allow)
	elif kind=="tool/review":
		saw_review+=1
		if interrupt=="cancel_request":
			get_root().get_tree().create_timer(.04).timeout.connect(dsh.loop.cancel_turn)
		elif interrupt=="scene":
			get_root().get_tree().create_timer(.04).timeout.connect(func():app.mode=app.State.REPLAY)
		elif interrupt=="setting":
			get_root().get_tree().create_timer(.04).timeout.connect(func():
				var changed:Dictionary=dsh.config.duplicate(true)
				changed.approval_mode="each"
				dsh.update_config(changed,false))

func attempt(mode:String,scenario:String,approve:bool,tool:="inject_fault",args:={"part":"nose"},text:=CONSENT,protocol:="openai")->Dictionary:
	var cfg:=_config(protocol,scenario)
	cfg.approval_mode=mode
	dsh.update_config(cfg,false)
	allow=approve
	dsh.loop.running=true
	dsh.loop._cancelled=false
	dsh.loop._player_text=text
	dsh.loop._reviewed.clear()
	dsh.loop._read_only=false
	var result:Dictionary=await dsh.loop._execute_tool(tool,args,"fixture",cfg)
	dsh.loop.running=false
	dsh.loop._player_text=""
	return result

func _run()->void:
	root.add_child(app)
	app.home.aircraft_options=app.models
	app.fields=JSON.parse_string(FileAccess.get_file_as_string("res://../data/airfields.json"))
	app.frame={"own":{"id":"F-20","end":0},"slot":0}
	app.mode=app.State.PAUSE
	root.add_child(dsh)
	dsh.boot(app,true)
	dsh.dsh_event.connect(watch)
	for tool in ["inject_fault","set_simulation_rate","aircraft_command"]:
		var entry:Dictionary=dsh.kernel.get_tool(tool)
		entry.handler=accepted
	check(CONFIG.defaults().approval_mode=="auto","fresh default")
	check(CONFIG.sanitize({"approval_mode":"unknown"}).approval_mode=="manual","invalid policy")
	check(CONFIG.sanitize({"confirm_dangerous":true}).approval_mode=="manual","legacy manual")
	check(CONFIG.sanitize({"confirm_dangerous":false}).approval_mode=="auto","legacy direct execution removed")
	var ui:=SETTINGS.new()
	ui.size=Vector2(980.,650.)
	ui.theme=C.theme()
	root.add_child(ui)
	ui.setup(dsh,false,"assistant:approval_mode")
	for mode in ["each","manual","auto"]:
		var button:=ui.find_child("Approval_"+mode,true,false) as Button
		check(is_instance_valid(button),"missing settings choice "+mode)
		if button:
			button.pressed.emit()
			await process_frame
			check(dsh.config.approval_mode==mode and CONFIG.load_config(true).approval_mode==mode,"persist "+mode)
	ui.free()
	var result:=await attempt("manual","none",false)
	check(not result.ok and prompts==1 and calls==0 and saw_review==0,"manual decline")
	result=await attempt("manual","none",true)
	check(result.ok and prompts==2 and calls==1,"manual accept once")
	result=await attempt("each","none",false,"set_simulation_rate",{"rate":1.})
	check(not result.ok and prompts==3 and calls==1,"each low-risk mutation")
	result=await attempt("manual","none",false,"set_simulation_rate",{"rate":1.})
	check(result.ok and prompts==3 and calls==2,"manual routine call")
	var count:=calls
	for mode in ["each","manual","auto"]:
		result=await attempt(mode,"none",false,"get_runways",{})
		check(result.ok and prompts==3 and calls==count,"read without escalation "+mode)
		app.mode=app.State.REPLAY
		result=await attempt(mode,"none",true)
		check(not result.ok and prompts==3 and calls==count,"immutable replay "+mode)
		app.mode=app.State.PAUSE
	for protocol in CONFIG.PROTOCOLS:
		result=await attempt("auto","allow",false,"inject_fault",{"part":"nose"},CONSENT,protocol)
		count+=1
		check(result.ok and result.get("approval","")=="auto" and calls==count and prompts==3,"auto "+protocol)
	var n:=prompts
	for unusual in ["deny","invalid","wrong_nonce","missing_quote","invented_quote","string_bool","extra_command","network_error"]:
		result=await attempt("auto",unusual,false)
		n+=1
		check(not result.ok and prompts==n and calls==count and policy_log[-1]=="fallback",unusual+" fallback")
	result=await attempt("auto","deny",true)
	n+=1
	count+=1
	check(result.ok and prompts==n and calls==count and result.approval=="fallback","manual override")
	var reviews:=saw_review
	for value in ["","[sample.md]\n"+CONSENT]:
		result=await attempt("auto","none",false,"inject_fault",{"part":"nose"},value)
		n+=1
		check(not result.ok and prompts==n and saw_review==reviews,"not authority from an attachment")
	result=await attempt("auto","none",false,"aircraft_command",{"commands":[{"key":"power","value":1.},{"key":"eject","value":1.}]})
	n+=1
	check(not result.ok and prompts==n and saw_review==reviews,"mixed command batch")
	app.mode=app.State.REMOTE
	result=await attempt("auto","none",false)
	n+=1
	check(not result.ok and prompts==n and saw_review==reviews,"local scope")
	app.mode=app.State.PAUSE
	for how in ["cancel_request","scene","setting"]:
		interrupt=how
		result=await attempt("auto","delay",true)
		check(not result.ok and prompts==n and calls==count,"late decision "+how)
		app.mode=app.State.PAUSE
		await create_timer(.12).timeout
	interrupt="cancel_prompt"
	result=await attempt("manual","none",true)
	check(not result.ok and calls==count and not dsh.loop.is_awaiting_approval(),"stop while awaiting")
	interrupt=""
	var mcp:Dictionary=await dsh.commands.dispatch("inject_fault",{"part":"nose"},"mcp")
	check(not mcp.ok and mcp.get("needs_confirmation",false),"MCP does not inherit local approval")
	var bad:=await attempt("auto","none",true,"set_simulation_rate",{"rate":-10.})
	check(not bad.ok and calls==count,"schema before policy")
	app.home.free()
	print("Approval checks=",assertions," prompts=",prompts," effects=",calls," reviews=",saw_review," failures=",failures)
	quit(0 if failures==0 else 2)
