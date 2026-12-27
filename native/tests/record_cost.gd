# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Paired timing of native exchange, decoding and recorder pressure. Run
## headless with a disposable output directory. No renderer cost included.
const TAPE=preload("res://flight_tape.gd")
var data:=ProjectSettings.globalize_path("res://../data")
var sim:RefCounted
var folder:="user://record-cost"
var ticks:=1250
var craft:="J-7G"
var ok:=true

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if args.size()>0:craft=args[0]
    if args.size()>1:ticks=int(args[1])
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(data):quit(1);return
    for packed in [false,true]:_trial(packed)
    sim.close()
    quit(0 if ok else 2)

func _trial(packed:bool)->void:
    var tape:=TAPE.new()
    var config:={"aircraft":craft,"scenario":0,"runway":0,"weather":0,"assist":false,
        "assistLevel":0,"physicsHz":720,"loadout":3,"fuel":.75,"hour":11.,"sandbox":1,
        "testHeight":26.,"testSpeed":142.,"testSink":23.,"testBank":46.,"testPitch":-13.}
    if craft=="B737-800":config.merge({"testHeight":42.,"testSpeed":178.,"testSink":68.,"testBank":0.,"testPitch":-25.},true)
    var start:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":config})))
    if not start.ok or not tape.begin(config,"bench",false,folder,"",int(start.hz)):ok=false;return
    var request:={"op":"frame","steps":1,"archive":true,"packedDebris":packed}
    var cmd:=JSON.stringify(request)
    var elapsed:=PackedFloat64Array()
    var archive:=0
    var decode:=0
    var advance:=0
    var begin:=Time.get_ticks_usec()
    var last_shards:=0
    var last_sites:=PackedFloat64Array()
    for i in ticks:
        var t:=Time.get_ticks_usec()
        var raw:String=sim.exchange(cmd)
        var t1:=Time.get_ticks_usec()
        var frame:Dictionary=JSON.parse_string(raw)
        if not frame.ok:ok=false;tape.finish();return
        if frame.has("siteCount"):frame["burnSites"]=sim.burn_sites()
        var t2:=Time.get_ticks_usec()
        tape.capture(frame,raw,sim,request)
        var t3:=Time.get_ticks_usec()
        advance+=t1-t
        decode+=t2-t1
        archive+=t3-t2
        elapsed.append((t3-t)*.001)
    tape.finish()
    var total:=(Time.get_ticks_usec()-begin)*.001
    last_shards=sim.fragments(0).size()/16
    if packed:last_sites=sim.burn_sites()
    var path:=tape.template+".acr"
    elapsed.sort()
    var bytes:=tape.bytes_written
    var hz:int=int(tape.header.hz)
    var replay:=TAPE.new()
    if not replay.load_index(path) or replay.ticks.size()!=ticks:ok=false;return
    var last:Dictionary=replay.result(ticks-1).frame
    if last.shards.size()!=last_shards*16 or last.shards!=sim.fragments(0):ok=false
    if packed and (last_sites.is_empty() or last.get("burnSites",[])!=last_sites):ok=false
    if replay.result(0).frame.shards.size()!=0:ok=false
    print("RECORD ",craft," packed ",packed," ticks ",ticks," hz ",hz,
        " steps/s ",roundi(1000.*ticks/total)," p95 ms ",elapsed[floori(ticks*.95)],
        " p99 ms ",elapsed[floori(ticks*.99)]," MB ",snappedf(bytes*1.e-6,.01),
        " native ms ",advance*.001," decode ms ",decode*.001," capture ms ",archive*.001,
        " last shards ",last_shards," replay ",ok)
