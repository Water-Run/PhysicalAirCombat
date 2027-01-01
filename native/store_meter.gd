# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Read the native state once. A paused, rewound or remote frame must
## not make the user interface spend more energy or warm a parked sensor.
var previous:=-1
var current:Dictionary={}

func reset()->void:
    previous=-1
    current={}

func sample(frame:Dictionary)->void:
    previous=int(frame.tick)
    current=frame.state.get("storeMeter",{})

static func channels_at(state:Dictionary)->Vector4:
    var row:Dictionary=state.get("storeMeter",{})
    if row.is_empty():return Vector4(0.,0.,0.,-1.)
    return Vector4(row.temperature,100.*row.charge,100.*row.reading,row.slot)
