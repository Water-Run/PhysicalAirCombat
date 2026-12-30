# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## CPU timings for binding and updating the production rig. Report the
## first switch separately, then the median/P95 over identical frames.
## This test does not measure GPU latency or whole-game frame rate.
const RIG=preload("res://rig.gd")
var api:RefCounted
var data:=ProjectSettings.globalize_path("res://../data")

func _initialize()->void:
    api=ClassDB.instantiate("FlightRuntime")
    if api==null or not api.open(data):quit(2);return
    call_deferred("run")

func summary(samples:Array)->Array:
    samples.sort()
    return [samples[samples.size()/2],samples[floori(.95*(samples.size()-1))]]

func run()->void:
    var types:=OS.get_cmdline_user_args()
    if types.is_empty():types=PackedStringArray(["F-CK-1A","MiG-29A","J-7G","A340-313"])
    for id in types:
        var frames:=[]
        var fields:=[]
        var rig:=RIG.new()
        root.add_child(rig)
        var mark:=Time.get_ticks_usec()
        if not rig.open(id,false):quit(3);return
        var created:=Time.get_ticks_usec()-mark
        for k in 16:
            var msg:={"op":"stand","steps":24,"axes":{"pitch":.26*sin(.43*k),"roll":-.38*cos(.33*k)}}
            if k==0:msg.config={"aircraft":id,"loadout":0,"fuel":.75,"weather":0,"seed":8}
            if k==1:msg.buttons=[["gear",1.]]
            var reply:Dictionary=JSON.parse_string(api.exchange(JSON.stringify(msg)))
            if not reply.get("ok",false):quit(4);return
            frames.append(reply)
            fields.append(api.skin_field(0))
        var poses:=[]
        var clear:=[]
        var switches:=[]
        var cold:=0
        for k in 144:
            var j:=k%frames.size()
            var packet:Dictionary=frames[j]
            mark=Time.get_ticks_usec()
            rig.load_field(fields[j])
            rig.pose(packet.own,packet.state.time,packet.state)
            if k>=16:poses.append(Time.get_ticks_usec()-mark)
            if k%4==1:
                mark=Time.get_ticks_usec()
                rig.restore_structure()
                if k>=16:clear.append(Time.get_ticks_usec()-mark)
            if k%8==0:
                mark=Time.get_ticks_usec()
                rig.inspect(5)
                rig.inspect(0)
                if k==0:cold=Time.get_ticks_usec()-mark
                if k>=16:switches.append(Time.get_ticks_usec()-mark)
            if j==frames.size()-1:await process_frame
        print(JSON.stringify({"id":id,"units":"us","stat":["p50","p95"],"load":created,
            "first_pair":cold,"pair":summary(switches),"pose":summary(poses),"restore":summary(clear),
            "materials":rig.materials.size(),"actuators":rig.actuators.size()}))
        rig.free()
        await process_frame
    api.close()
    quit(0)
