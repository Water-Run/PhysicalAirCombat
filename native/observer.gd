# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Presentation identity and pilot control are independent. Only entities in
## an authorized snapshot can be observed. Keys outlive changes in list order.
const C=preload("res://carbon.gd")
const RIG=preload("res://rig.gd")
const LABEL=preload("res://designations.gd")
const GEO=preload("res://geo.gd")
var config:Dictionary={}
var current:="own"
var previous:="own"
var station:=0
var last_station:=0
var photo:=false
var anchor:Array=[]
var orientation:=Vector2.ZERO
var bank:=0.
var held:Dictionary={}
var speed:=95.
var last_packet:Dictionary={}
var carrier:=RIG.new()
var menu:Control
var mode:=0

func reset()->void:
    close_list()
    photo=false
    held.clear()
    anchor.clear()
    current="own"
    previous="own"
    station=0
    last_station=0
    last_packet={}

func options(frame:Dictionary)->Array:
    var list:Array=[]
    if frame.is_empty():return list
    for p in [frame.own]+frame.peers:
        var pilot:bool=p.slot==frame.slot
        var escape:Dictionary=p.get("escape",{})
        if escape.get("launched",false) and escape.has("person"):
            list.append({"key":"pilot"+str(int(p.slot)),"name":"离机飞行员    "+LABEL.short_name(p.id)+"    #"+str(int(p.slot)+1),
                "slot":int(p.slot),"kind":"crew","p":{"position":escape.person,"velocity":escape.get("speed",[0.,0.,0.])}})
        if int(p.end)==6 and (not pilot or survivor(frame).is_empty()):continue
        var key:="own" if pilot else "a"+str(int(p.slot))
        var prefix:="本机" if pilot else ("友机" if p.team==frame.own.team else "其他飞机")
        var suffix:="    #"+str(int(p.slot)+1)
        if frame.get("allAI",false):
            prefix=preload("res://mission_roster.gd").call_sign(frame,p)
            suffix=""
        if escape.get("launched",false):prefix="原机身" if int(p.end)!=6 else "机身残件"
        var name:=LABEL.title(p.id,int(config.get("naming",2)))
        list.append({"key":key,"name":prefix+"    "+name+suffix,"slot":int(p.slot),"kind":"aircraft","p":p})
        if not config.get("observe_attached",false):continue
        for i in p.mounts.size():
            var m:Array=p.mounts[i]
            if m[0]<=0 or m[1]>=2:continue
            list.append({"key":key+"/"+str(i),"kind":"store","p":p,"index":i,"slot":int(p.slot),
                "name":"挂架    %s  /  %02d   %s"%[LABEL.short_name(p.id),i+1,LABEL.store_title(int(m[0]),true)]})
    if config.get("observe_objects",true):
        for o in frame.objects:
            if int(o.type)<2:continue
            list.append({"key":"o"+str(int(o.id)),"kind":"object","p":o,
                "name":"离架    %s   #%d"%[LABEL.store_title(int(o.type)),o.id]})
    if config.get("observe_fragments",false):
        for o in frame.debris:
            if o.get("mass",0.)<12.:continue
            list.append({"key":"d"+str(int(o.serial)),"kind":"debris","p":o,
                "name":"残件    #%d   %.0f kg"%[o.serial,o.mass]})
    return list

func _find(rows:Array,id:String)->int:
    for i in rows.size():
        if rows[i].key==id:return i
    return -1

# A seat is an eye within the controlled aircraft, never a new
# observation target. Keep F1 history independent of F2/F3 history.
func seats(frame:Dictionary)->Array:
    var out:Array=[]
    if frame.is_empty():return out
    var id:String=frame.own.id
    var crew:Array=frame.state.get("crew",[])
    var names:Array={"H-6N":["机长","副驾驶","左后工作席","右后工作席"],
        "B737-800":["机长","副驾驶"],"B-52H":["机长","副驾驶","下层左席","下层右席","上层后向席"]}.get(id,[])
    for i in crew.size():
        if crew[i].get("ejected",false) or crew[i].get("lost",false):continue
        var eye:Array=crew[i].get("eye",frame.own.get("eye",[]) if i==0 else [])
        if eye.size()!=3:continue
        var label:String=names[i] if i<names.size() else "驾驶员" if i==0 else "机组成员"
        out.append({"key":"seat/"+str(i),"name":"%02d    %s    ·    %s"%[i+1,label,LABEL.short_name(id)],
            "index":i,"label":label,"kind":"crew","eye":RIG.vec(eye)})
    return out

