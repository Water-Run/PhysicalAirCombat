# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const SPD=preload("res://airspeed_units.gd")
const C=preload("res://carbon.gd")
const NAMES=preload("res://designations.gd")
const VIEW=preload("res://inspection.gd")
const CREW_ICON=preload("res://pilot_status.gd")
const SILHOUETTE=preload("res://silhouette.gd")
var options:Dictionary
var frame:Dictionary={}
var scene:Node
var elapsed:=0.
var messages:Array=[]
var previous:=-1
var last_sequence:=-1
var preview:=false
var occupied:Array=[]
var last_g_lock:=false
var last_broken:=-1

func _ready()->void:
    mouse_filter=MOUSE_FILTER_IGNORE

func sync(data:Dictionary,world:Node,settings:Dictionary)->void:
    options=settings
    frame=data
    scene=world
    elapsed=float(data.tick)/maxf(30.,float(data.get("hz",120.)))
    if int(data.tick)<previous:
        messages.clear()
        critical.clear()
        last_positions.clear()
        last_stages.clear()
        last_reason=""
        last_sequence=-1
        last_g_lock=false
        last_broken=-1
    _alerts(data)
    if options.get("feedback",false):
        var unconscious:=bool(data.state.get("gLock",false))
        var breaks:=int(data.state.get("broken",0))
        if unconscious!=last_g_lock:
            messages.append([elapsed,"飞行员因过载失去意识" if unconscious else "飞行员恢复意识",
                C.DANGER if unconscious else C.GOOD,"consciousness",1])
        if last_broken>=0 and breaks>last_broken and not data.events.any(func(e):return e.key in ["breakup","separation","shedding"]):
            var msg:="结构损伤    %d 处连接失效"%breaks
            if not messages.is_empty() and messages.back()[3]=="damage":messages.pop_back()
            messages.append([elapsed,msg,C.WARN,"damage",1])
        last_broken=breaks
        last_g_lock=unconscious
        for event in data.events:
            if event.has("seq"):
                if int(event.seq)<=last_sequence:continue
                last_sequence=int(event.seq)
            elif int(event.tick)<previous:continue
            var hit:bool=event.key in ["direct","proximity"]
            var mine:bool=event.actor==data.slot
            var threat:bool=hit and event.target==data.slot
            var critical:bool=event.key in ["lightning_contact","separation","fire","impact","structural_loss","breakup","water_breakup","strut_loss","store_break","store_strike","eject","seat_failed","crew_lost","device_failed","fuel_starvation"]
            if not threat and not (mine and (hit or critical or event.key in ["shedding","failure","ingestion","ditched","water","collision","structure","bridge","railway","fitting","mount_lost","inert_contact","power_loss","motor_loss"])):continue
            var condition:=int(options.get("feedback_condition",0))
            if condition==1 and not (threat or (mine and not hit)):continue
            if condition==2 and not (mine and hit):continue
            if condition==3 and not (mine and critical):continue
            var part:=int(event.part)
            if event.key=="mount_lost":part+=24
            var own_hit:=hit and mine and not threat
            var ink:=C.GOOD if own_hit else C.DANGER if threat or critical else C.WARN
            var note:String=preload("res://flight_history.gd").EVENTS.get(event.key,"机体受损")
            if event.key in ["collision","water"]:note=preload("res://flight_history.gd").describe(event,int(data.slot))
            if hit:
                var work:=float(event.get("workJ",-1.))
                var subject:="对方" if own_hit else "本机"
                if event.key=="proximity":
                    note=subject+("附近爆炸  ·  未记录接触" if work==0. else "附近爆炸")
                else:note="直接命中" if own_hit else "本机受击"
                if work>0.:note+="  %.1f kJ"%(work*.001)
            var level:=int(options.get("feedback_level",1))
            if level>0 and event.has("received"):
                var details:=preload("res://flight_history.gd").receipt(event,data)
                if not details.is_empty():note+="  "+str(details.summary)
            elif level>0 and part>=0 and event.key not in ["ingestion","ditched","proximity"]:
                note+="  "+VIEW.label(part,preload("res://flight_history.gd").receiver_model(event,data))
            if level>1:
                if not own_hit:note+="   整机 %.1f %%"%(100.*data.state.get("integrity",1.))
                note=preload("res://flight_history.gd").event_stamp(event,float(data.get("hz",120.)))+"   "+note
            var key:="%s/%d/%s"%[event.key,part,str(mine)]
            if not messages.is_empty() and messages[-1][3]==key and elapsed-messages[-1][0]<.5:
                var amount:=1+int(messages[-1][4])
                messages[-1]=[elapsed,note+"  ×%d"%amount,ink,key,amount]
            else:messages.append([elapsed,note,ink,key,1])
        while messages.size()>3 or (not messages.is_empty() and elapsed-messages.front()[0]>options.get("feedback_life",4)):messages.pop_front()
    else:messages.clear()
    previous=int(data.tick)
    queue_redraw()

