# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Headless. Uses the real writer, independent replay readers and synthetic
## physics packets. Only files created by this test are removed.
const TAPE=preload("res://flight_tape.gd")
const DUMP=preload("res://debug_dump.gd")
const PRIVATE:="qa-only-do-not-export"
var errors:=0
var checks:=0
var files:Array[String]=[]

func _initialize()->void:
    call_deferred("run")

func check(valid:bool,why:String)->void:
    checks+=1
    if not valid:
        errors+=1
        push_error(why)

func submit(tape:TAPE,tick:int)->void:
    var frame:={"tick":tick,"state":{"nz":1.,"integrity":1.,"altitude":1200.,"tas":200.,"broken":0},
        "own":{"id":"J-7G","position":[tick,1200.,0.],"velocity":[200.,0.,0.],"angles":[0.,0.,0.],"end":0},
        "events":[]}
    var input:={"op":"start"} if tick==0 else {"op":"frame","steps":1}
    tape.capture(frame,JSON.stringify(frame),null,input,"",{0:PackedFloat32Array([tick,.5])})

func verify(result:Dictionary,count:int)->bool:
    check(result.ok and result.error=="","export failed "+result.error)
    if not result.ok:return false
    var path:String=result.path
    files.append(path)
    check(path.is_absolute_path() and path.get_extension()=="acr","absolute replay path")
    check(path.get_base_dir()==ProjectSettings.globalize_path("user://exports"),"wrong export directory")
    check(not FileAccess.file_exists(path+".part"),"unfinished output")
    check(not FileAccess.file_exists(path.get_basename()+".jsonl"),"exported diagnostic journal")
    var viewer:=TAPE.new()
    check(viewer.load_index(path),"cannot read snapshot")
    if viewer.ticks.size()!=count:
        check(false,"wrong frame count %d of %d"%[viewer.ticks.size(),count])
        return false
    check(not JSON.stringify(viewer.header).contains(PRIVATE),"credential in header")
    check(viewer.header.config.airStart.speed==180. and viewer.header.config.stations==[1.,2.],"missing rerun data")
    check(viewer.header.trialStore.id==4,"lost trial metadata")
    var cfg:=viewer.rerun_config()
    check(cfg.airStart.latitude==26.042 and cfg.airStart.longitude==119.302 and cfg.airStart.heading==85.,"map point")
    check(cfg.airStart.seaLevel and cfg.finalDistanceM==3400.,"altitude reference and final distance")
    for i in count:
        var row:=viewer.result(i)
        check(not row.is_empty() and row.frame.tick==i and row.frame.recorded_fields[0][0]==float(i),"frame "+str(i))
        if i==20:check(row.before.size()==1 and row.before[0].axes.roll==.5,"queued control lost")
    return true

func run()->void:
    var tape:=TAPE.new()
    var cfg:={"aircraft":"J-7G","testWeapon":4,"stations":[1,2],"finalDistanceM":3400.,
        "airStart":{"speed":180.,"token":PRIVATE,"latitude":26.042,"longitude":119.302,"heading":85.,"seaLevel":true},
        "api_key":PRIVATE,"password":PRIVATE,"agent":{"key":PRIVATE}}
    var trial:={"id":4,"kind":"fragment","api_key":PRIVATE}
    if not tape.begin(cfg,"qa",false,"user://dumps","test",480,trial):quit(2);return
    files.append(tape.path)
    files.append(tape.template+".jsonl")
    var empty:=DUMP.export_latest(tape)
    check(not empty.ok and empty.path.is_empty() and not empty.error.is_empty(),"empty recording exported")
    for i in 20:submit(tape,i)
    tape.accepted_input({"op":"input","slot":0,"axes":{"roll":.5}},19)
    var original:=tape.path
    check(DUMP.latest(tape)==original,"live source")
    var first:=DUMP.export_latest(tape)
    verify(first,20)
    check(tape.running and tape.path==original and tape.pending.is_empty(),"export closed or changed writer")
    check(tape.before_step.size()==1,"lost pending input")
    check(tape.load_index(original) and not tape.result(3).is_empty(),"open live replay")
    var cursor:=tape.reader.get_position()
    for i in range(20,26):submit(tape,i)
    var second:=DUMP.export_latest(tape)
    verify(second,26)
    check(tape.reader.get_position()==cursor and tape.ticks.size()==20,"changed active replay cursor")
    check(second.path!=first.path,"overwrote prior export")
    submit(tape,26)
    tape.finish()
    check(DUMP.latest(tape)==original,"closed source")
    check(DUMP.latest()==original,"latest completed flight")
    if DUMP.latest()==original:verify(DUMP.export_latest(),27)
    var entries:=DUMP.recordings()
    check(entries.any(func(row):return row.recording==original.get_file() and row.aircraft=="J-7G"),"flight index")
    var fresh:=TAPE.new()
    if not fresh.begin(cfg,"second",false,"user://dumps","test",480):quit(2);return
    files.append(fresh.path)
    files.append(fresh.template+".jsonl")
    submit(fresh,0)
    verify(DUMP.snapshot(fresh,original.get_file()),27)
    check(fresh.running and fresh.last_tick==0,"historical dump disturbed live writer")
    fresh.finish()
    verify(DUMP.snapshot(fresh,original.get_file()),27)
    for name_ in ["../"+original.get_file(),original,"missing.acr","flight-fake.acr","flight-../test.acr"]:
        check(not DUMP.snapshot(tape,name_).ok,"invalid snapshot selector")
    if first.ok:
        var old:=TAPE.new()
        check(old.load_index(first.path) and old.ticks.size()==20,"snapshot changed after recording resumed")
    # Damage only the middle tick while preserving the file length. The
    # completed journal alone must never authorize an unreadable export.
    var bad_index:=TAPE.new()
    check(bad_index.load_index(original),"open original for damage test")
    var offset:=bad_index.index[12]
    bad_index.reader=null
    var malformed:=FileAccess.open(original,FileAccess.READ_WRITE)
    malformed.seek(offset)
    malformed.store_32(11)
    malformed.close()
    var rejected:=DUMP.export_latest(tape)
    check(not rejected.ok and rejected.path.is_empty() and not rejected.error.is_empty(),"exported invalid middle tick")
    malformed=FileAccess.open(original,FileAccess.READ_WRITE)
    malformed.seek(offset)
    malformed.store_32(12)
    malformed.seek_end()
    malformed.store_8(0)
    malformed.close()
    check(not DUMP._verify(original,26),"accepted truncated trailing data")
    check(DUMP.latest()!=original,"chose interrupted recording")
    for file in files:
        if FileAccess.file_exists(file):check(DirAccess.remove_absolute(file)==OK,"test cleanup "+file.get_file())
    print("Quick dump checks ",checks," failures ",errors)
    quit(1 if errors else 0)