func select_seat(scene:Node,index:int)->String:
    var entries:=seats(last_packet)
    var i:=_find(entries,"seat/"+str(index))
    if i<0 or scene.ownship.flight_deck==null:return "当前没有可用的机内观察席"
    close_list()
    choose(scene,0,"own",true)
    if index!=station:
        last_station=station
        station=index
    scene.camera.crew_offset=entries[i].eye-scene.ownship.eye
    var headings:Array=scene.ownship.flight_deck.get_meta("crew_yaw_deg",[])
    scene.camera.crew_yaw=deg_to_rad(float(headings[index])) if index<headings.size() else 0.
    scene.camera.force_sync=true
    return entries[i].name

func choose(scene:Node,view:int,key:String,keep_station:=false)->String:
    if view==0 and key.begins_with("seat/"):return select_seat(scene,int(key.substr(5)))
    close_list()
    if view==0 and not keep_station:
        if station!=0:last_station=station
        station=0
        scene.camera.crew_offset=Vector3.ZERO
    var entries:=options(last_packet)
    var idx:=_find(entries,key)
    if idx<0:
        key="own"
        idx=_find(entries,key)
    if current!=key:
        previous=current
        current=key
    photo=false
    anchor=[]
    held.clear()
    scene.fixed_view=false
    scene.target=-1
    # Non-pilot objects have no cockpit. Retain the target, use chase.
    if current!="own" and view in [0,4]:view=1
    scene.camera.switch(view)
    scene.ownship.inside(current=="own" and scene.camera.inside())
    scene.sunshield.hide()
    scene.handlight.hide()
    if idx>=0 and entries[idx].kind!="aircraft" and view in [1,2]:
        scene.camera.distance=6.15
    return entries[idx].name if idx>=0 else "事故现场"

func cycle(scene:Node,view:int,step:int)->String:
    if view==0:
        var crew:=seats(last_packet)
        if scene.ownship.flight_deck==null or crew.is_empty():return "当前没有可用的机内观察席"
        var previous_slot:=_find(crew,"seat/"+str(last_station))
        var current_slot:=maxi(0,_find(crew,"seat/"+str(station)))
        var selected:=maxi(0,previous_slot) if step==2 else posmod(current_slot+step,crew.size())
        return select_seat(scene,int(crew[selected].index))
    var rows:=options(last_packet)
    if rows.is_empty():return choose(scene,view,"own")
    if step==2:return choose(scene,view,previous)
    var idx:=_find(rows,current)
    var next:=posmod(maxi(0,idx)+step,rows.size())
    return choose(scene,view,rows[next].key)

# The observer and the replay readout resolve the same surviving body.
# Small isolated material from the nose does not represent an intact cabin.
static func survivor(frame:Dictionary)->Dictionary:
    if int(frame.own.end)==0:return {}
    var separated:=false
    for member in frame.own.damage:
        if member.id==1 and member.detached:separated=true
    var mass:=float(frame.state.mass) if int(frame.own.end)!=6 else 0.
    var part:Dictionary={}
    for d in frame.debris:
        if d.owner!=frame.slot or d.part<0 or d.mass<=0.:continue
        if d.part==1 and separated and not d.has("cellOrigin"):return d
        if (separated or int(frame.own.end)==6) and d.mass>mass:
            mass=d.mass
            part=d
    return part