func _label(text:String,where_:Vector2,col:Color,px:=16)->void:
    text=C.UI.text(text)
    var font:=C.font(1)
    var width:=minf(size.x-18.,ceilf(font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)+26.)
    var height:=float(px+14)
    var start:=(where_-Vector2(width*.5,height-6.)).clamp(Vector2(8.,8.),size-Vector2(width+8.,height+10.))
    var region:=Rect2(start,Vector2(width,height))
    var step:=height+3.
    var found:=false
    for i in 13:
        region.position.y=start.y+step*float((i+1)/2)*(-1. if i%2 else 1.)
        if region.position.y<5. or region.end.y>=size.y-6.:continue
        if _overlap(region)==0. and not occupied.any(func(box):return box.intersects(region)):
            found=true
            break
    if not found:return
    occupied.append(region)
    draw_rect(region,C.FLOATING)
    draw_rect(Rect2(region.position,Vector2(3.,height)),col)
    draw_string(font,region.position+Vector2(13.,height*.5+px*.36),text,HORIZONTAL_ALIGNMENT_LEFT,int(width-20.),px,C.INK)

# The event belongs to this object, not to the carrier or current
# camera subject. Old recordings have velocity but no reliable G or track.
const TRACK_NAMES:={
    "acquiring":["捕获中","捕獲中","Acquiring","Acquisition","Suche","捕捉中","포착 중","Захват","Captando"],
    "tracking":["跟踪","跟蹤","Tracking","Suivi","Verfolgung","追尾","추적","Слежение","Seguimiento"],
    "interrupted":["暂失","暫失","Interrupted","Interrompu","Aussetzer","中断","중단","Прервано","Interrumpido"],
    "diverted":["受扰","受擾","Diverted","Dévié","Abgelenkt","妨害","교란","Помехи","Desviado"],
    "offline":["离线","離線","Offline","Hors ligne","Inaktiv","停止","오프라인","Откл.","Inactivo"],
    "lost":["迷失","迷失","Lost","Perdu","Verloren","消失","소실","Потеря","Perdido"],
    "test":["试验","試驗","Test","Essai","Test","試験","시험","Тест","Prueba"],
    "unknown":["未记录","未記錄","No data","Inconnu","Unbekannt","記録なし","미기록","Нет данных","Sin datos"]}

