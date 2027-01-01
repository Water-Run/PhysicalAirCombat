# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Export a replay, never the surrounding user directory. Call from the
## recording producer so no new captures can race the writer barrier.
const TAPE=preload("res://flight_tape.gd")
const ROOT:="user://dumps"
const EXPORTS:="user://exports"
const CHUNK:=1024*1024
const HEADER_FIELDS:=["format","version","build","hz","created","stream","platform","renderer","runtime"]
const STORE_FIELDS:=["id","kind","family","massKg","massVerified","source"]
const START_FIELDS:=["height","speed","lateral","trail","step","separation","offset",
    "latitude","longitude","heading","seaLevel","fixedAltitude"]

static func _completed(path:String)->bool:
    # A recorder killed between frames can leave a perfectly readable prefix.
    # Only finish() writes the final byte count to the companion journal.
    var name:=path.get_basename()+".jsonl"
    if not FileAccess.file_exists(name):return false
    var log_file:=FileAccess.open(name,FileAccess.READ)
    if log_file==null:return false
    var size:=log_file.get_length()
    var begin:=maxi(0,size-65536)
    log_file.seek(begin)
    var tail:=log_file.get_buffer(size-begin)
    var stop:=tail.size()
    while stop>0 and tail[stop-1] in [10,13]:stop-=1
    if stop==0:return false
    var start:=tail.rfind(10,stop-1)+1
    if start==0 and begin>0:return false
    var last:=tail.slice(start,stop).get_string_from_utf8()
    if not last.begins_with("{") or not last.contains('"finished"'):return false
    var end:Variant=JSON.parse_string(last)
    if not end is Dictionary or not end.get("finished") is Dictionary or end.finished.is_empty():return false
    if end.get("error","")!="" or not TAPE._number(end.get("bytes")):return false
    var source:=FileAccess.open(path,FileAccess.READ)
    return source!=null and source.get_length()==end.bytes and source.get_32()==TAPE.MAGIC

# Only the recorder's own flat directory can supply snapshots. Never
# accept an absolute path from the console, a connected tool or a UI label.
static func _candidate(folder:DirAccess,filename:String)->bool:
    return folder!=null and filename.begins_with("flight-") and filename.get_extension()=="acr" and \
        filename.is_valid_filename() and filename==filename.get_file() and not folder.is_link(filename) and \
        not folder.is_link(filename.get_basename()+".jsonl")

# A worker takes an immutable snapshot of the previous index. Neither
# it nor the recorder touches the controls. Re-validate at export time.
static func recordings(previous:Array=[])->Array:
    var by_name:={}
    for prior in previous:by_name[prior.recording]=prior
    var dir:=DirAccess.open(ROOT)
    var rows:=[]
    if dir==null:return rows
    for filename in dir.get_files():
        if not _candidate(dir,filename):continue
        var path:=ROOT.path_join(filename)
        var modified:=FileAccess.get_modified_time(path)
        var journal:=FileAccess.get_modified_time(path.get_basename()+".jsonl")
        var prior:Dictionary=by_name.get(filename,{})
        if not prior.is_empty() and modified==prior.modified and journal==prior.journal and journal>0:
            rows.append(prior)
            continue
        if not _completed(path):continue
        var src:=FileAccess.open(path,FileAccess.READ)
        if src==null:continue
        var bytes:=_header(src)
        if bytes.is_empty():continue
        var head:Dictionary=JSON.parse_string(bytes.get_string_from_utf8())
        var stamp:=str(head.get("created",filename.substr(7,19)))
        if stamp.length()>=19:stamp=stamp.substr(0,10)+"  "+stamp.substr(11,8).replace("-",":")
        rows.append({"recording":filename,"date":stamp,"aircraft":str(head.config.get("aircraft","—")),
            "bytes":src.get_length(),"hz":int(head.get("hz",0)),"version":str(head.get("version","")),
            "modified":modified,"journal":journal})
    rows.sort_custom(func(a,b):
        if a.modified!=b.modified:return a.modified>b.modified
        return a.recording.naturalnocasecmp_to(b.recording)>0)
    return rows

static func latest(tape:RefCounted=null)->String:
    var active:=tape as TAPE
    if active!=null and not active.template.is_empty():
        var path:=active.template+".acr"
        if active.running:return path if active.last_tick>=0 else ""
        if _completed(path):return path
    var folder:=ProjectSettings.globalize_path(ROOT)
    var dir:=DirAccess.open(folder)
    if dir==null:return ""
    var names:=dir.get_files()
    # Start with likely recent names. Use actual file times and the numeric
    # microsecond suffix as a tie-breaker for same-second flights.
    var best:=""
    var time:=-1
    for i in range(names.size()-1,-1,-1):
        var name:=names[i]
        if not _candidate(dir,name):continue
        var path:=folder.path_join(name)
        var stamp:=FileAccess.get_modified_time(path)
        if stamp<time or (stamp==time and name.naturalnocasecmp_to(best.get_file())<=0):continue
        if _completed(path):
            best=path
            time=stamp
    return best

static func _scalars(source:Dictionary,keys:Array)->Dictionary:
    var result:={}
    for key in keys:
        var value:Variant=source.get(key)
        if value is String or value is bool or TAPE._number(value):result[key]=value
    return result