func focus(scene:Node,frame:Dictionary)->Node3D:
    if current=="own":
        var part:=survivor(frame)
        if part.is_empty():return scene.ownship
        carrier.position=scene.geo.local(part.position)
        carrier.basis=Basis.from_euler(RIG.vec(part.angles))
        carrier.last_pose={"angles":[0.,0.,-rad_to_deg(part.angles[1])],"velocity":part.velocity,"end":1}
        return carrier
    var rows:=options(frame)
    var i:=_find(rows,current)
    if i<0:
        # When the selected store leaves its rail, continue following the
        # released entity rather than leaving the camera on the empty rack.
        if "/" in current:
            var base:=current.get_slice("/",0)
            var idx:=current.get_slice("/",1).to_int()
            var owner:=int(frame.slot) if base=="own" else base.substr(1).to_int()
            for event in frame.events:
                if event.key!="release" or int(event.actor)!=owner or int(event.part)!=idx:continue
                for o in rows:
                    if o.kind=="object" and o.p.owner==owner and o.p.type==event.weapon and o.p.age<.23:
                        current=o.key
                        return focus(scene,frame)
        choose(scene,scene.camera.view,"own")
        return scene.ownship
    var entry:Dictionary=rows[i]
    if entry.kind=="aircraft":return scene.aircraft[entry.slot]
    var p:Dictionary=entry.p
    var velocity:=RIG.vec(p.velocity)
    if entry.kind=="store":
        var aircraft:RIG=scene.aircraft[entry.slot]
        var part:=24+int(entry.index)
        if part>=aircraft.parts.size():return aircraft
        var point:Node3D=aircraft.parts[part]
        if point==null:return aircraft
        carrier.global_transform=point.global_transform
    else:
        carrier.position=scene.geo.local(p.position)
        if entry.kind=="debris":
            carrier.basis=Basis.from_euler(RIG.vec(p.angles))
        elif velocity.length()>.1:
            var up:=Vector3.UP if absf(velocity.normalized().y)<.982 else Vector3.RIGHT
            carrier.basis=Basis.looking_at(velocity,up)
    carrier.last_pose={"angles":[0.,0.,rad_to_deg(atan2(velocity.x,-velocity.z))],"velocity":p.velocity,"end":0}
    return carrier

func open_list(scene:Node,ui:Control,view:int)->void:
    close_list()
    Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
    menu=Control.new()
    C.full(ui,menu)
    menu.mouse_filter=Control.MOUSE_FILTER_STOP
    C.divider(menu,0.,0.,ui.size.x,ui.size.y,Color("03070c93"))
    if view==0:
        _seat_menu(scene,ui)
        return
    var active:=current
    var choices:=options(last_packet)
    var width:=minf(ui.size.x-32.,583.)
    var height:=minf(ui.size.y-28.,119.+44.*clampi(choices.size(),1,9))
    var x:=(ui.size.x-width)*.5
    var y:=(ui.size.y-height)*.5
    C.divider(menu,x,y,width,height,C.PANEL)
    C.label(menu,"观察主体",x+18.,y+9.,width-72.,38.,21,C.INK,1)
    C.button(menu,"",x+width-50.,y+6.,42.,40.,close_list,"ghost","close")
    C.label(menu,"切换视角后，仍由你操纵本机",x+18.,y+47.,width-36.,28.,15,C.MUTED)
    var region:=ScrollContainer.new()
    region.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(menu,region,x+12.,y+84.,width-24.,height-96.)
    var rows:=VBoxContainer.new()
    rows.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    region.add_child(rows)
    if choices.is_empty():
        C.label(menu,"当前没有可用的观察席",x+18.,y+91.,width-36.,32.,17,C.MUTED)
        return
    for entry in choices:
        var b:=C.button(rows,entry.name,0.,0.,width-48.,39.,choose.bind(scene,view,entry.key),
            "selected" if active==entry.key else "default","plane" if entry.kind=="aircraft" else "cube",17)
        b.custom_minimum_size.y=39.
        b.alignment=HORIZONTAL_ALIGNMENT_LEFT
        if active==entry.key:b.grab_focus()