static func object_info(item:Dictionary,range_m:float,units_for:String)->Dictionary:
    var status:=str(item.get("trackState","unknown"))
    if not TRACK_NAMES.has(status):status="unknown"
    var lang:=maxi(0,NAMES.LOCALES.find(NAMES.locale)-1)
    var alt:float=item.position[2]
    var speed:=Vector3(item.velocity[0],item.velocity[1],item.velocity[2]).length()
    var sample:Variant=item.get("loadG")
    var g:=float(sample) if sample is int or sample is float else -1.
    var load_text:="%.2f g"%g if is_finite(g) and g>=0. else "— g"
    var distance:="%.1f km"%(range_m*.001) if range_m>=1000. else "%d m"%roundi(range_m)
    var metrics:=PackedStringArray([SPD.format_speed(speed,units_for),
        ("高 " if NAMES.locale.begins_with("zh") else "ALT ")+"%d m"%roundi(alt),
        ("距 " if NAMES.locale.begins_with("zh") else "DST ")+distance,load_text])
    var label:String=TRACK_NAMES[status][lang]
    if status=="tracking":
        var source:String=item.get("signalSource","")
        var names:Dictionary={"carrier":"载机航迹","active":"自主回波","illumination":"外部照射","infrared":"红外","imaging":"成像红外"}
        if names.has(source):
            if NAMES.locale=="zh_CN":label+=" · "+str(names[source])
            elif NAMES.locale=="zh_TW":label+=" · "+preload("res://zh_script.gd").convert(names[source],"zh_TW")
            elif NAMES.locale=="en":label+=" · "+source
    if status in ["lost","interrupted"]:
        var gap:String=item.get("signalGap","")
        var reasons:={"illumination":"外照中断","view":"视场外","terrain":"地形遮挡","contrast":"信号弱","aperture":"光路遮断"}
        if reasons.has(gap):label+=" · "+C.UI.text(reasons[gap])
    return {"metrics":"   ".join(metrics),"status":status,"label":label}

func _track_symbol(at:Vector2,status:String)->void:
    var live:=status=="tracking"
    var broken:=status in ["lost","offline"]
    var ink:=C.TEAL if live else C.DANGER if broken else C.MUTED if status in ["unknown","test"] else C.WARN
    if broken:
        draw_arc(at,6.,0.,TAU,22,ink,1.5,true)
        draw_line(at+Vector2(-5.,5.),at+Vector2(5.,-5.),ink,1.6,true)
        return
    for i in 4:
        var start:=PI*.5*i+.21
        draw_arc(at,6.2,start,start+PI*.5-.42,7,ink,1.45,true)
    if live:draw_circle(at,2.6,ink)
    elif status=="diverted":
        draw_line(at-Vector2(3.,-2.),at+Vector2(3.,-2.),ink,1.5,true)
        draw_circle(at+Vector2(3.,-2.),1.8,ink)
    elif status!="acquiring":draw_line(at-Vector2(3.,0.),at+Vector2(3.,0.),ink,1.6,true)

