# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/firebird_tape.gd"
## The round standby instrument and the PFD must be independently
## addressable in the cockpit, in a recording and after a reverse seek.
const SUBJECT:="B737-800"
const MAIN:=Vector2i(223,220)
const BACKUP:=Vector2i(768,1268)
var display_frame:={}

func exercise()->void:
    preload("res://tests/every_seat.gd").unlock()
    if not require(rig.open(SUBJECT,true),"missing cockpit"):return
    var deck=rig.flight_deck
    var regions:=[]
    for screen in deck.displays:regions.append(screen.get_shader_parameter("screen_rect"))
    if not require(regions.count(deck.NG_REGIONS.primary)==2 and regions.count(deck.NG_REGIONS.tape)==1,
            "expected two primary and one separate standby aperture"):return
    var cfg:={"aircraft":SUBJECT,"scenario":0,"sandbox":1,"testHeight":7000.,
        "testPitch":2.,"testPower":.71,"testSpeed":215.,"assist":false,"assistLevel":0,
        "weather":0,"loadout":3,"physicsHz":540,"seed":19173}
    if not require(tape.begin(cfg,"offline-check",false,"user://gyro-validation","",540),tape.error):return
    var readings:=[]
    for k in 10:
        if k==1:
            var event:={"op":"fault","part":5,"severity":2.}
            var failure:=request(event)
            tape.accepted_input(event,int(failure.tick))
        var msg:Dictionary={"op":"start","config":cfg} if k==0 else {"op":"frame","steps":90}
        var packet:String=sim.exchange(JSON.stringify(msg,"",false,true))
        var f:Dictionary=JSON.parse_string(packet)
        if not require(f.get("ok",false),str(f.get("error","frame"))):return
        tape.capture(f,packet,sim,msg)
        var state:Dictionary=f.state
        if not require(state.powered and state.gyroReady and state.standbyGyro.valid,
                "no live attitude solution"):return
        readings.append([state.indicated,state.standbyGyro])
    if not require(absf(readings.back()[0].roll)>12. and absf(readings.back()[1].roll)>12.,
            "wing loss left a frozen horizon"):return
    tape.finish()
    if not require(tape.error.is_empty() and tape.load_index(tape.path),"cannot read tape"):return
    for k in [9,2,6,0,7,4,8,5,1,3]:
        var frame:Dictionary=tape.result(k).frame
        deck.pose(frame.state,frame.own)
        var display=deck.instrument
        if not require(display.s.roll==readings[k][0].roll and display.s.pitch==readings[k][0].pitch and
                display.standby_reading()==readings[k][1],"seek changed horizon data"):return
    request({"op":"start","config":tape.rerun_config()})
    for k in range(1,10):
        var rerun:=TAPE.rerun_step(sim,tape.result(k))
        if not require(rerun.get("ok",false) and [rerun.state.indicated,rerun.state.standbyGyro]==readings[k],
                "attitude rerun diverged"):return
    var legacy:Dictionary=tape.result(9).frame
    legacy.state.erase("standbyGyro")
    deck.pose(legacy.state,legacy.own)
    if not require(deck.instrument.standby_reading().roll==readings[9][0].roll,
            "legacy tape lost its primary indication"):return
    legacy.state.powered=false
    deck.pose(legacy.state,legacy.own)
    if not require(deck.instrument.standby_reading().is_empty(),"legacy tape invented a standby reading"):return
    display_frame=tape.result(0).frame
    print("737 horizons, ten seeks and exact rerun, indicated roll ",readings.back()[0].roll)

func capture_face(main:float,spare:float,live:bool,valid:bool)->Image:
    # Inject instrument readings at the presentation boundary only.
    var s:Dictionary=display_frame.state
    s.time+=.1
    s.powered=live
    display_frame.own.panelLights=live
    s.indicated.roll=main
    s.indicated.pitch=0.
    s.standbyGyro={"mounted":true,"valid":valid,"roll":spare,"pitch":0.}
    var deck=rig.flight_deck
    deck.pose(s,display_frame.own)
    for k in 2:await RenderingServer.frame_post_draw
    return deck.sheet.get_texture().get_image()

func check_pixels()->void:
    # At this point of each attitude window a left bank shows sky
    # and a right bank shows earth, away from the index and pitch marks.
    var probe:=Vector2i(90,-25)
    for sign_ in [-1.,1.]:
        var field:=await capture_face(sign_*45.,-sign_*45.,true,true)
        var primary:=field.get_pixelv(MAIN+probe)
        var standby:=field.get_pixelv(BACKUP+probe)
        require((primary.r-primary.b)*sign_>.12 and (standby.b-standby.r)*sign_>.12,
            "independent bank cues disappeared "+str([primary,standby]))
    var dark:=await capture_face(-45.,-45.,false,true)
    require(dark.get_pixelv(MAIN+probe).b<.08 and dark.get_pixelv(BACKUP+probe).b>.3,
            "standby erased with the unpowered screen")
    var flag:=await capture_face(-45.,-45.,false,false)
    var red:=flag.get_pixelv(BACKUP+Vector2i(40,18))
    require(red.r-red.b>.2,"missing standby gyro failure flag")
    print("Verified opposing bank cues, loss of display power and gyro flag on rendered cockpit atlas")

func run()->void:
    exercise()
    if not failed and DisplayServer.get_name()!="headless":await check_pixels()
    tape.finish()
    rig.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
