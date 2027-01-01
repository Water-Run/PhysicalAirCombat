# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
const SPD=preload("res://airspeed_units.gd")
const C=preload("res://carbon.gd")
const VIEW=preload("res://inspection.gd")
const STORES=preload("res://trial_stores.gd")
const GROUPS:=["运动","操纵","系统"]
const KEYS:=[["tas","altitude","nz"],["roll","pitch","alpha"],["fuel","volts","qbar"]]
const LABELS:=[["真空速","气压高度","法向过载"],["滚转角","俯仰角","迎角"],["机内燃油","母线电压","动压"]]
const UNITS:=[["km/h","m","g"],["°","°","°"],["kg","V","kPa"]]

const EVENTS:={"lightning":"雷电放电","lightning_contact":"雷击接触","spawn":"任务开始","start":"启动","power":"供电","gear":"起落架","flaps":"襟翼","arm":"总保险",
    "irst":"红外搜索跟踪","taxi_lights":"滑行灯","landing_lights":"着陆灯","escape_handle":"弹射拉环","canopy_release":"座舱盖分离","seat_release":"人椅分离","parachute":"主伞张开",
    "crew_safe":"机组着陆","crew_lost":"机组遇难","seat_failed":"座椅受阻","strut_loss":"支柱脱落",
    "cabin_masks":"客舱失压 · 氧气面罩释放","power_loss":"挂载失电","motor_loss":"动力段未启动","inert_contact":"未爆 · 滞留机体","structure":"建筑接触","bridge":"桥梁接触","railway":"铁路设施接触","fitting":"机场设施接触","eject":"座椅离轨","scrape":"擦碰","touchdown":"接地","landed":"着陆","ditched":"水上迫降","water":"触水",
    "ingestion":"发动机进水","water_breakup":"撞水解体","breakup":"机体解体","liftoff":"离地","gun":"机炮",
    "impact":"撞地","collision":"碰撞","canopy":"舱盖","separation":"部件脱离","shedding":"蒙皮剥落",
    "spill":"燃油泄出","fuel_flash":"燃油雾闪燃","carried":"随支座脱离","part_impact":"残件撞地","water_fragment":"残件入水","failure":"故障","structural_loss":"结构失效","direct":"直接命中","proximity":"近距冲击","inert_exit":"未爆接触","ricochet":"擦离","surface":"撞击地表",
    "radar":"雷达","latch":"挂架开启","release":"离架","mount_lost":"挂架断裂","store_break":"弹体断裂","store_strike":"空中弹体接触","engine_on":"发动机启动",
    "jettison":"抛弃全部外挂","jettison_tanks":"抛弃副油箱",
    "engine_off":"发动机熄火","parking":"驻车","airbrake":"减速板","level":"平飞","mode":"模式切换",
    "refused":"指令未执行","decoy":"干扰","expired":"离场","break_lock":"失去跟踪","flare":"热焰弹","chaff":"箔条","object_hit":"障碍物碰撞","fire":"起火"}
var aircraft_id:=""
var points:Array=[]
var logs:Array=[]
var last_sample:=-999.
var event_tick:=-1
var sequence:=-1
## Latest operation of this seat without effect, taken by the overlay.
var refused:={}

