# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Physical results are immutable. All reads are independent of the live
## solver. A partial last record can be discarded after an interrupted run.
# A retired parent has no airspeed, altitude or accelerometer. Zero in
# the retired FDM is a sentinel and must not be plotted as a deceleration.
static func flight_sample(frame:Dictionary)->Vector4:
    if int(frame.own.end)==6:return Vector4(NAN,NAN,NAN,NAN)
    var s:Dictionary=frame.state
    return Vector4(s.nz,s.integrity,s.altitude,s.tas*3.6)

const MAGIC:=0x33434150
const HZ:=120
const LIMIT:=64*1024*1024
const CONFIG:=["aircraft","livery","runway","scenario","weather","loadout","opponentLoadout","stations","fuel","assist","assistLevel",
    "centerTank","wingTanks","gunBelts","externalFuel","finalDistanceM",
    "hour","seed","weatherSeed","cover","rain","humidity","players","opponent","wingman","opposingWingman","temperature","wind_north","wind_east","pressure","pressure_msl",
    "pilotTolerance","crewInjury","initialHealth","wearMode","lifeHours","environmentRate","reliability","flightConvenience","day","date","physicsHz",
    "sandbox","testHeight","testSpeed","testSink","testBank","testPitch","testOffset","testVertical","testRelative","testDirection",
    "testSea","testGear","testCold","testPair","testPeer","testPeerSpeed","testPeerSink","testAspect","testRunIn","trialPreset",
    "testPeerBank","testPeerPitch","testLead","testAzimuth","testElevation","testRange","testWeapon","testContact",
    "testAlong","testFinalDistanceM","testTouchdown","testGun","testRoundKind","testGunAir","testRoundCount","testRoundDensity","testFlaps","testPower","testPeerGear","testPeerFlaps","testPeerPower"]
var file:FileAccess
var reader:FileAccess
var log_file:FileAccess
var path:=""
var header:Dictionary={}
var index:=PackedInt64Array()
var ticks:=PackedInt64Array()
var error:=""
var running:=false
var worker:=Thread.new()
var mutex:=Mutex.new()
var ready:=Semaphore.new()
var done:=Semaphore.new()
# The engine pool shares idle cores with terrain import and rendering.
# There is one writer per recording. Only this thread touches either file
# or the ordered overview. Bounded submissions limit the memory in flight.
var pending:Array=[]
var parallel_pack:=false
var peak_pending:=0
var packet_limit:=40
var producer_waiting:=false
var space:=Semaphore.new()
var before_step:Array[Dictionary]=[]
var bytes_written:=0
var last_tick:=-1
var last_event:=-1
var last_summary:={}
var input_count:=0
var event_count:=0
var template:=""
# Compact overview for the live tape. These arrays have no flight controls,
# identifiers or coordinates. Read only after sync_writer while paused.
var overview:=PackedVector4Array()
var sensor_history:=PackedVector4Array()
var marks:Array=[]