func _marker(pos:Vector2,delta:Vector2,inside:bool,title:String,range_m:float,alt:float,speed:float,friend_:bool,object_:bool,ident:="",bounds:=Rect2(),aircraft:Dictionary={})->void:
    title=C.UI.text(title)
    var hue:=C.WARN if object_ else C.PALE if friend_ else C.DANGER
    var fields:=PackedStringArray()
    var f:int=options.marker_fields
    var is_round:=object_ and int(aircraft.get("type",0)) not in [0,1,8,9,36] and not NAMES.TANK_TYPES.has(int(aircraft.get("type",0))) and int(aircraft.get("attached",-1))<0
    var details:Dictionary=object_info(aircraft,range_m,str(frame.own.id)) if is_round else {}
    if f&1:fields.append(title)
    if not is_round and (f&2):fields.append("%.1f km"%(range_m*.001) if range_m>=980. else "%d m"%roundi(range_m))
    if not object_:
        if f&4:fields.append("%d m"%roundi(alt))
        if f&8:fields.append(SPD.format_speed(speed,str(frame.own.id)))
        if f&16:
            if aircraft.has("nz"):fields.append("%+.2f g"%aircraft.nz)
            elif preview:fields.append("+1.00 g")
    if inside:
        if not options.labels:return
        var icons:=[]
        if not object_ and (not aircraft.is_empty() or preview):
            var model:=str(aircraft.get("id",frame.get("id","")))
            if f&32 and not model.is_empty():
                var path:=preload("res://components/registry.gd").plan(model)
                if not SILHOUETTE.cache.has(model) and not path.is_empty():SILHOUETTE.cache[model]=load(path)
                if SILHOUETTE.cache.has(model):
                    var status:={"health":aircraft.get("integrity",1.)}
                    if aircraft.has("end"):
                        var parts:={}
                        for member in aircraft.get("damage",[]):parts[int(member.id)]=member
                        status=VIEW.overall({"own":aircraft,"state":{}},parts)
                    icons.append([SILHOUETTE.cache[model],VIEW.tint(status),31.])
            if f&64:
                var people:Array=aircraft.get("state",{}).get("crew",[])
                if not people.is_empty():
                    var pilot:Dictionary=people[0]
                    icons.append([CREW_ICON.PILOT,VIEW.OK if CREW_ICON.inactive(pilot) else CREW_ICON.tone(pilot),19.])
                elif aircraft.has("pilotState") or preview:
                    var code:=int(aircraft.get("pilotState",0))
                    icons.append([CREW_ICON.PILOT,VIEW.OK if code==0 else C.WARN if code==1 else C.DANGER,19.])
        if not fields.is_empty() or not icons.is_empty() or is_round:
            var area:=bounds if bounds.has_area() else Rect2(pos,Vector2.ZERO)
            _callout("  ".join(fields),pos,hue,ident,area,icons,details)
        else:draw_arc(pos,4.,0.,TAU,20,Color(hue,.88),1.25,true)
        return
    if not options.edges:return
    var v:=delta.normalized() if delta.length_squared()>.0001 else Vector2.DOWN
    var safe:=size*.5-Vector2(48.,88.)
    var center:=size*.5+v*minf(safe.x/maxf(.0001,absf(v.x)),safe.y/maxf(.0001,absf(v.y)))
    var t:=v.orthogonal()
    var arrow:=PackedVector2Array([center+v*13.,center-v*9.+t*8.,center-v*5.,center-v*9.-t*8.])
    draw_colored_polygon(arrow,Color(hue,.93))
    arrow.append(arrow[0])
    draw_polyline(arrow,Color("06101aa0"),1.5,true)
    if is_round:fields.append(details.metrics+"   "+details.label)
    if options.edge_detail and not fields.is_empty():_label("   ".join(fields),center-v*58.+Vector2(0.,6),hue,13)

