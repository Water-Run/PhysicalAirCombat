# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Native engine states and the renderers consume the same records as replay.
const FX=preload("res://effects.gd")
const RIG=preload("res://rig.gd")
var bad:=0

func check(ok:bool,message:String)->void:
	if not ok:
		bad+=1
		push_error(message)

func _initialize()->void:
	call_deferred("run")

func run()->void:
	# Measured at 480 Hz on the brakes, then dry power and reheat.
	var idle:=[.379,.941,0.,.586,0,312.7,1.,1896.2]
	var dry:=[.969,.048,0.,.979,0,3528.,1.,44793.6]
	var wet:=[1.,1.,1.,1.,0,12600.8,1.,80438.4]
	check(FX.soot_strength(idle,0.)<.008,"stationary low-power streak")
	check(FX.soot_strength(dry,145.)>.1,"missing dry-power plume")
	check(FX.soot_strength(dry,145.)<.24,"too much dry-power soot")
	check(FX.soot_strength(dry,145.,false)<FX.soot_strength(dry,145.),"identical core emissions")
	check(FX.soot_visibility(.035,134.,280.)==0.,"dense soot at the nozzle")
	var cold_gas:=dry+[0.,0.,0.,25.]
	check(FX.soot_strength(cold_gas,145.)==0.,"cold exhaust emitted soot")
	check(FX.soot_strength(dry,145.)>FX.soot_strength(dry,281.),"no dilution")
	check(FX.soot_strength(wet,55.)==0.,"afterburner soot")
	var windmill:=dry.duplicate()
	windmill[5]=0.
	check(FX.soot_strength(windmill,255.)==0.,"unfuelled engine")
	check(FX.soot_visibility(.01,100.,128.)==0. and FX.soot_visibility(.25,100.,128.)>.5,"mixing lag")

	var fx:=FX.new()
	var trail:="soot0-0"
	for j in 2:
		fx.clock=.04*j
		fx._sample(trail,[26.,119.,0.],.5,.25,Color.GRAY,3.5,.018,Vector3.BACK*128.,10.)
	fx.tracks[trail].stopped=true
	fx.clock=.2
	fx._sample(trail,[26.,119.,18.],.5,.25,Color.GRAY,3.5,.018,Vector3.BACK*128.,10.)
	check(fx.tracks.size()==2 and fx.tracks[trail].points.size()==1,"joined separated emissions")
	# This unit fixture does not open the render scene.
	for item in [fx.strip_node,fx.hazard,fx.fragments_batch,fx.mist,fx.pressure_sheet]:
		if not item.get_parent():item.free()
	fx.free()

	var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
	if sim==null or not sim.open(ProjectSettings.globalize_path("res://../data")):quit(3);return
	for model in ["J-7G","MiG-29A"]:
		var jet:=RIG.new()
		root.add_child(jet)
		if not jet.open(model,false):quit(3);return
		check(not jet.nozzles.is_empty(),model+" no inspected hot surface")
		for item in jet.nozzles:
			var mat:ShaderMaterial=item.node.get_surface_override_material(0)
			var emission:Vector3=mat.get_shader_parameter("lamp")
			check(emission.is_zero_approx(),model+" permanent blue light")
		var cfg:={"aircraft":model,"scenario":1,"runway":1,"weather":0,"loadout":3,"fuel":.75,"physicsHz":480}
		var initial:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":cfg})))
		check(initial.get("ok",false),model+" cold")
		jet.pose(initial.own,initial.state.time,initial.state)
		for outlet in jet.emitters:
			check(outlet.frame.global_basis.z.is_normalized(),model+" outlet axis")
			check(not outlet.node.visible and outlet.lamp.light_energy==0.,model+" cold reheat")
		jet.free()
	sim.close()
	print("Exhaust and smoke checks: ",bad," errors")
	quit(1 if bad else 0)