func begin(config:Dictionary,version:String,remote:=false,root:="user://dumps",build:="",hz:=HZ,
        trial_store:Dictionary={})->bool:
    finish()
    error=""
    var safe:={}
    for key in CONFIG:
        if config.has(key) and not config[key] is Dictionary:safe[key]=config[key]
    if config.get("gunBelts") is Array:safe.gunBelts=config.gunBelts.duplicate()
    safe.wingWake=int(config.get("wingWake",1))
    if int(safe.get("scenario",0))==preload("res://mission_types.gd").DUEL:
        safe.duelLayout=int(config.get("duelLayout",1))
    if config.get("aiLiveries") is Dictionary:
        var paints:=preload("res://liveries.gd").companions({"liveries":config.aiLiveries})
        if not paints.is_empty():safe.aiLiveries=paints
    if config.get("participants") is Array and not remote:
        var rows:=preload("res://mission_roster.gd").restore_rows(config.participants)
        if rows.size()<2 or rows.size()>8:
            error="多机任务数据无效"
            return false
        safe.participants=rows
    if config.get("airStart") is Dictionary:
        var start:={}
        for k in ["height","speed","lateral","trail","step","separation","offset","latitude","longitude","heading"]:
            if _number(config.airStart.get(k)):start[k]=config.airStart[k]
        if config.airStart.get("seaLevel") is bool:start.seaLevel=config.airStart.seaLevel
        if config.airStart.get("fixedAltitude") is bool:start.fixedAltitude=config.airStart.fixedAltitude
        safe.airStart=start
    var stamp:=Time.get_datetime_string_from_system().replace(":","-")
    var folder:=ProjectSettings.globalize_path(root)
    if DirAccess.make_dir_recursive_absolute(folder)!=OK:
        error="无法建立 Dump 目录"
        return false
    template=folder.path_join("flight-%s-%d-%d"%[stamp,OS.get_process_id(),Time.get_ticks_usec()])
    path=template+".acr"
    file=FileAccess.open(path,FileAccess.WRITE)
    log_file=FileAccess.open(template+".jsonl",FileAccess.WRITE)
    if file==null or log_file==null:
        error="无法写入飞行记录"
        file=null
        log_file=null
        return false
    header={"format":3,"version":version,"build":build,"hz":clampi(hz,30,720),"created":stamp,"config":safe,
        "stream":"server" if remote else "physics","platform":OS.get_name(),
        "renderer":RenderingServer.get_current_rendering_method(),"runtime":Engine.get_version_info().string}
    # Optional readout is kept outside the numerical rerun configuration.
    if safe.get("sandbox",0)==2 and trial_store.get("gun",-1)==safe.get("testGun",0):
        header.trialGun=trial_store.duplicate(true)
    elif not trial_store.is_empty() and trial_store.get("id",-1)==safe.get("testWeapon",0):
        header.trialStore=trial_store.duplicate(true)
    file.store_32(MAGIC)
    file.store_pascal_string(JSON.stringify(header))
    log_file.store_line(JSON.stringify(header))
    file.flush()
    log_file.flush()
    last_tick=-1
    last_event=-1
    last_summary={}
    overview.clear()
    sensor_history.clear()
    marks.clear()
    event_count=0
    input_count=0
    bytes_written=0
    pending.clear()
    peak_pending=0
    producer_waiting=false
    var cores:=OS.get_processor_count()
    parallel_pack=cores>=4 and not OS.has_feature("android")
    packet_limit=clampi(cores*3,24,72) if parallel_pack else 40
    before_step.clear()
    running=true
    worker=Thread.new()
    if worker.start(_write_loop)!=OK:
        running=false
        error="无法启动记录线程"
        file=null
        log_file=null
        return false
    return true

# Console and agent actions can reach the solver while its clock is
# stopped. Keep accepted numerical controls in order until the next
# physical result. They never become artificial zero-duration frames.
static func _instant_input(request:Dictionary)->Dictionary:
    var op:=str(request.get("op",""))
    if op not in ["input","assign","fault"]:return {}
    if not request.get("slot",0) is int:return {}
    var clean:={"op":op,"slot":int(request.get("slot",0))}
    if op=="assign":
        if not request.get("intent") is int or not _number(request.get("duration")):return {}
        clean["intent"]=int(request.intent)
        clean["duration"]=float(request.duration)
    elif op=="fault":
        if not request.get("part") is int or not _number(request.get("severity")) or not request.get("fire",false) is bool:return {}
        clean["part"]=int(request.part)
        clean["severity"]=float(request.severity)
        clean["fire"]=bool(request.get("fire",false))
    else:
        if request.has("axes"):
            if not request.axes is Dictionary:return {}
            var axes:={}
            for key in ["throttle","pitch","roll","yaw","brake"]:
                if not request.axes.has(key):continue
                if not _number(request.axes[key]):return {}
                axes[key]=float(request.axes[key])
            if not axes.is_empty():clean["axes"]=axes
        if request.has("buttons"):
            if not request.buttons is Array:return {}
            var buttons:=[]
            for item in request.buttons:
                if not item is Array or item.size()!=2 or not item[0] is String or not item[0].is_valid_identifier() or not _number(item[1]):return {}
                buttons.append([item[0],float(item[1])])
            if not buttons.is_empty():clean["buttons"]=buttons
        if not clean.has("axes") and not clean.has("buttons"):return {}
    return clean

static func _number(value:Variant)->bool:
    return (value is float or value is int) and is_finite(value)