func record(frame:Dictionary)->void:
    var s:Dictionary=frame.state
    aircraft_id=str(frame.get("own",{}).get("id",s.get("id","")))
    var clock:=float(frame.tick)/maxf(30.,float(frame.get("hz",120.)))
    if clock<last_sample or event_tick>frame.tick:
        logs.clear()
        points.clear()
        event_tick=-1
        sequence=-1
        last_sample=-999.
    if clock-last_sample>=.24:
        var entry:=[clock]
        for list in KEYS:
            for k in list:
                entry.append(float(s.get(k,0.))*(3.6 if k=="tas" else .001 if k=="qbar" else 1.))
        points.append(entry)
        last_sample=clock
        if points.size()>1201:points.pop_front()
    var latest:=event_tick
    for event in frame.get("events",[]):
        if event.has("seq"):
            if int(event.seq)<=sequence:
                if event.has("lastTick") and event.key=="collision":
                    # Same event, additional pressure samples. Update its
                    # work without moving the event or replaying the sound.
                    for i in logs.size():
                        if logs[i].get("seq",-1)!=event.seq:continue
                        if event.lastTick>=logs[i].get("lastTick",-1):logs[i]=event
                        break
                continue
            sequence=int(event.seq)
        elif int(event.tick)<=event_tick:continue
        latest=maxi(latest,int(event.tick))
        if event.actor!=frame.slot and event.target!=frame.slot:continue
        if event.key=="refused":refused=event
        logs.push_front(event)
        if logs.size()>180:logs.pop_back()
    event_tick=latest

# Event work belongs to the receiving aircraft. Old tapes can lack
# a measurement. In particular a missing field does not imply a miss.
static func describe(event:Dictionary,slot:=-1,frame:Dictionary={})->String:
    var title:String=EVENTS.get(event.key,event.key)
    if event.key=="surface" and event.get("ground",{}).has("material"):
        var material:String={"water":"水面","concrete":"混凝土","masonry":"建筑外墙","metal":"金属",
            "earth":"土层","mud":"湿地","paving":"铺装地面"}.get(event.ground.material,"地表")
        var action:="未爆" if event.get("fuze","")=="inert" else "触发" if event.get("sourceJ",0.)>0. else "命中"
        return "%s · %s · %s"%[C.UI.text(material),C.UI.text(action),energy(float(event.get("workJ",0.)))]
    if event.key=="gun" and event.has("tracer"):
        return C.UI.text("机炮")+(" · "+C.UI.text("曳光弹") if event.tracer else "")
    if event.key in ["engine_on","engine_off"] and int(event.get("part",-1))>=0:
        # Engine events carry a zero-based drive index. Damage events
        # carry the structural part number instead.
        var engine_model:="" if frame.is_empty() else receiver_model(event,frame)
        var motor:=preload("res://aircraft_inventory.gd").engine_name(engine_model,int(event.part))
        return motor+" · "+("启动" if event.key=="engine_on" else "熄火")
    if event.key=="direct" and event.actor==event.target:title=C.UI.text("试件受击")
    if event.key=="direct" and event.has("roundKind"):
        title+=" · "+STORES.round_name(int(event.roundKind))
    if event.key=="store_strike" and event.has("articleId"):
        var model:=preload("res://designations.gd").store_title(int(event.struckStore))
        var face:=C.UI.text("翼片") if int(event.get("fin",0))>0 else C.UI.text("壳体")
        var amount:=float(event.contactWorkJ)+float(event.get("burstWorkJ",0.))
        return "%s #%d  ·  %s  ·  %s"%[model,event.articleId,face,energy(amount)]
    if event.key=="motor_loss" and event.has("articleId"):return C.UI.text("动力段中断")
    if event.key=="refused":
        var reason:=preload("res://operations.gd").refusal(event)
        return title if reason.is_empty() else reason
    if event.key=="water" and event.has("value"):
        return "首次触水  ·  下沉 %.2f m/s"%maxf(0.,float(event.value))
    if event.key=="fuel_flash":
        if event.has("value"):title+=" · %.3f kg"%float(event.value)
        if event.has("sourceJ"):title+=" · 放热 "+energy(float(event.sourceJ))
        return title
    if not event.has("workJ"):return title
    var received:bool=_receiver(event)==slot
    var subject:="" if slot<0 or (event.key=="direct" and event.actor==event.target) else ("本机" if received else "对方")
    var joules:=float(event.workJ)
    if event.key=="proximity":title="近炸"
    if joules<=0.:return subject+title+" · 未记录做功"
    return subject+title+" · "+energy(joules)

static func energy(joules:float)->String:
    if joules>0. and joules<1.:return "%.3f J"%joules if joules>=.001 else "%.3f mJ"%(joules*1000.)
    if joules>=1.e6:return "%.2f MJ"%(joules*1.e-6)
    return "%.0f J"%joules if joules<1000. else "%.1f kJ"%(joules*.001)

