# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Carbon's durations and curves. Interface motion only: nothing in here
## touches the aircraft, its instruments or the clock of the simulation.
const FAST:=.07
const QUICK:=.11
const SHORT:=.15
const MEDIUM:=.24
const LONG:=.4
const SLOW:=.7
enum {STANDARD,ENTRANCE,EXIT}
const CURVES:=[[.2,0.,.38,.9],[0.,0.,.38,.9],[.2,0.,1.,.9]]
# Set by checks that compare finished pages.
static var frozen:=false

# Follows the system's setting for reduced motion.
static func still()->bool:
    return frozen or DisplayServer.get_name()=="headless" or DisplayServer.accessibility_should_reduce_animation()==1

static func curve(at:float,kind:=STANDARD)->float:
    if at<=0.:return 0.
    if at>=1.:return 1.
    var c:Array=CURVES[kind]
    var low:=0.
    var high:=1.
    for i in 14:
        var middle:=(low+high)*.5
        if bezier_interpolate(0.,c[0],c[2],1.,middle)<at:low=middle
        else:high=middle
    return bezier_interpolate(0.,c[1],c[3],1.,(low+high)*.5)

# Calls step(0..1) until it has arrived. The owner keeps one motion per
# name, so a new one starts from wherever the last one was interrupted.
static func run(owner:Node,name:StringName,step:Callable,seconds:float,kind:=STANDARD,delay:=0.)->Tween:
    stop(owner,name)
    if still() or not owner.is_inside_tree():
        step.call(1.)
        return null
    var tween:=owner.create_tween()
    owner.set_meta(name,tween)
    if delay>0.:tween.tween_interval(delay)
    tween.tween_method(func(at:float):step.call(curve(at,kind)),0.,1.,seconds)
    return tween

static func stop(owner:Node,name:StringName)->void:
    if not owner.has_meta(name):return
    var old:Tween=owner.get_meta(name)
    if old!=null and old.is_valid():old.kill()
    owner.remove_meta(name)

static func appear(item:CanvasItem,seconds:=QUICK,delay:=0.)->void:
    if still():return
    item.modulate.a=0.
    run(item,&"appear",func(t:float):item.modulate.a=t,seconds,ENTRANCE,delay)