# JSON headers decode integral settings as floats. Keep the archived clock
# and legacy pressure mapping identical for every input-based comparison.
func rerun_config()->Dictionary:
    var config:Dictionary=header.config.duplicate(true)
    for key in ["scenario","weather","runway","seed","weatherSeed","players","loadout","livery","opponentLoadout","reliability","centerTank",
            "assistLevel","wearMode","day","sandbox","trialPreset","testWeapon","testGun","testRoundKind","testRoundCount","testDirection"]:
        if config.has(key):config[key]=int(config[key])
    if config.get("sandbox",0)==2 and not config.get("testRoundKind",0):
        # Old trials only had the solid path. Preserve their behaviour
        # when rerun even if the current feed has a different default.
        var row:Variant=header.get("trialGun")
        if row is Dictionary and row.get("gun",-1)==config.get("testGun",0):
            var kind:Variant=row.get("roundKind",1)
            if (kind is float or kind is int) and kind>=1 and kind<=3 and int(kind)==kind:
                config.testRoundKind=int(kind)
        elif not config.has("testRoundKind"):config.testRoundKind=1
    if config.get("participants") is Array:
        config.participants=preload("res://mission_roster.gd").restore_rows(config.participants)
    config["physicsHz"]=int(header.hz)
    # Older input tapes fitted opponents with the lead aircraft's preset.
    if not config.has("opponentLoadout"):config.opponentLoadout=int(config.get("loadout",0))
    # Before fixed-altitude picks, archived low starts gained height on
    # steep slopes. Preserve this behaviour only for old recorded inputs.
    if int(config.get("sandbox",0))==0 and config.has("airStart") and config.airStart.has("latitude") and not config.airStart.has("fixedAltitude"):
        config.airStart.fixedAltitude=false
    # The solver used a closer opening pair before layout 1. Old ACR
    # results remain immutable. Only input reruns need that initial pose.
    if int(config.get("scenario",0))==preload("res://mission_types.gd").DUEL:
        config.duelLayout=int(config.get("duelLayout",0))
    # Earlier recordings were flown in air that wings left at rest.
    config.wingWake=int(config.get("wingWake",0))
    for field in ["stations","wingTanks","gunBelts"]:
        if config.has(field):config[field]=config[field].map(func(x):return int(x))
    if config.has("wind_north") and not config.has("pressure_msl"):
        config["pressure_msl"]=config.get("pressure",1013.25)
    return config

func accepted_input(request:Dictionary,tick:int)->void:
    if not running or header.stream!="physics" or tick!=last_tick:return
    var action:=_instant_input(request)
    if not action.is_empty():before_step.append(action)

static func rerun_step(sim:RefCounted,row:Dictionary,archive:=false)->Dictionary:
    if not row.get("before",[]) is Array or not row.get("input") is Dictionary:
        return {"ok":false,"error":"无效的复算输入"}
    for item in row.get("before",[]):
        if not item is Dictionary:return {"ok":false,"error":"无效的步前操作"}
        var action:=_instant_input(item)
        if action.is_empty():return {"ok":false,"error":"未知的步前操作"}
        var reply:Variant=JSON.parse_string(sim.exchange(JSON.stringify(action,"",false,true)))
        if not reply is Dictionary:return {"ok":false,"error":"步前操作响应无效"}
        if not reply.get("ok",false):return reply
    var req:Dictionary=row.input.duplicate()
    if req.get("op")=="frame":req.steps=int(req.get("steps",1))
    if archive:req["archive"]=true
    var result:Variant=JSON.parse_string(sim.exchange(JSON.stringify(req,"",false,true)))
    return result if result is Dictionary else {"ok":false,"error":"复算响应无效"}

