# SPDX-License-Identifier: GPL-3.0-or-later
extends AudioStreamPlayer

var mixer: RefCounted
var active := false
var cockpit_feedback:=false
var late_blocks := 0
var delivered := 0
var peak := 0.
var gain := -2.5

func open(data_root: String) -> bool:
    mixer = ClassDB.instantiate("FlightSound")
    if mixer == null or not mixer.open(data_root):
        return false
    stream = mixer
    max_polyphony = 1
    volume_db = gain
    return true

func reset() -> void:
    if is_playing():
        stop()
    active = false
    if mixer != null:
        mixer.clear()

func set_level(value: float) -> void:
    gain = linear_to_db(maxf(value, 0.00001))
    volume_db = gain

func submit(packet: String, offset: Vector3, right: Vector3, velocity: Vector3, inside: bool) -> void:
    if mixer == null or stream == null:
        return
    if not mixer.submit(packet, offset, right, velocity, inside, cockpit_feedback):
        return
    if not active:
        active = true
        play()
    var status:Dictionary = mixer.metrics()
    delivered = int(status.get("samples",0))
    late_blocks = int(status.get("late",0))
    peak = maxf(peak,float(status.get("peak",0.)))