func _seat_menu(scene:Node,ui:Control)->void:
    var choices:=seats(last_packet)
    if scene.ownship.flight_deck==null:choices=[]
    var count:=choices.size()
    var span:=144. if count<=2 else 138.
    var wanted:=maxf(256.,32.+span*count+4.*(count-1))
    var width:=minf(ui.size.x-32.,wanted)
    var height:=133. if width>=wanted else 153.
    var x:=(ui.size.x-width)*.5
    var y:=(ui.size.y-height)*.5
    C.divider(menu,x,y,width,height,C.PANEL)
    C.label(menu,"成员视角",x+16.,y+8.,119.,39.,20,C.INK,1)
    C.label(menu,LABEL.short_name(scene.ownship.id),x+126.,y+10.,width-178.,35.,15,C.MUTED)
    C.button(menu,"",x+width-47.,y+5.,41.,40.,close_list,"ghost","close")
    if choices.is_empty():
        C.label(menu,"当前没有可用的成员视角",x+16.,y+61.,width-32.,48.,16,C.MUTED)
        return
    var region:=ScrollContainer.new()
    region.name="CrewSeats"
    region.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    region.follow_focus=true
    C.place(menu,region,x+16.,y+54.,width-32.,height-68.)
    var row:=HBoxContainer.new()
    row.add_theme_constant_override("separation",4)
    row.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    region.add_child(row)
    var selected:Button
    for member in choices:
        var current_seat:bool=member.index==station
        var b:=C.button(row,"%02d  %s"%[member.index+1,member.label],0.,0.,span,57.,
            choose.bind(scene,0,member.key),"selected" if current_seat else "default","",16)
        b.custom_minimum_size=Vector2(span,57.)
        b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        b.tooltip_text=member.name
        if current_seat:selected=b
    if is_instance_valid(selected):selected.grab_focus()

func close_list()->void:
    if is_instance_valid(menu):
        menu.hide()
        menu.queue_free()
    menu=null

func toggle(scene:Node,keep_lens:=false)->void:
    if photo:
        choose(scene,2,"own")
        return
    close_list()
    var eye:Camera3D=scene.camera
    anchor=scene.geo.geo(eye.position)
    orientation=Vector2(eye.rotation.y,eye.rotation.x)
    bank=eye.rotation.z if keep_lens else 0.
    var lens:=eye.fov
    scene.camera.switch(2)
    scene.camera.fov_target=lens if keep_lens else 55.
    scene.ownship.inside(false)
    scene.handlight.hide()
    scene.sunshield.hide()
    photo=true
    held.clear()

func pan_photo(relative:Vector2)->void:
    orientation-=relative*.0032
    orientation.y=clampf(orientation.y,-1.56,1.56)

func input(event:InputEvent)->bool:
    if not photo:return false
    if event is InputEventKey:
        var key:Key=event.physical_keycode if event.physical_keycode else event.keycode
        if key in [KEY_W,KEY_S,KEY_A,KEY_D,KEY_Q,KEY_E,KEY_SHIFT,KEY_CTRL]:
            held[key]=event.pressed
            return true
    if event is InputEventMouseMotion and event.button_mask&(MOUSE_BUTTON_MASK_LEFT|MOUSE_BUTTON_MASK_RIGHT):
        pan_photo(event.relative)
        return true
    if event is InputEventMouseButton:
        if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            speed=clampf(speed*(1.43 if event.button_index==MOUSE_BUTTON_WHEEL_UP else .7),.28,3800.)
        return true
    return false

func move(scene:Node,dt:float)->void:
    var cam:Camera3D=scene.camera
    var forward:=float(held.get(KEY_S,false))-float(held.get(KEY_W,false))
    var lateral:=float(held.get(KEY_D,false))-float(held.get(KEY_A,false))
    var vertical:=float(held.get(KEY_E,false))-float(held.get(KEY_Q,false))
    var multiplier:=6. if held.get(KEY_SHIFT,false) else .145 if held.get(KEY_CTRL,false) else 1.
    var pose:=Basis.from_euler(Vector3(orientation.y,orientation.x,bank))
    var velocity:Vector3=(pose.z*forward+pose.x*lateral+Vector3.UP*vertical).limit_length()*speed*multiplier
    var geo:GEO=scene.geo
    geo.set_origin(anchor)
    var next:=geo.geo(velocity*dt,false)
    next[0]=clampf(next[0],GEO.chart_south+.01,GEO.chart_north-.01)
    next[1]=clampf(next[1],GEO.chart_west+.01,GEO.east-.01)
    geo.set_origin(next)
    next[2]=clampf(next[2],next[2]+cam._floor(geo,Vector3.ZERO,next[2])+1.47,48000.)
    anchor=next
    geo.anchor_cell(anchor)
    cam.position=geo.local(anchor)
    cam.basis=pose
    cam.near=.14
    cam.fov=cam.fov_target
    cam.receiver_velocity=velocity