func capture(frame:Dictionary,text:String,physics:RefCounted,request:Dictionary,members:="",frozen:Dictionary={})->void:
    if not running or int(frame.tick)<=last_tick:return
    last_tick=int(frame.tick)
    var fields:=frozen
    var shards:PackedFloat32Array=frame.get("shards",PackedFloat32Array())
    if physics!=null:
        fields[int(frame.slot)]=physics.skin_field(int(frame.slot))
        for peer in frame.peers:
            fields[int(peer.slot)]=physics.skin_field(int(peer.slot))
        if not frame.wreckage.is_empty() and shards.is_empty():shards=physics.fragments(int(frame.slot))
    var controls:={}
    for k in ["axes","prevAxes","axisTicks","buttons","steps","slot","op","part","severity","fire"]:
        if request.has(k):controls[k]=request[k]
    var result:={"tick":last_tick,"packet":text,"fields":fields,"shards":shards,"input":controls.duplicate(true)}
    if not members.is_empty():result["_members"]=members
    if not before_step.is_empty():
        result["before"]=before_step
        before_step=[]
    if frame.state.has("storeMeter"):result["storeMeter"]=frame.state.storeMeter
    if frame.has("burnSites"):result["burnSites"]=frame.burnSites
    # The scalar telemetry dictionaries are immutable for the lifetime
    # of this sample. The display may replace frame.events or add shards.
    # Keep those top-level keys private to the recorder. Never parse the
    # just-serialized full JSON again for the overview and event index.
    var readings:={"state":frame.state,"own":frame.own,"events":frame.events}
    # A task owns its output. All inputs are frozen at the solved tick.
    # Taking the job ID before publication prevents the writer from racing
    # the producer even when a small packet finishes synchronously.
    var packed:Array=[0,PackedByteArray()]
    var task_id:=-1
    if parallel_pack:
        task_id=WorkerThreadPool.add_task(_pack_frame.bind(result,packed),false,"Flight tape")
    mutex.lock()
    pending.append([result,readings,packed,task_id])
    peak_pending=maxi(peak_pending,pending.size())
    var pressure:=pending.size()>=packet_limit
    if pressure:producer_waiting=true
    mutex.unlock()
    ready.post()
    # Wait only for free slots. A normal burst must not force two disk
    # flushes and a full drain before the solver can take another step.
    if pressure:space.wait()

static func _pack_frame(row:Dictionary,output:Array)->void:
    if row.has("_members"):
        # The writer still uses the job for its diagnostic log. Only
        # mutate a private shallow copy, leaving all nested data frozen.
        row=row.duplicate()
        row.packet=String(row.packet).trim_suffix("}")+',"members":'+String(row._members)+'}'
        row.erase("_members")
    var body:=var_to_bytes(row)
    output[0]=body.size()
    if body.size()<=LIMIT:output[1]=body.compress(FileAccess.COMPRESSION_ZSTD)

func _write_loop()->void:
    var record_hz:=int(header.hz)
    while true:
        ready.wait()
        mutex.lock()
        var job=pending.pop_front()
        var resume:=producer_waiting and pending.size()<=packet_limit*3/4
        if resume:producer_waiting=false
        mutex.unlock()
        if resume:space.post()
        if job==null:continue
        if job is int:
            file.flush()
            log_file.flush()
            if job<0:return
            done.post()
            continue
        # Every submitted task must be joined, including on a disk failure.
        var row:Dictionary=job[0]
        var packed:Array=job[2]
        if job[3]>=0:
            if WorkerThreadPool.wait_for_task_completion(job[3])!=OK:
                error="飞行记录压缩线程异常"
        elif error.is_empty():_pack_frame(row,packed)
        if not error.is_empty():continue
        var data:PackedByteArray=packed[1]
        if data.is_empty() or packed[0]>LIMIT:
            error="飞行帧过大或压缩失败"
            continue
        file.store_32(row.tick)
        file.store_32(packed[0])
        file.store_32(data.size())
        file.store_buffer(data)
        if file.get_error()!=OK:
            error="无法继续写入飞行记录"
            continue
        bytes_written=file.get_position()
        var frame:Dictionary=job[1]
        var s:Dictionary=frame.state
        var summary:={"tick":row.tick,"timeMs":roundi(float(row.tick)*1000./record_hz),"position":frame.own.position,
            "angles":frame.own.angles,"velocity":frame.own.velocity,"end":frame.own.end,
            "integrity":s.get("integrity"),"fractures":s.get("broken"),"nz":s.get("nz"),"peakG":s.get("peakG"),
            "fuel":s.get("fuel"),"hydraulic":s.get("pressure"),"volts":s.get("volts"),"gear":frame.own.get("legs"),
            "water":frame.own.get("water",false),"waterPeakPa":frame.own.get("waterPeakPa",0.),
            "waterWorkJ":s.get("waterWorkJ",0.),"floodedLitres":s.get("floodedLitres",0.),
            "mass":s.get("mass"),"lifeHours":s.get("lifeHours"),"serviceLife":s.get("serviceLife"),"initialHealth":s.get("initialHealth"),"shards":row.shards.size()/16}
        var events:Array=[]
        for event in frame.events:
            var sequence:=int(event.get("seq",-1))
            if sequence>=0 and sequence<=last_event:continue
            last_event=maxi(last_event,sequence)
            events.append(event)
        overview.append(flight_sample(frame))
        sensor_history.append(preload("res://store_meter.gd").channels_at(s))
        for ev in events:marks.append([overview.size()-1,ev])
        event_count+=events.size()
        if row.input.has("axes"):input_count+=1
        var changed:bool=summary.fractures!=last_summary.get("fractures",0) or summary.end!=last_summary.get("end",0)
        if int(row.tick)%record_hz==0 or not events.is_empty() or changed:
            var diag:={"result":summary,"events":events,"input":row.input}
            if row.has("before"):diag["before"]=row.before
            if changed or not events.is_empty():
                diag["previous"]=last_summary
                diag["damage"]=frame.own.get("damage",[])
                diag["crew"]=s.get("crew",[])
                diag["supply"]=s.get("tanks",[])
            log_file.store_line(JSON.stringify(diag))
            if summary.end!=last_summary.get("end",0) or int(row.tick)%record_hz==0:
                file.flush()
                log_file.flush()
                var directory:=DirAccess.open(template.get_base_dir())
                if directory!=null:
                    var free:=directory.get_space_left()
                    if free>0 and free<268435456:error="磁盘余量不足，飞行记录已停止"
        last_summary=summary