static func transfer_note(event:Dictionary)->String:
    if not event.has("firstTransferMs") or not event.has("lastTransferMs") or not event.has("spreadMs"):return ""
    return "%s %.3f ms    %s %.3f ms    %s %.3f ms"%[C.UI.text("释放后首达"),event.firstTransferMs,
        C.UI.text("末次受力"),event.lastTransferMs,C.UI.text("传播结束"),event.spreadMs]

static func area(square_m:float)->String:
    # The event and the skin state both store whole square millimetres.
    # Keep 35 mm² as 0.35 cm² instead of rounding a tie in the host formatter.
    var mm2:=roundi(square_m*1.e6)
    if mm2>=100000:return "%.3f m²"%(roundi(mm2/1000.)*.001)
    return ("%.1f cm²" if mm2%10==0 else "%.2f cm²")%(mm2*.01)

static func _receiver(event:Dictionary)->int:
    return int(event.target if event.key in ["direct","proximity","inert_contact","inert_exit","ricochet"] else event.actor)

static func receiver_model(event:Dictionary,frame:Dictionary)->String:
    var slot:=_receiver(event)
    if int(frame.slot)==slot:return str(frame.own.id)
    for peer in frame.get("peers",[]):
        if int(peer.slot)==slot:return str(peer.id)
    return ""

# The first surface at trigger time can differ from the receiving surfaces.
# Older tapes lack this breakdown. Do not infer it from later damage.
static func receipt(event:Dictionary,frame:Dictionary)->Dictionary:
    var received:Array=event.get("received",[])
    if received.is_empty():return {}
    var model:=receiver_model(event,frame)
    var total:=0.
    var largest:Dictionary=received[0]
    var lines:=PackedStringArray()
    for record in received:
        var cut:=float(record.openingM2)
        total+=cut
        if float(record.workJ)>float(largest.workJ):largest=record
        var title:=VIEW.label(int(record.part),model)+"    "+energy(record.workJ)
        if record.has("pathM"):title+="    穿过材料 %.3f m"%float(record.pathM)
        if cut>0.:title+="    新增破口 "+area(cut)
        if record.get("rimJ",0.)>0.:title+="    "+C.UI.text("破口受热")+" "+energy(record.rimJ)
        lines.append(title)
    if event.has("patches"):
        lines.append("接触采样数    %d"%int(event.patches))
        lines.append("滑动耗功    "+energy(float(event.slideJ)))
        lines.append("摩擦热    "+energy(float(event.frictionHeatJ)))
        if event.has("wearWorkJ"):lines.append("磨损耗功    "+energy(float(event.wearWorkJ)))
    if event.get("sourceJ",0.)>0. and event.has("caseJ") and event.has("spread"):
        var form:String={"continuous":"连续杆","rods":"杆式","annular":"环形破片",
            "focused":"定向破片","uniform":"破片"}.get(event.spread,"破片")
        lines.append(C.UI.text(form)+"    "+C.UI.text("弹壳做功")+" "+energy(event.caseJ)+"    "+C.UI.text("释放")+" "+energy(event.sourceJ))
        lines.append(C.UI.text("材料吸收")+" "+energy(event.burstWorkJ)+"    "+C.UI.text("空气耗散")+" "+energy(event.airJ)+"    "+C.UI.text("逸出")+" "+energy(event.escapedJ))
    if event.has("entryJ") and event.has("kineticJ"):
        var face:=C.UI.text("相对动能")+" "+energy(event.kineticJ)+"    "+C.UI.text("材料吸收")+" "+energy(event.contactWorkJ)
        if event.get("shellJ",0.)>0.:face+="    "+C.UI.text("弹体变形")+" "+energy(event.shellJ)
        if event.has("reserveJ"):face+="    "+C.UI.text("弹体破裂")+"  %.2f ms"%(event.releaseDelay*1000.)
        elif event.get("exitJ",0.)>0.:face+="    "+C.UI.text("穿出余能")+" "+energy(event.exitJ)
        else:face+="    "+C.UI.text("未穿出")
        lines.append(face)
        if event.has("reserveJ"):
            lines.append(C.UI.text("破裂前余能")+" "+energy(event.carryJ)+"    "+C.UI.text("模拟储能")+" "+energy(event.reserveJ))
            lines.append(C.UI.text("破片做功")+" "+energy(event.burstWorkJ)+"    "+C.UI.text("破片空气耗散")+" "+energy(event.airJ)
                +"    "+C.UI.text("逸出")+" "+energy(event.escapedJ)+"    "+C.UI.text("反冲")+" "+energy(event.recoilJ))
            if event.thermalJ>0.:
                lines.append(C.UI.text("破口受热")+" "+energy(event.rimJ)+"    "+C.UI.text("未吸收热量")+" "+energy(maxf(0.,event.thermalJ-event.rimJ)))
        if event.get("airLossJ",0.)>0.:
            lines.append(C.UI.text("弹道空气耗散")+" "+energy(event.airLossJ)+"    "+C.UI.text("风做功")+" %+.1f J"%event.windWorkJ)
    var transit:=transfer_note(event)
    if not transit.is_empty():lines.append(transit)
    var summary:=VIEW.label(int(largest.part),model)
    if received.size()>1:summary+="等%d处"%received.size()
    return {"sections":summary,"cut":total,"model":model,"lines":lines,
        "summary":summary+"    "+("新增破口 "+area(total) if total>0. else "未新增破口")}

