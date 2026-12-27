# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Passive readout for the vehicle display and result tape. Uses the same
## educational model as the handbook. Controls and tracking are read-only.
const MODEL=preload("res://detector_lab.gd")
var channels:Dictionary={}
var previous:=-1
var current:={}
var last_position:=-1

func reset()->void:
    channels.clear()
    current={}
    previous=-1
    last_position=-1

func sample(frame:Dictionary)->void:
    var now:=int(frame.tick)
    if now<previous:reset()
    if now!=previous:
        var s:Dictionary=frame.state
        var interval:=0. if previous<0 else float(now-previous)/maxf(30.,frame.get("hz",120.))
        var mounts:Array=frame.own.mounts
        var selected:=int(s.get("rack",-1))
        var ambient:=float(s.get("airC",s.get("tempC",22.)))
        previous=now
        for i in mounts.size():
            var row:Array=mounts[i]
            var kind:=int(row[0])
            if int(row[1])>1 or kind not in MODEL.MODELS:
                channels.erase(i)
                continue
            if not channels.has(i) or channels[i].code!=kind:
                var initial:=MODEL.new(kind)
                initial.element=ambient
                initial.housing=ambient
                channels[i]=initial
            var unit:MODEL=channels[i]
            unit.ambient=ambient
            unit.power=i==selected and s.get("powered",false) and s.get("armed",false) and float(row[4])>0.
            unit.source=clampf(float(s.get("quality" if unit.radar() else "signal",0.)),0.,1.)
            unit.illuminated=unit.power and (not unit.radar() or s.get("radar",false))
            unit.advance(interval)
        # Keep a standby instrument visible before selecting a rack.
        if not channels.has(selected):selected=-1 if channels.is_empty() else int(channels.keys()[0])
        current={}
        if selected>=0:
            var unit:MODEL=channels[selected]
            current={"slot":selected,"code":unit.code,"active":unit.running(),
                "temperature":unit.element,"charge":unit.energy/240.,"reading":unit.signal_level,
                "phase":unit.phase,"new_trace":selected!=last_position}
        last_position=selected
    if not current.is_empty():frame.state["storeMeter"]=current

static func channels_at(state:Dictionary)->Vector4:
    var row:Dictionary=state.get("storeMeter",{})
    if row.is_empty():return Vector4(0.,0.,0.,-1.)
    return Vector4(row.temperature,100.*row.charge,100.*row.reading,row.slot)