func _draw()->void:
    if options.is_empty():return
    occupied.clear()
    silhouettes.clear()
    top_line=24.
    cycle+=1
    if cycle%90==0:
        for id in last_positions.keys():
            if cycle-last_positions[id][1]>90:last_positions.erase(id)
    if preview:
        var preview_box:=Rect2(size*Vector2(.115,.325),size*Vector2(.79,.32))
        silhouettes.append(preview_box)
        var hide_friend:bool=int(options.label_filter)==1
        var hide_enemy:bool=int(options.label_filter)==2
        if not hide_friend:_marker(size*Vector2(.557,.304),Vector2.UP,true,NAMES.title(frame.id,options.naming),1784.,2610.,197.,true,false)
        if not hide_enemy:_marker(Vector2.ZERO,Vector2(1.,-.322),false,"目标 02",5040.,3230.,229.,false,false)
        if options.get("own_marker",true):_marker(size*Vector2(.5,.53),Vector2.ZERO,true,"本机  "+NAMES.title(frame.id,options.naming),0.,1780.,142.,true,false,"preview",preview_box)
        if options.feedback:
            var sample:String=["本机受损","本机受损  右外翼","03:10.125   本机受损  右外翼   整机 93.5 %"][int(options.get("feedback_level",1))]
            _toast(sample,C.WARN)
        return
    if not is_instance_valid(scene) or frame.is_empty() or scene.observer.photo:return
    var to_local:=get_global_transform_with_canvas().affine_inverse()
    for panel in get_tree().get_nodes_in_group("flight_overlay_panels"):
        if panel is Control and panel.is_visible_in_tree():
            var relative:Transform2D=to_local*panel.get_global_transform_with_canvas()
            occupied.append((relative*Rect2(Vector2.ZERO,panel.size)).grow(5.))
    var where_:int=options.get("feedback_view",0)
    if where_==0 or (where_==1 and not scene.camera.inside()):
        _draw_alerts(options.feedback)
        if options.feedback:
            for message in messages:_toast(message[1],message[2])
    if not (options.labels or options.edges):return
    var eye:Camera3D=scene.camera
    if (options.label_view==1 and not eye.inside()) or (options.label_view==2 and eye.inside()):return
    var world_size:=eye.get_viewport().get_visible_rect().size
    var extents:=_exclusion(eye,world_size)
    var visible_rect:=Rect2(Vector2(24.,31.),size-Vector2(48.,101.))
    var sheets:=[frame.peers,frame.objects]
    if options.get("own_marker",true) and int(frame.own.end)!=6:
        if eye.inside() and scene.target<0:
            if options.labels and int(options.label_filter)!=1:
                _label(("A01  " if frame.get("allAI",false) else "本机  ")+NAMES.title(frame.own.id,options.naming),Vector2(size.x*.5,36.),C.TEAL,15)
        else:sheets.push_front([frame.own])
    for sheet in sheets:
        for other in sheet:
            var projectile:bool=not other.has("slot")
            if projectile and (not options.label_objects or other.type<2):continue
            var friendly:bool=other.owner==frame.slot if projectile else other.team==frame.own.team
            if projectile:
                for peer in frame.peers:
                    if peer.slot==other.owner:friendly=peer.team==frame.own.team
            if (options.label_filter==1 and friendly) or (options.label_filter==2 and not friendly):continue
            var own:bool=not projectile and other.slot==frame.slot
            if not projectile and not own and options.only_tracks and not frame.state.tracks.any(func(track):return track.id==other.slot):continue
            var point:Vector3=scene.geo.local(other.position)
            var d:=eye.position.distance_to(point)
            if d>float(options.label_distance)*1000. or d<2.5:continue
            var dir:=eye.global_transform.affine_inverse()*point
            var pos:=eye.unproject_position(point)*size/world_size if dir.z<-.001 else Vector2.ZERO
            var title:=NAMES.title(NAMES.STORES[int(other.type)] if projectile else other.id,options.naming)
            if frame.get("allAI",false) and not projectile:
                title=preload("res://mission_roster.gd").call_sign(frame,other)+"  "+title
            elif own:title="本机  "+title
            var speed:=Vector3(other.velocity[0],other.velocity[1],other.velocity[2]).length()
            var id:="obj"+str(other.get("id",-1)) if projectile else "air"+str(int(other.slot))
            _marker(pos,Vector2(dir.x,-dir.y),dir.z<-.001 and visible_rect.has_point(pos),title,d,other.position[2],speed,friendly,projectile,
                id,extents.get(id if projectile else int(other.slot),Rect2(pos,Vector2.ZERO)),
                frame.own.merged({"state":frame.state,"nz":frame.state.nz}) if own else other)

var last_stages:Array=[]
var last_reason:=""
var last_pressure:=1.
var critical:Array=[]
var top_line:=24.

func announce(text:String,color:Color=C.PALE,seconds:=4.)->void:
    for row in critical:
        if row[1]==text:
            row[0]=elapsed+seconds
            return
    critical.append([elapsed+seconds,text,color])
    if critical.size()>4:critical.pop_front()
    queue_redraw()

