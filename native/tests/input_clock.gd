# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Compare a live batch, a size-limited recording, its seeks and its rerun.
const MAIN=preload("res://main.gd")
const TAPE=preload("res://flight_tape.gd")
const HZ=540
const STEPS=8
const CFG={"aircraft":"F-15C","weather":0,"sandbox":1,"testSpeed":190.,
    "testHeight":1800.,"testPitch":1.,"physicsHz":HZ,"loadout":0,"assist":false}
const PREVIOUS={"roll":-.27,"pitch":.4,"yaw":-.2,"throttle":.56,"brake":.1,
    "brake_left":.4,"brake_right":.0,"split":-.1}
const CURRENT={"roll":.5,"pitch":-.1,"yaw":.3,"throttle":.85,"brake":.3,
    "brake_left":.1,"brake_right":.4,"split":.25}
const CHANGES=[["gear",1.,1.75],["flaps",.5,2.25],["jettison",1.,3.5],["airbrake",1.,6.]]

func stage(driver:Node)->void:
    for change in CHANGES:
        driver.order(change[0],change[1])
        var start:=int(driver.requests.back()[2])-roundi(change[2]*1000.)
        driver.stamp_buttons(0.,STEPS,start,start+STEPS*1000)

func review(f:Dictionary)->Array:
    return [f.tick,f.state.axes,f.state.gearDown,f.own.surfaces,f.own.velocity,f.own.angles,
        f.state.mass,f.state.supplySamples,f.own.mounts,f.debris]

func verify(game:Node)->bool:
    var sim:RefCounted=game.runtime
    var driver:Node=game.driver
    # Slow motion may accumulate several draw frames before one tick.
    driver.order("gear",1.)
    var tap:=int(driver.requests.back()[2])
    driver.stamp_buttons(0.,.25,tap-500,tap+500)
    driver.stamp_buttons(.25,1.25,tap+500,tap+1500)
    if driver.drain(0)!=[["gear",1.,.125]]:return false
    driver.order("flaps",.5)
    if driver.drain()!=[["flaps",.5]]:return false
    stage(driver)
    var actions:Array=driver.drain(0,STEPS)
    var begin:={"op":"start","config":CFG}
    sim.exchange(JSON.stringify(begin))
    var single:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"frame",
        "steps":STEPS,"axes":CURRENT,"prevAxes":PREVIOUS,"buttons":actions},"",false,true)))
    if not single.get("ok",false):return false
    var tape=game.tape
    if not tape.begin(CFG,"clock-check",false,"user://clock-validation","",HZ):return false
    var text:String=sim.exchange(JSON.stringify(begin))
    game.frame=JSON.parse_string(text)
    tape.capture(game.frame,text,sim,begin)
    game.last_axes=PREVIOUS
    stage(driver)
    var first:int=game._record_steps(STEPS,CURRENT,[],Time.get_ticks_usec(),0)
    if first!=1 or game.recorded_axes_queue.size()!=STEPS-1:return false
    var events:Array=game.frame.events.duplicate()
    var rest:int=game._record_steps(STEPS-1,CURRENT,[],Time.get_ticks_usec(),100000000)
    if rest!=STEPS-1 or not game.recorded_axes_queue.is_empty():return false
    events.append_array(game.frame.events)
    if events!=single.events or review(game.frame)!=review(single):
        push_error("a recording boundary changed the trajectory or the control times")
        return false
    tape.finish()
    if not tape.error.is_empty() or not tape.load_index(tape.path) or tape.index.size()!=STEPS+1:return false
    for i in [STEPS,3,0,4,1,STEPS]:
        var saved:Dictionary=tape.result(i)
        if saved.is_empty() or int(saved.frame.tick)!=i:return false
        if i==STEPS and review(saved.frame)!=review(single):return false
    sim.exchange(JSON.stringify({"op":"start","config":tape.rerun_config()}))
    for i in range(1,STEPS+1):
        var row:Dictionary=tape.result(i)
        if row.input.get("axisTicks",[])!=[i-1,STEPS]:return false
        var fresh:=TAPE.rerun_step(sim,row)
        if not fresh.get("ok",false) or review(fresh)!=review(row.frame) or fresh.events!=row.frame.events:
            push_error("input replay mismatch at %d"%i)
            return false
    return true

func adopt_children(node:Node)->void:
    # The disconnected test scene never calls _ready to parent its
    # controls. Give every owned child a lifetime before using the recorder.
    for prop in node.get_property_list():
        if not (int(prop.usage)&PROPERTY_USAGE_SCRIPT_VARIABLE):continue
        var item:Variant=node.get(prop.name)
        if item is Node and item!=node and not item.get_parent() and not item.is_ancestor_of(node):
            node.add_child(item)
            adopt_children(item)

func _initialize()->void:
    var game:=MAIN.new()
    game.runtime=ClassDB.instantiate("FlightRuntime")
    adopt_children(game)
    var ok:=game.runtime!=null and bool(game.runtime.open(ProjectSettings.globalize_path("res://../data")))
    if ok:ok=verify(game)
    game.tape.finish()
    if game.runtime!=null:game.runtime.close()
    game.free()
    if not ok:push_error("input clock mismatch")
    else:print("Input clock matched live, delayed recording, seeks and 8 replay ticks")
    quit(0 if ok else 1)
