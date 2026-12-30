# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## The visual occupancy is a repeatable local-time fit. The ephemeris
## continues to set the daylight multiplier independently of this fit.
const SKY=preload("res://atmosphere.gd")

func _initialize()->void:
    var failures:=0
    var previous:=SKY.occupancy(0.)
    var largest_jump:=0.
    for minute in range(1441):
        var hour:=minute/60.
        var value:=SKY.occupancy(hour)
        if value!=SKY.occupancy(hour) or value.distance_to(SKY.occupancy(hour+24.))>.00001:
            failures+=1
        if value.min_axis_index()<0 or value[value.min_axis_index()]<=0. or value[value.max_axis_index()]>1.02:
            failures+=1
        largest_jump=maxf(largest_jump,previous.distance_to(value))
        previous=value
    if largest_jump>.01:failures+=1
    if SKY.occupancy(19.).x<=SKY.occupancy(3.).x:failures+=1
    if SKY.occupancy(14.).y<=SKY.occupancy(20.).y:failures+=1
    if SKY.occupancy(3.).z<=SKY.occupancy(3.).y:failures+=1
    print("Daily window model: max one-minute change ",largest_jump," failures ",failures)
    quit(0 if failures==0 else 1)
