# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/trident_motion.gd"
## Shared three-engine test sequence, distinct geometry and truck travel.

func airliner_id()->String:
    return "Tu-154"

func elevator_length()->float:
    return 7.293509

func sample(packet:Dictionary,phase:="travel")->void:
    super.sample(packet,phase)
    var detected:=0
    for item in stage.rig.actuators:
        if item.label!="bogie hinge":continue
        var leg:int=item.part-13
        var row:Array=packet.own.mechanism[leg]
        check(leg in [1,2] and row.size()==8,"no longitudinal bogie channel")
        check(absf(item.node.rotation.x-float(row[7]))<.0001,"wrong bogie rotation")
        var total:float=float(row[0])+float(row[7])
        if packet.own.legs[leg]<=.001:check(absf(total+PI)<.001,"main row did not turn over")
        if packet.own.legs[leg]>=.999:check(absf(total)<.001,"axes are not level")
        var wheels:=[]
        for child in item.node.get_children():
            if child.get_meta("label","")=="wheel":wheels.append(child.global_position)
        check(wheels.size()==3,"missing intermediate axle")
        check(wheels[0].lerp(wheels[2],.5).distance_to(wheels[1])<.0001,"bogie no longer rigid")
        detected+=1
    check(detected==2,"only one main axle carrier")