func _alerts(data:Dictionary)->void:
    var s:Dictionary=data.state
    var p:Dictionary=data.own
    var aircraft:Array=s.engines
    var loss:=VIEW.control_loss(p,s)
    var pressure:=maxf(s.pressure[0],s.pressure[1])
    if last_stages.size()==aircraft.size() and int(p.end)==0 and not s.wow:
        var stopped:=0
        var reason:=""
        var engine:=""
        for i in aircraft.size():
            var motor:Dictionary=aircraft[i]
            if last_stages[i]==3 and motor.stage!=3:
                stopped+=1
                engine=preload("res://aircraft_inventory.gd").engine_name(str(p.id),i)
                reason=["","电源异常","油门未回慢车","供油中断","发动机损伤","启动超时","等待启动机"][int(motor.inhibit)]
                if reason.is_empty():reason="转速下降"
            elif last_stages[i]!=3 and motor.stage==3:
                announce(preload("res://aircraft_inventory.gd").engine_name(str(p.id),i)+" · 恢复运转",C.GOOD)
        if stopped:
            var source:=engine if stopped==1 else "%d 台发动机"%stopped
            announce(source+" · 熄火  ·  "+reason,C.DANGER,7.)
        if last_pressure<.48 and pressure>=.48 and loss.is_empty():
            announce("液压回升  ·  检查舵面响应",C.GOOD)
    if loss!=last_reason and not loss.is_empty():announce("失控  ·  "+loss,C.DANGER,9.)
    last_reason=loss
    last_stages=aircraft.map(func(engine):return int(engine.stage))
    last_pressure=pressure
    critical=critical.filter(func(row):return row[0]>elapsed)