static func _header(source:FileAccess)->PackedByteArray:
    if source.get_32()!=TAPE.MAGIC:return PackedByteArray()
    var size:=source.get_32()
    if size<2 or size>65536 or source.get_length()<8+size+12:return PackedByteArray()
    var bytes:=source.get_buffer(size)
    var raw:Variant=JSON.parse_string(bytes.get_string_from_utf8())
    if not raw is Dictionary or not raw.get("config") is Dictionary:return PackedByteArray()
    # Even older headers pass the current recorder's allowlist. No preference
    # blobs, arbitrary nested objects or companion logs leave the source.
    var clean:=_scalars(raw,HEADER_FIELDS)
    var config:=_scalars(raw.config,TAPE.CONFIG+["duelLayout","wingWake"])
    for key in ["stations","wingTanks","gunBelts"]:
        if not raw.config.has(key):continue
        var slots:Variant=raw.config[key]
        if not slots is Array:return PackedByteArray()
        for item in slots:
            if not TAPE._number(item):return PackedByteArray()
        config[key]=slots
    if raw.config.get("airStart") is Dictionary:
        config.airStart=_scalars(raw.config.airStart,START_FIELDS)
    clean.config=config
    if raw.get("trialStore") is Dictionary:clean.trialStore=_scalars(raw.trialStore,STORE_FIELDS)
    return bytes if clean==raw else JSON.stringify(clean,"",true,true).to_utf8_buffer()

static func _copy(source:FileAccess,destination:String,length:int)->String:
    var header:=_header(source)
    if header.is_empty() or header.size()>65536:return "飞行记录头部无效或没有可导出的帧。"
    var out:=FileAccess.open(destination,FileAccess.WRITE)
    if out==null:return "无法创建飞行快照，请检查导出目录权限。"
    out.store_32(TAPE.MAGIC)
    out.store_32(header.size())
    out.store_buffer(header)
    var remaining:=length-source.get_position()
    while remaining>0:
        var count:=mini(remaining,CHUNK)
        var block:=source.get_buffer(count)
        if block.size()!=count:return "读取飞行记录时文件不完整。"
        if not out.store_buffer(block):return "无法写入飞行快照，请检查可用磁盘空间。"
        remaining-=count
    out.flush()
    return "" if out.get_error()==OK else "无法保存飞行快照，请检查可用磁盘空间。"

static func _verify(path:String,expected_tick:int)->bool:
    # load_index tolerates interrupted archives. Exports require an exact EOF
    # and decodable opening, middle and closing frames, using a private cursor.
    var probe:=TAPE.new()
    if not probe.load_index(path):return false
    if expected_tick>=0 and probe.ticks[-1]!=expected_tick:return false
    probe.reader.seek(probe.index[-1]+8)
    var size:=probe.reader.get_32()
    if probe.reader.get_position()+size!=probe.reader.get_length():return false
    var last:=probe.index.size()-1
    if probe.result(0).is_empty() or (last>0 and probe.result(last).is_empty()):return false
    return last<2 or not probe.result(last>>1).is_empty()

static func _failure(reason:String)->Dictionary:
    return {"ok":false,"path":"","error":reason}

static func export_latest(tape:RefCounted=null)->Dictionary:
    return snapshot(tape,"")

static func snapshot(tape:RefCounted,recording:String)->Dictionary:
    var active:=tape as TAPE
    var selected:=""
    if not recording.is_empty():
        if not _candidate(DirAccess.open(ROOT),recording):return _failure("请选择飞行记录列表中的文件。")
        selected=ProjectSettings.globalize_path(ROOT).path_join(recording)
        if not _completed(selected):return _failure("这条记录已移走或尚未写完，请刷新列表。")
    var tick:=-1
    var bytes:=-1
    if selected.is_empty() and active!=null and active.running:
        active.sync_writer()
        if not active.error.is_empty():return _failure(active.error)
        tick=active.last_tick
        bytes=active.bytes_written
    var path:=latest(tape) if selected.is_empty() else selected
    if path.is_empty():return _failure("暂无可导出的飞行记录。")
    var source:=FileAccess.open(path,FileAccess.READ)
    if source==null:return _failure("无法读取飞行记录。")
    var length:=source.get_length()
    if bytes>=0 and bytes!=length:return _failure("飞行记录尚未完整写入。")
    var folder:=ProjectSettings.globalize_path(EXPORTS)
    if DirAccess.make_dir_recursive_absolute(folder)!=OK:return _failure("无法创建导出目录。")
    var dir:=DirAccess.open(folder)
    if dir==null:return _failure("无法打开导出目录。")
    var free:=dir.get_space_left()
    # Keep the same free-space reserve as the live recorder. An optional
    # snapshot must not trigger its low-disk shutdown on the next tick.
    var reserve:=268435456 if tick>=0 else 0
    if free>0 and free<length+reserve:return _failure("磁盘空间不足，无法导出飞行快照。")
    var stamp:=Time.get_datetime_string_from_system().replace(":","-")
    var dest:=folder.path_join("flight-%s-%d-%d.acr"%[stamp,OS.get_process_id(),Time.get_ticks_usec()])
    var temp:=dest+".part"
    if FileAccess.file_exists(temp) or FileAccess.file_exists(dest):return _failure("导出文件已存在，请重试。")
    var issue:=_copy(source,temp,length)
    if issue.is_empty() and not _verify(temp,tick):issue="快照包含不完整或无法读取的飞行帧。"
    if issue.is_empty() and DirAccess.rename_absolute(temp,dest)!=OK:issue="无法将快照保存至导出目录。"
    if not issue.is_empty():
        if FileAccess.file_exists(temp):DirAccess.remove_absolute(temp)
        return _failure(issue)
    return {"ok":true,"path":dest,"error":""}
