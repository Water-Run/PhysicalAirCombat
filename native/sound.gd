# SPDX-License-Identifier: GPL-3.0-or-later
extends AudioStreamPlayer

var mixer: RefCounted
var active := false
var cockpit_feedback:=false
var late_blocks := 0
var delivered := 0
var peak := 0.
var gain := -2.5

# This player's source runs at 48 kHz of simulated time. Godot resamples
# only this stream, including its filters, bursts and spatial delays. Menu
# cues stay on their own players and never inherit a flight rate.
var requested_rate:=1.
var measured_rate:=1.
var solved_seconds:=0.
var wall_seconds:=0.

func prime_clock(rate:float)->void:
    requested_rate=clampf(rate,1./256.,4.)
    measured_rate=requested_rate
    solved_seconds=0.
    wall_seconds=0.
    pitch_scale=requested_rate

func advance_clock(solved:float,wall:float,selected:float,hz:float)->void:
    if wall<=0. or stream_paused:return
    selected=clampf(selected,1./256.,4.)
    if selected!=requested_rate:
        requested_rate=selected
        measured_rate=selected
        solved_seconds=0.
        wall_seconds=0.
    # Include display frames that solved zero steps. At 1/32 speed a
    # single physics tick can span several frames. A one-tick residual
    # belongs to the time accumulator, not to rotor speed modulation.
    solved_seconds+=maxf(0.,solved)
    wall_seconds+=wall
    var window:=clampf(4./(maxf(1.,hz)*requested_rate),.16,.54)
    if wall_seconds>=window:
        var error:=solved_seconds-wall_seconds*requested_rate
        var rounded:=absf(error)<=1.001/maxf(1.,hz)
        measured_rate=requested_rate if rounded else clampf(solved_seconds/wall_seconds,1./256.,4.)
        solved_seconds=0.
        wall_seconds=0.
    # Slew in pitch space without stopping the stream, losing a pending
    # pressure wave, or restarting the combustion noise at a loop boundary.
    var ratio:=log(measured_rate/maxf(.0001,pitch_scale))
    if absf(ratio)<.001:
        if pitch_scale!=measured_rate:pitch_scale=measured_rate
    else:pitch_scale=exp(log(pitch_scale)+ratio*(1.-exp(-wall/.025)))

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
    prime_clock(1.)
    if mixer != null:
        mixer.clear()

func set_level(value: float) -> void:
    gain = linear_to_db(maxf(value, 0.00001))
    volume_db = gain

func submit(packet: String, offset: Vector3, right: Vector3, velocity: Vector3, inside: bool, rain_mm_h:float=-1., surface_m:float=-1.) -> void:
    if mixer == null or stream == null:
        return
    if not mixer.submit(packet, offset, right, velocity, inside, cockpit_feedback, rain_mm_h, surface_m):
        return
    if not active:
        active = true
        play()
    var status:Dictionary = mixer.metrics()
    delivered = int(status.get("samples",0))
    late_blocks = int(status.get("late",0))
    peak = maxf(peak,float(status.get("peak",0.)))
