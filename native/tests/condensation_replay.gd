# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Transonic cloud and vapour trails on the application's own replay page:
## slow playing, the frame buttons and a jump along the tape.
var probe:Node
var app:Node

func run(host:Node)->void:
    probe=host
    app=host.app
    await _journey()
    app._quit(0 if app.error_count==0 else 1)

func _trail()->Array:
    var points:=0
    var oldest:float=app.flight.fx.clock
    for key in app.flight.fx.tracks:
        if not key.begins_with("lift"):continue
        for point in app.flight.fx.tracks[key].points:
            points+=1
            oldest=minf(oldest,point[1])
    return [points,snappedf(app.flight.fx.clock-oldest,.01)]

func _cloud()->Array:
    var fx:Node=app.flight.fx
    return [fx.mist.visible,fx.mist_mat.get_shader_parameter("extinction"),fx.mist_mat.get_shader_parameter("evaporation"),
        fx.mist_mat.get_shader_parameter("zone"),fx.mist.global_position-app.flight.ownship.global_position]

func _journey()->void:
    app.home._select_model("F-20")
    app.selection.hour=14.
    app.home._navigate(9)
    var editor=app.home.page.get_node("Sandbox")
    editor._apply(1)
    editor.draft.merge({"testHeight":1200.,"testSpeed":334.,"testSink":0.,"testBank":0.,"testPitch":3.},true)
    editor._build()
    editor.panel.get_node("LaunchTrial").pressed.emit()
    for i in 3600:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await app.get_tree().process_frame
    if not probe.ensure(app.mode==app.State.LOCAL,"trial did not open"):return
    var hz:=int(app.frame.hz)
    for i in 2000:
        if app.frame.tick>=hz*1.6:break
        await app.get_tree().process_frame
    print("CLOUD live ",_cloud()," mach %.3f humidity %.2f"%[app.frame.state.tas/app.frame.state.soundMps,app.frame.state.humidity])
    if not probe.ensure(app.flight.fx.mist.visible,"no cloud in humid transonic flight"):return
    app._toggle_pause()
    app._command("replay")
    if not probe.ensure(app.mode==app.State.REPLAY,"no replay"):return
    var viewer=app.playback
    viewer.playing=false
    viewer.seek(viewer.tape.at_tick(int(hz*.2)))
    viewer.speed=1./8.
    viewer.playing=true
    var until:=Time.get_ticks_msec()+7000
    while Time.get_ticks_msec()<until and viewer.playing:await app.get_tree().process_frame
    viewer.playing=false
    await app.get_tree().process_frame
    var at:int=viewer.cursor
    var played:=[_cloud(),_trail()]
    await probe.grab("cloud-played",4)
    viewer.advance(8)
    for i in 8:viewer.advance(-1)
    if not probe.ensure(viewer.cursor==at,"frame buttons drift"):return
    var back:=[_cloud(),_trail()]
    await probe.grab("cloud-stepped-back",4)
    viewer.seek(0)
    viewer.seek(at)
    var sought:=[_cloud(),_trail()]
    await probe.grab("cloud-sought",4)
    print("CLOUD tick ",viewer.frame.tick,"\n  played  ",played,"\n  back    ",back,"\n  sought  ",sought)
    if not probe.ensure(played[0]==back[0] and played[0]==sought[0],"the cloud depends on the way to the record"):return
    for other in [back,sought]:
        if not probe.ensure(other[1][0]>0 and other[1][1]>.8*played[1][1],"vapour trails lost "+str(other[1])):return
    viewer._pin()
    viewer.advance(6)
    await probe.grab("cloud-fixed-camera",4)
    viewer._pin()
