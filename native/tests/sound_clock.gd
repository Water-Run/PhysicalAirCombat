# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise the actual resampler on a dummy device, not a stopwatch around
## the simulation. The engine's high spool is adjusted to yield 1600 Hz.
const PLAYER=preload("res://sound.gd")
var active:=PLAYER.new()
var tap:=AudioEffectCapture.new()
var failed:=false

func _initialize()->void:
    if DisplayServer.get_name()!="headless" or OS.get_environment("PAC_SOUND_TEST")!="isolated":
        quit(2)
        return
    call_deferred("run")

func check(ok:bool,message:String)->void:
    if ok:return
    push_error(message)
    failed=true

func packet()->String:
    const C:=340.
    const DIA:=13.*.92*C*.8*1.61/(PI*1600.)
    return JSON.stringify({"tick":1,"hz":480,
        "own":{"id":"F-20","slot":0,"position":[25.,119.,900.],"angles":[0.,0.,0.],
        "velocity":[0.,0.,0.],"motors":[[.43,.5,0.,.8,3,0.,1.,0.,0.,0.,0.,422.,DIA,false]]},
        "state":{"staticPa":101325.,"airC":15.,"soundMps":C,"humidity":.5,"agl":900.,"qbar":0.}},
        "",false,true)

func power(samples:PackedVector2Array,hz:float)->float:
    var w:=TAU*hz/AudioServer.get_mix_rate()
    var a:=2.*cos(w)
    var prev:=0.
    var prior:=0.
    for s in samples:
        var y:=s.x+s.y+a*prev-prior
        prior=prev
        prev=y
    return (prev*prev+prior*prior-a*prev*prior)/maxf(1.,samples.size()*samples.size())

func sample(rate:float,reference_hz:float=1600.)->void:
    await create_timer(.18).timeout
    tap.clear_buffer()
    var mark:=int(active.mixer.metrics().samples)
    await create_timer(.84).timeout
    var sound:=tap.get_buffer(tap.get_frames_available())
    if sound.size()<10000:
        check(false,"dummy driver produced no samples")
        return
    var used:=int(active.mixer.metrics().samples)-mark
    var ratio:=used*AudioServer.get_mix_rate()/(48000.*sound.size())
    var frequency:=reference_hz*rate
    var centre:=power(sound,frequency)
    var floor_:=maxf(power(sound,frequency-9.),power(sound,frequency+9.))
    print("rate ",rate," actual ",ratio," Hz ",frequency," peak ",centre," adjacent ",floor_," frames ",sound.size())
    check(absf(ratio-rate)<maxf(.018,.08*rate),"incorrect source clock")
    check(centre>.0000001 and centre>5.*floor_,"wrong engine frequency")
    if reference_hz==1920.:
        var orders:=0.
        var gaps:=0.
        for n in range(8,24):
            orders+=power(sound,80.*rate*n)
            gaps+=power(sound,80.*rate*(n+.5))
        print("inlet spacing ",80.*rate," Hz power/gaps ",orders/maxf(1.e-14,gaps))
        check(orders>4.*gaps,"shock orders did not follow blade speed")
    if "--record" in OS.get_cmdline_user_args():
        var path:=ProjectSettings.globalize_path("res://../local/clock/")
        DirAccess.make_dir_recursive_absolute(path)
        var f:=FileAccess.open(path+"rotor-%d-%d.f32"%[roundi(reference_hz),roundi(10000.*rate)],FileAccess.WRITE)
        f.store_float(AudioServer.get_mix_rate())
        f.store_buffer(sound.to_byte_array())
        f.close()

func settle(solved:float,selected:float)->void:
    var residual:=0.
    for n in 110:
        residual+=solved*480./90.
        var steps:=floori(residual+.000001)
        residual-=steps
        active.advance_clock(steps/480.,1./90.,selected,480.)
    check(absf(active.pitch_scale-solved)<.001,"actual rate estimate "+str(active.pitch_scale))

