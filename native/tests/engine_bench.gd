# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The engine audition inside the running application, at the pace of the
## screen and the audio callback.
const LABELS=preload("res://designations.gd")
var probe:Node
var app:Node

func run(host:Node)->void:
    probe=host
    app=host.app
    await _journey()
    app._quit(0 if app.error_count==0 else 1)

func _wait(seconds:float)->void:
    var from:=Time.get_ticks_msec()
    while Time.get_ticks_msec()-from<seconds*1000.:await app.get_tree().process_frame

func _open(id:String)->Control:
    app.home._pick_entry("wiki/engine-"+id)
    await _wait(.3)
    var page:Control=app.home.reader.get_node("WikiPage")
    page.audition.pressed.emit()
    if not probe.ensure(not page.bench.playing,"audition started before Play"):return page
    page.bench.quick_play.pressed.emit()
    await _wait(.2)
    return page

func _journey()->void:
    var plan:Dictionary=app.selection.duplicate(true)
    app.home._navigate(4)
    await _wait(.2)
    var page:Control=await _open("RD-33")
    var bench:Control=page.bench
    if not probe.ensure(is_instance_valid(bench) and bench.playing,"audition did not open"):return
    var start:=Time.get_ticks_msec()
    var tick:int=bench.reply.tick
    var heard:int=bench.player.delivered
    await _wait(3.)
    var wall:=float(Time.get_ticks_msec()-start)*.001
    var solved:=float(int(bench.reply.tick)-tick)/float(bench.reply.hz)
    # The dummy driver sleeps between blocks, so its pace is only a floor.
    if not probe.ensure(absf(solved-wall)<.25 and bench.player.delivered-heard>24000 and bench.player.late_blocks==0,
        "clock %.2f s in %.2f s, samples %d, late %d"%[solved,wall,bench.player.delivered-heard,bench.player.late_blocks]):return
    var samples:int=bench.player.delivered-heard
    var before:Array=bench.reply.own.motors[0]
    await probe.grab("audition-start",3)
    bench.dials.speed.slider.value=bench.dials.speed.slider.max_value
    await _wait(.25)
    var rising:Array=bench.reply.own.motors[0]
    if not probe.ensure(rising[3]>before[3] and rising[3]<1.,"the rotor has no inertia "+str([before,rising,bench.playing])):return
    for i in 14:bench._advance(1.)
    bench.dials.reheat.slider.value=100.
    await _wait(2.)
    var full:Array=bench.reply.own.motors[0]
    if not probe.ensure(full[2]>.99 and full[7]>75000.,"reheat "+str(full)):return
    await probe.grab("audition-reheat",3)
    bench.dials.altitude.slider.value=9000.
    bench.dials.warm.slider.value=-15.
    bench.dials.mach.slider.value=.85
    bench.dials.recovery.slider.value=88.
    bench.dials.azimuth.slider.value=150.
    bench.dials.range.slider.value=80.
    await _wait(1.)
    await probe.grab("audition-altitude",3)
    print("Audition  solved %.2f s in %.2f s  samples %d  late blocks %d  peak %.3f  start %s  full %s"%[solved,wall,samples,bench.player.late_blocks,bench.player.peak,str(before),str(full)])
    bench.close()
    page=await _open("NK12MA")
    if not probe.ensure(is_instance_valid(page.bench) and page.bench.dials.has("altitude") and not page.bench.dials.has("recovery"),"propeller bench"):return
    await _wait(1.)
    await probe.grab("audition-propeller",3)
    app.home._pick_entry("wiki/engine-RD-33")
    await _wait(.2)
    if not probe.ensure(app.get_tree().get_first_node_in_group("engine_audition")==null,"sound after leaving"):return
    for lang in ["ru","de"]:
        app.preferences.language=lang
        LABELS.configure(app.preferences)
        app.home.redraw_page()
        page=await _open("RD-33")
        await probe.grab("audition-"+lang,4)
        page.bench.close()
    if not probe.ensure(plan==app.selection,"audition changed the sortie"):return
    print("ENGINE AUDITION COMPLETE")