# Keep each value and its unit together. This runs only when the
# expanded report opens and uses the actual font at its current size.
static func receipt_rows(lines:PackedStringArray,width:float,px:=14)->PackedStringArray:
    var result:=PackedStringArray()
    var font:=C.font()
    for line in lines:
        var used:=""
        for term in line.split("    ",false):
            var combined:=term if used.is_empty() else used+"    "+term
            if not used.is_empty() and font.get_string_size(combined,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
                result.append(used)
                used="    "+term
            else:used=combined
        if not used.is_empty():result.append(used)
    return result

static func replay_note(event:Dictionary,frame:Dictionary)->String:
    var note:=describe(event,int(frame.slot),frame)
    if event.key=="store_strike":
        if float(event.get("exitJ",0.))>0.:note+="    "+C.UI.text("穿出余能")+" "+energy(event.exitJ)
        if event.has("reserveJ"):
            note+="    "+C.UI.text("弹体破裂")+"    "+C.UI.text("破片做功")+" "+energy(event.get("burstWorkJ",0.))
        if event.get("wallHeatJ",0.)>0.:note+="    "+C.UI.text("筒壁受热")+" "+energy(event.wallHeatJ)
        return note
    if event.has("contactWorkJ") and event.has("burstWorkJ"):
        note+="    碰撞 "+energy(event.contactWorkJ)
        if event.has("exitJ") and float(event.exitJ)>0.:note+="    穿出余能 "+energy(event.exitJ)
        if event.has("spread"):
            var group:String={"continuous":"连续杆","rods":"杆式","annular":"环形破片","focused":"定向破片"}.get(event.spread,"破片")
            note+="    "+group+"做功 "+energy(event.burstWorkJ)
        if event.get("rimJ",0.)>0.:note+="    "+C.UI.text("破口受热")+" "+energy(event.rimJ)
    var details:=receipt(event,frame)
    return note+("    "+str(details.summary) if not details.is_empty() else "")

static func event_stamp(event:Dictionary,hz:=120.)->String:
    var ms:=int(event.get("timeMs",roundi(float(event.tick)*1000./maxf(30.,hz))))
    return "%02d:%02d:%02d.%03d"%[ms/3600000,(ms/60000)%60,(ms/1000)%60,ms%1000]

static func stamp(seconds:float)->String:
    var t:=int(seconds)
    return "%02d:%02d:%02d"%[t/3600,(t/60)%60,t%60]

func graph(surface:Control,group:int,interval:float)->void:
    var w:=surface.size.x
    var h:=(surface.size.y-36.)/3.
    if points.is_empty():return
    var stop:=float(points.back()[0])
    var start:=maxf(0.,stop-interval)
    var span:=maxf(.5,stop-start)
    var mouse:=surface.get_local_mouse_position()
    var hover:=mouse.x>=140. and mouse.x<=w-13. and mouse.y>=0. and mouse.y<surface.size.y
    var mark:=start+span*clampf((mouse.x-140.)/(w-153.),0.,1.)
    var nearest:Array=points.back()
    if hover:
        for point in points:
            if absf(mark-point[0])<absf(mark-nearest[0]):nearest=point
        var x:float=140.+(nearest[0]-start)/span*(w-153.)
        surface.draw_line(Vector2(x,0.),Vector2(x,surface.size.y-38.),C.MUTED,1.3)
        surface.draw_string(C.font(2),Vector2(2,surface.size.y-9.),stamp(nearest[0]),HORIZONTAL_ALIGNMENT_LEFT,-1,16,C.PALE)
    var colors:=[C.PALE,C.GOOD,C.TRAJECTORY]
    for i in 3:
        var y:=i*h
        var k:=1+group*3+i
        var pixels:=PackedVector2Array()
        var factor:=SPD.factor(aircraft_id)/3.6 if k==1 else 1.
        var low:float=points.back()[k]*factor
        var high:=low
        for point in points:
            if point[0]<start:continue
            low=minf(low,point[k]*factor)
            high=maxf(high,point[k]*factor)
            pixels.append(Vector2(140.+(point[0]-start)*(w-153.)/span,point[k]*factor))
        var range_:=maxf(high-low,[5.,10.,.5,5.,3.,3.,10.,2.,.4][k-1])
        var mid:=(high+low)*.5
        for sign_ in [-1,1]:
            var v:float=mid-range_*.5*sign_
            var level:="%.2f"%v if absf(v)<30. else "%.1f"%v
            var height:float=y+h*.54+(h-52.)*.5*sign_
            surface.draw_line(Vector2(140.,height),Vector2(w-13.,height),C.RULE)
            surface.draw_string(C.font(2),Vector2(81.,height+4.),level,HORIZONTAL_ALIGNMENT_RIGHT,54.,12,C.MUTED)
        for j in pixels.size():
            pixels[j].y=y+h*.54-(pixels[j].y-(high+low)*.5)/range_*(h-52.)
        surface.draw_line(Vector2(0,y),Vector2(w,y),C.RULE,1.)
        for column in 5:
            var x:=140.+(w-153.)*column*.25
            surface.draw_line(Vector2(x,y+15.),Vector2(x,y+h-12.),C.GRID)
            if i==2:
                surface.draw_string(C.font(2),Vector2(x-21.,y+h+24.),stamp(start+span*column*.25),
                    HORIZONTAL_ALIGNMENT_LEFT,-1,14,C.MUTED)
        surface.draw_string(C.font(),Vector2(0,y+29.),LABELS[group][i],HORIZONTAL_ALIGNMENT_LEFT,-1,16,C.MUTED)
        var text:="%.2f"%(nearest[k]*factor) if absf(nearest[k]*factor)<100. else "%.0f"%(nearest[k]*factor)
        surface.draw_string(C.font(2),Vector2(0,y+61.),text,HORIZONTAL_ALIGNMENT_LEFT,-1,22,colors[i])
        surface.draw_string(C.font(2),Vector2(0,y+88.),SPD.unit(aircraft_id) if k==1 else UNITS[group][i],HORIZONTAL_ALIGNMENT_LEFT,-1,14,C.MUTED)
        if pixels.size()>1:surface.draw_polyline(pixels,colors[i],2.,true)
        if pixels.size()>0:surface.draw_circle(pixels[-1],3.4,colors[i])
