# SPDX-License-Identifier: GPL-3.0-or-later
# Run by tests/test_native_room.py against a private ephemeral training room.
extends SceneTree
const CONNECTION=preload("res://room.gd")
var link:=CONNECTION.new()
var count:=0
var accepted:=false
var start_tick:=-1
var peer_seen:=false
var role_changed:=false

func _initialize()->void:
    root.add_child(link)
    link.received.connect(observe)
    link.lost.connect(fail)
    link.warning.connect(fail)
    var port:=OS.get_environment("AC_TEST_PORT")
    var value:=OS.get_environment("AC_TEST_KEY")
    if value.is_empty() or not port.is_valid_int():
        fail("Test context required")
        return
    var code:=link.enter("ws://127.0.0.1:"+port,value,"pilot",0,"Native test pilot")
    if code!=OK:
        fail("Local join failed")
        return
    create_timer(16.).timeout.connect(fail.bind("Room test timeout"))

func fail(why:String)->void:
    printerr(why)
    link.exit_room()
    quit(1)

func observe(s:Dictionary,_wire:String)->void:
    if int(s.slot)!=0 or not s.has("state"):
        fail("Invalid observation")
        return
    if start_tick<0:start_tick=int(s.tick)
    count+=1
    if s.controlled:
        link.transmit({"roll":.31,"throttle":.66,"pitch":.044,"trigger":false},[["mode",3]],int(s.tick))
        if s.ack>0 and s.state.mode==3 and s.state.axes[0]>.239:accepted=true
        for other in s.peers:
            if other.has("state"):
                fail("Private peer instruments in pilot data")
                return
            if other.slot==1:peer_seen=true
    elif s.role=="watch":
        role_changed=true
    if accepted and role_changed and peer_seen and int(s.tick)>start_tick+14:
        print("Native room OK   snapshots ",count,"   received input ack ",link.acknowledged,"   pilot yielded to director")
        link.exit_room()
        quit()
