# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const NAMES=preload("res://designations.gd")
const VIEW=preload("res://inspection.gd")
var options:Dictionary
var frame:Dictionary={}
var scene:Node
var elapsed:=0.
var messages:Array=[]
var previous:=-1
var last_sequence:=-1
var preview:=false
var occupied:Array=[]

func _ready()->void:
    mouse_filter=MOUSE_FILTER_IGNORE

func sync(data:Dictionary,world:Node,settings:Dictionary)->void:
    options=settings
    frame=data
    scene=world
    elapsed=float(data.tick)/120.
    if int(data.tick)<previous:
        messages.clear()
        last_sequence=-1
    if options.get("feedback",false):
        for event in data.events:
            if event.has("seq"):
                if int(event.seq)<=last_sequence:continue
                last_sequence=int(event.seq)
            elif int(event.tick)<previous:continue
            var hit:bool=event.key in ["direct","proximity"]
            var mine:bool=event.actor==data.slot
            var threat:bool=hit and event.target==data.slot
            var critical:bool=event.key in ["separation","fire","impact","structural_loss","breakup","water_breakup","strut_loss","eject","seat_failed","crew_lost","device_failed","fuel_starvation"]
            if not threat and not (mine and (hit or critical or event.key in ["shedding","failure","ingestion","ditched","water","collision","structure","bridge","mount_lost","inert_contact","power_loss","motor_loss"])):continue
            var condition:=int(options.get("feedback_condition",0))
            if condition==1 and not (threat or (mine and not hit)):continue
            if condition==2 and not (mine and hit):continue
            if condition==3 and not (mine and critical):continue
            var part:=int(event.part)
            if event.key=="mount_lost":part+=24
            var own_hit:=hit and mine and not threat
            var ink:=C.GOOD if own_hit else C.DANGER if threat or critical else C.WARN
            var note:String=preload("res://flight_history.gd").EVENTS.get(event.key,"机体受损")
            if hit:note="命中" if own_hit else "本机受损"
            var level:=int(options.get("feedback_level",1))
            if level>0 and part>=0 and not event.key in ["ingestion","ditched"]:
                note+="  "+VIEW.label(part,data.own.id if not own_hit else "")
            if level>1:
                if not own_hit:note+="   整机 %.1f %%"%(100.*data.state.get("integrity",1.))
                note=preload("res://flight_history.gd").event_stamp(event)+"   "+note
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
    var font:=C.font(1)
    var bounds:=font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px)
    var start:=(where_-Vector2(bounds.x*.5,0.)).clamp(Vector2(7,22.),size-Vector2(bounds.x+7.,34.))
    for i in 4:
        var region:=Rect2(start-Vector2(0.,bounds.y),bounds)
        if not occupied.any(func(box):return box.intersects(region)):break
        start.y-=bounds.y+2.
    if start.y<18.:return
    occupied.append(Rect2(start-Vector2(0.,bounds.y),bounds))
    draw_string_outline(font,start,text,HORIZONTAL_ALIGNMENT_LEFT,-1,px,4,Color("05111bd1"))
    draw_string(font,start,text,HORIZONTAL_ALIGNMENT_LEFT,-1,px,col)

func _marker(pos:Vector2,delta:Vector2,inside:bool,title:String,range_m:float,alt:float,speed:float,friend_:bool,object_:bool)->void:
    var hue:=Color("ffe882") if object_ else Color("84dfff") if friend_ else Color("ff918d")
    var fields:=PackedStringArray()
    var f:int=options.marker_fields
    if f&1:fields.append(title)
    if f&2:fields.append("%.1f km"%(range_m*.001) if range_m>=980. else "%d m"%roundi(range_m))
    if not object_:
        if f&4:fields.append("%d m"%roundi(alt))
        if f&8:fields.append("%d km/h"%roundi(speed*3.6))
    if inside:
        if not options.labels:return
        draw_arc(pos,10.,0.,TAU,24,Color("06101abb"),3.6,true)
        draw_arc(pos,10.,0.,TAU,24,hue,1.6,true)
        draw_line(pos+Vector2(0,-11),pos+Vector2(0,-17),hue,1.6,true)
        if not fields.is_empty():_label("   ".join(fields),pos+Vector2(0.,-24.),hue)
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
    if options.edge_detail and not fields.is_empty():_label("   ".join(fields),center-v*58.+Vector2(0.,6),hue,15)

func _feedback_at(i:int)->Vector2:
    var position_:int=options.get("feedback_position",0)
    var p:Vector2=[Vector2(size.x*.5,106.),Vector2(240.,106.),Vector2(size.x-240.,106.),Vector2(size.x*.5,size.y-190.)][position_]
    return p+Vector2(0.,i*27.)

func _draw()->void:
    if options.is_empty():return
    occupied.clear()
    if preview:
        var hide_friend:bool=int(options.label_filter)==1
        var hide_enemy:bool=int(options.label_filter)==2
        if not hide_friend:_marker(size*Vector2(.557,.304),Vector2.UP,true,NAMES.title(frame.id,options.naming),1784.,2610.,197.,true,false)
        if not hide_enemy:_marker(Vector2.ZERO,Vector2(1.,-.322),false,"目标 02",5040.,3230.,229.,false,false)
        if options.get("own_marker",true):_marker(size*Vector2(.5,.53),Vector2.ZERO,true,"本机  "+frame.id,0.,1780.,142.,true,false)
        if options.feedback:
            var sample:String=["本机受损","本机受损  右外翼","03:10.125   本机受损  右外翼   整机 93.5 %"][int(options.get("feedback_level",1))]
            _label(sample,_feedback_at(0),C.WARN,18)
        return
    if not is_instance_valid(scene) or frame.is_empty() or scene.observer.photo:return
    if options.feedback:
        for i in messages.size():
            var message:Array=messages[i]
            _label(message[1],_feedback_at(i),message[2],18)
    if not (options.labels or options.edges):return
    var eye:Camera3D=scene.camera
    if (options.label_view==1 and not eye.inside()) or (options.label_view==2 and eye.inside()):return
    var world_size:=eye.get_viewport().get_visible_rect().size
    var visible_rect:=Rect2(Vector2(24.,31.),size-Vector2(48.,101.))
    var sheets:=[frame.peers,frame.objects]
    if options.get("own_marker",true) and int(frame.own.end)!=6:
        if eye.inside() and scene.target<0:
            if options.labels and int(options.label_filter)!=1:
                _label("本机  "+NAMES.title(frame.own.id,options.naming),Vector2(size.x*.5,36.),Color("84dfff"),15)
        else:sheets.append([frame.own])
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
            if own:title="本机  "+title
            var speed:=Vector3(other.velocity[0],other.velocity[1],other.velocity[2]).length()
            _marker(pos,Vector2(dir.x,-dir.y),dir.z<-.001 and visible_rect.has_point(pos),title,d,other.position[2],speed,friendly,projectile)
