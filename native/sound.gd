# SPDX-License-Identifier: GPL-3.0-or-later
extends AudioStreamPlayer

var mixer: RefCounted
var output: AudioStreamGeneratorPlayback
var active := false
var underruns := 0
var elapsed := 0.0
var gain := -2.5

func open(data_root: String) -> bool:
    mixer = ClassDB.instantiate("FlightSound")
    if mixer == null or not mixer.open(data_root):
        return false
    var generator := AudioStreamGenerator.new()
    generator.mix_rate = 48000.0
    generator.buffer_length = 0.115 if OS.has_feature("mobile") else 0.078
    stream = generator
    volume_db = gain
    return true

func reset() -> void:
    if is_playing():
        stop()
    output = null
    active = false
    elapsed = 0.0
    if mixer != null:
        mixer.clear()

func set_level(value: float) -> void:
    gain = linear_to_db(maxf(value, 0.00001))
    volume_db = gain

func submit(packet: String, offset: Vector3, right: Vector3, velocity: Vector3, inside: bool) -> void:
    if mixer == null or stream == null:
        return
    if not mixer.submit(packet, offset, right, velocity, inside):
        return
    if not active:
        active = true
        play()
        output = get_stream_playback() as AudioStreamGeneratorPlayback
    _pump()

func _pump() -> void:
    if output == null or stream_paused:
        return
    var n := mini(16384, output.get_frames_available())
    if n >= 192:
        output.push_buffer(mixer.mix(n))
    underruns = output.get_skips()

func _process(delta: float) -> void:
    if active:
        elapsed += delta
        _pump()