func _toast(note:String,color:Color,bar:float=-1.)->void:
    note=C.UI.text(note)
    var font:=C.font()
    var w:=minf(size.x-48.,ceilf(font.get_string_size(note,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x)+34.)
    var rect:=Rect2(23.,top_line,w,33.)
    for other in occupied:
        if rect.intersects(other):
            top_line=other.end.y+5.
            rect.position.y=top_line
    occupied.append(rect)
    draw_rect(rect,C.FLOATING)
    draw_rect(Rect2(rect.position,Vector2(3.,33.)),color)
    draw_string(font,rect.position+Vector2(15,22),note,HORIZONTAL_ALIGNMENT_LEFT,int(w-23),16,C.INK)
    if bar>=0.:draw_rect(Rect2(rect.position+Vector2(0,31),Vector2(w*bar,2)),color)
    top_line+=37.

func _draw_alerts(show_feedback:bool)->void:
    if not show_feedback:return
    if int(frame.own.end)==0 and not frame.state.wow:
        if not last_reason.is_empty():_toast("失控  ·  "+last_reason,C.DANGER)
        elif last_pressure<.48 and not frame.own.get("escape",{}).get("launched",false):
            var depleted:=last_pressure<.055
            var line:="双路液压失压" if depleted else "双路液压低"
            _toast(line+"    %.0f / %.0f %%"%[frame.state.pressure[0]*100.,frame.state.pressure[1]*100.],C.DANGER if depleted else C.WARN)
        for engine in frame.state.engines:
            if engine.inhibit==2 and engine.run:
                _toast("重启受阻  ·  油门未回慢车",C.WARN)
                break
    for row in critical:
        _toast(row[1],row[2])

var last_positions:Dictionary={}
var silhouettes:Array[Rect2]=[]
var cycle:int=0
var sky:=Vector2.UP
var horizon:=0.

func _exclusion(eye:Camera3D,screen:Vector2)->Dictionary:
    var up:Vector3=eye.global_basis.inverse()*Vector3.UP
    sky=Vector2(up.x,-up.y)
    horizon=up.z*size.y*.5/tan(deg_to_rad(eye.fov)*.5)
    var result:Dictionary={}
    for slot in scene.aircraft:
        var rig=scene.aircraft[slot]
        if not is_instance_valid(rig) or not rig.visible or (eye.inside() and rig==scene.ownship):continue
        var dims:Array=rig.asset.get_meta("extent",[])
        if dims.size()!=2 or eye.is_position_behind(rig.global_position):continue
        var bounds:=Rect2(eye.unproject_position(rig.global_position)*size/screen,Vector2.ZERO)
        for bit in 8:
            var local:=Vector3(dims[bit&1][0],dims[(bit>>1)&1][1],dims[(bit>>2)&1][2])
            var point:Vector3=rig.to_global(local)
            if not eye.is_position_behind(point):bounds=bounds.expand(eye.unproject_position(point)*size/screen)
        bounds=bounds.grow(7.)
        result[slot]=bounds
        silhouettes.append(bounds)
    # Project only close stores. The streamed motor flame is not part of
    # the mesh envelope. Long, finned shapes need more room than a dot.
    if options.label_objects and is_instance_valid(scene.fx):
        for id in scene.fx.sources:
            var item:Node3D=scene.fx.sources[id]
            if not is_instance_valid(item) or not item.visible or eye.is_position_behind(item.global_position):continue
            if eye.global_position.distance_squared_to(item.global_position)>22500.:continue
            var box:=_object_box(item)
            if not box.has_volume():continue
            var bounds:=Rect2(eye.unproject_position(item.global_position)*size/screen,Vector2.ZERO)
            for bit in 8:
                var point:=item.to_global(box.get_endpoint(bit))
                if not eye.is_position_behind(point):bounds=bounds.expand(eye.unproject_position(point)*size/screen)
            bounds=bounds.grow(5.)
            result["obj"+str(int(id))]=bounds
            silhouettes.append(bounds)
    return result

static func _object_box(node:Node3D)->AABB:
    if node.has_meta("marker_bounds"):return node.get_meta("marker_bounds")
    var local:=node.global_transform.affine_inverse()
    var box:=AABB()
    for shell:MeshInstance3D in node.get_meta("shells",[]):
        if not is_instance_valid(shell) or shell.mesh==null:continue
        var bounds:AABB=(local*shell.global_transform)*shell.get_aabb()
        box=bounds if not box.has_volume() else box.merge(bounds)
    node.set_meta("marker_bounds",box)
    return box

# Separating axes for a finite leader segment and the label/airframe box.
func _crosses(rect:Rect2,first:Vector2,last:Vector2)->bool:
    var half:=(last-first)*.5
    var d:=(last+first)*.5-rect.get_center()
    var reach:=rect.size*.5+Vector2(4.,4.)
    return absf(d.x)<=reach.x+absf(half.x) and absf(d.y)<=reach.y+absf(half.y) and absf(d.cross(half))<=reach.dot(half.orthogonal().abs())

func _overlap(area:Rect2)->float:
    var overlap:=0.
    for other in silhouettes:
        overlap+=area.intersection(other).get_area()
    return overlap

func _callout(text:String,pos:Vector2,tint:Color,ident:String,box:Rect2,icons:Array=[],details:Dictionary={})->void:
    var font:=C.font(0)
    var px:=14
    var badge_width:=0.
    for badge in icons:badge_width+=float(badge[2])+5.
    var w:=minf(maxf(size.x*.4,badge_width+24.),ceilf(font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)+19.+badge_width)
    var detail_px:=13
    var telemetry:=not details.is_empty()
    var has_title:=not text.is_empty()
    if telemetry:
        var detail_font:=C.font(2)
        var limit_width:=maxf(88.,size.x-42.)
        for candidate in [13,12,11,10]:
            detail_px=candidate
            var needed:=ceilf(detail_font.get_string_size(details.metrics,HORIZONTAL_ALIGNMENT_LEFT,-1,detail_px).x)+22.
            if has_title:
                needed=maxf(needed,font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x+font.get_string_size(details.label,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x+54.)
            else:needed+=font.get_string_size(details.label,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x+29.
            w=minf(limit_width,needed)
            if needed<=limit_width:break
    var dimensions:=Vector2(w,44. if telemetry and has_title else 23.)
    var previous_:Array=last_positions.get(ident,[])
    var tracked:bool=not previous_.is_empty() and cycle-previous_[1]<=1
    var start:Vector2=previous_[0] if tracked else pos
    var best:=INF
    var selected:=Rect2()
    var key:=-1
    var half:=dimensions*.5
    var limit:=size-Vector2(18.,87.)-dimensions
    for i in 32:
        var direction:=Vector2.UP.rotated(PI*.25*(i%8))
        var reach:=Vector2(maxf(52.,box.size.x*.5+half.x+28.),maxf(49.,box.size.y*.5+half.y+24.))
        if i>=8:reach+=Vector2(67.,58.)
        if i>=16:reach=size
        var proposed:=box.get_center()+direction.sign()*reach-half
        if absf(direction.x)<.01:proposed.x=pos.x-half.x
        if absf(direction.y)<.01:proposed.y=pos.y-half.y
        if i>=24:
            proposed.x=pos.x-half.x+(-1. if i%2==0 else 1.)*(.72*w if i<28 else w*1.23)
            proposed.y=box.position.y-57. if (i/2)%2==0 else box.end.y+34.
        var area:=Rect2(proposed.clamp(Vector2(18.,16.),limit),dimensions)
        if occupied.any(func(rect):return rect.intersects(area.grow(3.))):continue
        # First avoid aircraft. Where a clear sky candidate exists, prefer it
        # to a ground label. The horizon follows camera pitch and roll.
        var height:float=sky.dot(area.get_center()-size*.5)-horizon
        var penalty:=_overlap(area)*1.e4
        if height<sky.abs().dot(half):penalty+=size.x*.42
        var target:=pos.clamp(area.position,area.end)
        for obstacle in silhouettes:
            if obstacle.has_point(pos):continue
            if _crosses(obstacle,pos,target):penalty+=size.x*.8
        for other in occupied:
            if _crosses(other,pos,target):penalty+=size.x*.5
        penalty+=pos.distance_to(area.get_center())+start.distance_to(area.position)*.32
        if tracked and previous_[2]==i:penalty-=31.
        if penalty<best:
            selected=area
            best=penalty
            key=i
    if key<0:return
    if tracked:
        var smooth:=Rect2(start.lerp(selected.position,1.-exp(-get_process_delta_time()*17.)),dimensions)
        if _overlap(smooth)<=_overlap(selected) and not occupied.any(func(r):return smooth.intersects(r)):
            selected=smooth
    selected.position=selected.position.round()
    if not ident.is_empty():last_positions[ident]=[selected.position,cycle,key]
    occupied.append(selected)
    var end:=pos.clamp(selected.position,selected.end)
    var delta:=end-pos
    var radius:=minf(5.,delta.length()*.35)
    var anchor:=pos+delta.normalized()*radius
    var line:=Color(tint,.68)
    draw_line(anchor,end,Color("080e1759"),2.,true)
    draw_line(anchor,end,line,1.,true)
    draw_arc(pos,4.,0.,TAU,20,Color("08111abf"),2.6,true)
    draw_arc(pos,4.,0.,TAU,20,tint,1.35,true)
    draw_rect(selected,C.FLOATING)
    draw_rect(Rect2(selected.position,Vector2(2.,dimensions.y)),tint)
    if telemetry:
        var label_w:=ceilf(font.get_string_size(details.label,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x)
        var x_status:=selected.end.x-label_w-10.
        _track_symbol(Vector2(x_status-12.,selected.position.y+12.),details.status)
        draw_string(font,Vector2(x_status,selected.position.y+17.),details.label,HORIZONTAL_ALIGNMENT_LEFT,-1,13,C.INK)
        if has_title:
            draw_string(font,selected.position+Vector2(10.,17.),text,HORIZONTAL_ALIGNMENT_LEFT,int(w-label_w-42.),px,C.INK)
        draw_string(C.font(2),selected.position+Vector2(10.,36. if has_title else 17.),details.metrics,
            HORIZONTAL_ALIGNMENT_LEFT,int(w-18.-(0. if has_title else label_w+28.)),detail_px,C.INK)
        return
    var x:=selected.position.x+8.
    for badge in icons:
        var texture:Texture2D=badge[0]
        var space:=float(badge[2])
        var dim:=texture.get_size()
        dim*=minf(space/dim.x,19./dim.y)
        draw_texture_rect(texture,Rect2(Vector2(x+(space-dim.x)*.5,selected.position.y+(23.-dim.y)*.5),dim),false,badge[1])
        x+=space+5.
    draw_string(font,Vector2(x+2.,selected.position.y+16.5),text,HORIZONTAL_ALIGNMENT_LEFT,int(w-15.-badge_width),px,C.INK)