# Time to 50% of the first 120 ms of source energy. Align to first
# arrival so device buffering and silence before the burst cancel.
func impulse(kind:String,rate:float)->float:
    active.reset()
    active.prime_clock(rate)
    var p:Dictionary=JSON.parse_string(packet())
    p.own.motors=[]
    p.own.end=0
    # Keep the new playback running while the driver flushes the previous
    # rotor's final fade. A stopped bus can retain that block until the next
    # play(), even after clearing the capture ring on the main thread.
    p.tick=0
    active.submit(JSON.stringify(p,"",false,true),Vector3.ZERO,Vector3.RIGHT,Vector3.ZERO,false)
    await create_timer(.28).timeout
    tap.clear_buffer()
    await create_timer(.12).timeout
    var quiet:=tap.get_buffer(tap.get_frames_available())
    check(quiet.size()>0,"no silence before "+kind)
    for frame in quiet:
        if frame.length_squared()>=.00000001:
            check(false,"previous voice overlapped "+kind)
            break
    p.tick=1
    p.events=[{"key":kind,"position":p.own.position,"actor":0,"part":5,"seq":1,
        "fraction":0.,"tick":1,"workJ":600000.,"value":1.,"sourceJ":2600000.}]
    active.submit(JSON.stringify(p,"",false,true),Vector3.ZERO,Vector3.RIGHT,Vector3.ZERO,false)
    await create_timer(.12/rate+.26).timeout
    var audio:=tap.get_buffer(tap.get_frames_available())
    if "--record" in OS.get_cmdline_user_args():
        var path:=ProjectSettings.globalize_path("res://../local/clock/")
        DirAccess.make_dir_recursive_absolute(path)
        var file:=FileAccess.open(path+kind+"-%d.f32"%roundi(10000.*rate),FileAccess.WRITE)
        file.store_float(AudioServer.get_mix_rate())
        file.store_buffer(audio.to_byte_array())
        file.close()
    var first:=0
    var size:=roundi(AudioServer.get_mix_rate()*.12/rate)
    while first<audio.size() and audio[first].length_squared()<.00000001:first+=1
    if first+size>audio.size():
        check(false,"missing "+kind)
        return 0.
    var total:=0.
    for k in size:total+=audio[first+k].length_squared()
    var acc:=0.
    for k in size:
        acc+=audio[first+k].length_squared()
        if acc>=total*.5:return k/AudioServer.get_mix_rate()
    return 0.

func run()->void:
    var index:=AudioServer.bus_count
    AudioServer.add_bus(index)
    AudioServer.set_bus_name(index,"Local capture")
    tap.buffer_length=3.
    AudioServer.add_bus_effect(index,tap)
    AudioServer.set_bus_mute(index,true)
    root.add_child(active)
    active.bus="Local capture"
    if not active.open(ProjectSettings.globalize_path("res://../data")):
        quit(2)
        return
    active.submit(packet(),Vector3.ZERO,Vector3.RIGHT,Vector3.ZERO,true)
    await sample(1.)
    settle(.125,.125)
    await sample(.125)
    active.stream_paused=true
    await create_timer(.15).timeout
    var time:=int(active.mixer.metrics().samples)
    await create_timer(.2).timeout
    check(int(active.mixer.metrics().samples)==time,"pause consumed samples")
    active.stream_paused=false
    await sample(.125)
    settle(1.,1.)
    await sample(1.)
    settle(.5,1.) # CPU-bound at half the selected rate
    await sample(.5)
    settle(1./32.,1./32.)
    await sample(1./32.)
    active.reset()
    check(active.pitch_scale==1. and not active.active,"rate leaked across reset")
    active.prime_clock(.25)
    active.submit(packet(),Vector3.ZERO,Vector3.RIGHT,Vector3.ZERO,true)
    await sample(.25)
    # 80 revolutions/s through 24 fan blades. Compare the actual
    # captured blade-passage signal and not just a rate property.
    active.reset()
    var fan:Dictionary=JSON.parse_string(packet())
    fan.own.id="B737-800"
    fan.own.motors=[[80./86.25,.4,0.,.937,3,2900.,1.,88000.,0.,0.,0.,721.,2.2,false]]
    active.submit(JSON.stringify(fan,"",false,true),Vector3(0.,.73,-14.5),Vector3.RIGHT,Vector3.ZERO,true)
    await sample(1.,1920.)
    settle(.125,.125)
    await sample(.125,1920.)
    settle(1.,1.)
    await sample(1.,1920.)
    for key in ["impact","fuel_flash"]:
        var full:=await impulse(key,1.)
        var slow:=await impulse(key,.125)
        print("burst ",key," median time ",full," -> ",slow," ratio ",slow/maxf(.00001,full))
        check(full>0. and absf(slow/maxf(.00001,full)-8.)<.45,key+" has wrong time scale")
    active.reset()
    active.stream=null
    active.mixer=null
    active.free()
    AudioServer.remove_bus(index)
    await create_timer(.22).timeout
    quit(1 if failed else 0)