func sync_writer()->void:
    if not running:return
    mutex.lock()
    pending.append(0)
    mutex.unlock()
    ready.post()
    done.wait()

func finish()->void:
    reader=null
    before_step.clear()
    if not running:return
    running=false
    mutex.lock()
    pending.append(-1)
    mutex.unlock()
    ready.post()
    worker.wait_to_finish()
    log_file.store_line(JSON.stringify({"finished":last_summary,"events":event_count,
        "inputs":input_count,"bytes":bytes_written,"error":error}))
    file.close()
    log_file.close()
    file=null
    log_file=null

func load_index(filename:String)->bool:
    sync_writer()
    index.clear()
    ticks.clear()
    reader=FileAccess.open(filename,FileAccess.READ)
    if reader==null or reader.get_32()!=MAGIC:return false
    var header_size:=reader.get_32()
    if header_size<2 or header_size>65536 or reader.get_length()<header_size+8:return false
    var data=JSON.parse_string(reader.get_buffer(header_size).get_string_from_utf8())
    if not data is Dictionary or data.get("format",0)!=3:return false
    var rate=data.get("hz",0)
    if not (rate is float or rate is int) or rate<30 or rate>720 or rate!=floorf(rate):return false
    header=data
    path=filename
    if filename!=template+".acr":
        overview.clear()
        sensor_history.clear()
        marks.clear()
    var end:=reader.get_length()
    while reader.get_position()+12<=end:
        var pos:=reader.get_position()
        var tick:=reader.get_32()
        var plain:=reader.get_32()
        var length:=reader.get_32()
        if plain<1 or plain>LIMIT or length<1 or length>LIMIT or pos+12+length>end:break
        if not ticks.is_empty() and tick<=ticks[-1]:break
        index.append(pos)
        ticks.append(tick)
        reader.seek(pos+12+length)
    return not index.is_empty()

func result(i:int)->Dictionary:
    if reader==null or i<0 or i>=ticks.size():return {}
    reader.seek(index[i]+4)
    var size:=reader.get_32()
    var compressed:=reader.get_buffer(reader.get_32())
    var body:=compressed.decompress(size,FileAccess.COMPRESSION_ZSTD)
    if body.size()!=size:return {}
    var row=bytes_to_var(body)
    if not row is Dictionary or row.get("tick",-1)!=ticks[i]:return {}
    var frame=JSON.parse_string(row.packet)
    if not frame is Dictionary or frame.get("tick",-1)!=ticks[i]:return {}
    frame.shards=row.shards
    frame.recorded_fields=row.fields
    if row.has("storeMeter"):frame.state["storeMeter"]=row.storeMeter
    if row.has("burnSites"):frame["burnSites"]=row.burnSites
    return {"frame":frame,"input":row.input,"before":row.get("before",[]),"packet":row.packet}

func at_tick(tick:int)->int:
    return clampi(ticks.bsearch(tick,false)-1,0,ticks.size()-1)
