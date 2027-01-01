# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Read only the local cockpit packet. No access to unobserved aircraft.
const C=preload("res://carbon.gd")
const N=preload("res://designations.gd")
const ITEMS=preload("res://app_catalog.gd").ITEMS
const SEEKER:=["保险","待机","准备中","搜索中","捕获中","跟踪中","丢失"]
const BLOCK:={"":"就绪","safe":"保险","power":"未供电","empty":"耗尽","ground":"地面联锁",
    "heat":"过热","feed":"供弹组断开","wait":"间隔","preparing":"准备中","tracking":"等待跟踪","target":"无本机目标",
    "rack":"挂架忙","navigation":"导航模式","request":"未请求锁定","view":"视场外",
    "echo":"无雷达回波","contrast":"热对比不足"}
var lock_hint:=""
var kind:="combat_stores"
var packet:Dictionary={}
var own:Dictionary={}
var systems:Dictionary={}
var mode:=""
var contact:Dictionary={}
var active_lock:=false
var possible:=false
var selected:=0
var number:=0
var inhibit:=""
var radar_lock:=false
var thermal_lock:=false
var worst:=""
var severity:=0.
const RADIO:=[6,7,16,26,30,35,37,38,42]
const INFRARED:=[2,3,4,5,10,11,12,13,14,15,29,31,39,40,41,43]
const PARTS=preload("res://inspection.gd").PARTS

func read(hud:Control)->void:
    packet=hud.state
    own=hud.p
    systems=packet.get("combat",{})
    possible=systems.get("capable",false)
    selected=int(packet.get("weapon",0))
    inhibit=str(systems.get("inhibit","unknown"))
    lock_hint=""
    if inhibit=="request" and hud.get("input")!=null:
        for token in hud.input.hotas.buttons.get("lock",[]):
            if not ":" in token:
                lock_hint=preload("res://hardware.gd").caption(token)
                break
    mode=hud.MODES[clampi(int(packet.get("mode",1))-1,0,hud.MODES.size()-1)]
    contact={}
    for t in packet.get("tracks",[]):
        if t.get("selected",false):
            contact=t
            break
    active_lock=not contact.is_empty() and contact.get("locked",false) and packet.get("locked",false)
    var local_lock:bool=active_lock and not contact.get("shared",false) and not contact.get("friendly",false)
    radar_lock=local_lock and selected in RADIO and contact.get("radar",false) and packet.get("radarDrive",false)
    thermal_lock=local_lock and selected in INFRARED and float(packet.get("signal",0.))>0.
    number=0
    for m in own.get("mounts",[]):
        if m.size()>1 and int(m[0])==selected and selected>1 and int(m[1])==0:number+=1
    if kind=="combat_health":
        severity=0.
        worst=""
        for row in own.get("damage",[]):
            var part:=int(row.id)
            var damaged:=maxf(1.-float(row.get("health",1.)),float(row.get("lostSkin",0.)))
            if row.get("detached",false):damaged=1.
            if row.get("fire",0.)>.01:damaged=2.
            if damaged<=severity:continue
            severity=damaged
            worst=C.UI.text(PARTS[part]) if part>=0 and part<PARTS.size() else "#%02d"%part
            worst+="  "+C.UI.text("起火" if damaged>1. else "脱离" if row.get("detached",false) else "%d%%"%maxi(1,roundi(damaged*100.)))
    queue_redraw()

func _print(value:String,x:float,y:float,w:float,col:Color,px:=15,bold:=0,right:=false)->void:
    var s:=C.UI.text(value)
    var font:=C.font(bold)
    var width:=font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    var pt:=clampi(floori(px*w/maxf(1.,width)),10,px)
    draw_string(font,Vector2(x,y),s,HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT,w,pt,col)

func _pair(label:String,value:String,y:float,tint:Color)->void:
    _print(label,16,y,110,C.MUTED)
    _print(value,131,y,153,tint,16,1,true)

func _rule(y:float)->void:
    draw_line(Vector2(16,y),Vector2(284,y),C.RULE)

func _bar(v:float,y:float,tint:Color)->void:
    draw_rect(Rect2(16,y,268,4),C.RULE)
    draw_rect(Rect2(16,y,268*clampf(v,0.,1.),4),tint)

func _badge(txt:String,tint:Color)->void:
    draw_rect(Rect2(166,9,118,26),Color(tint,.14))
    _print(txt,170,28,107,tint,15,1,true)

func _stores()->void:
    var armed:bool=packet.get("armed",false)
    var power:bool=packet.get("powered",false)
    _badge("未供电" if not power else "解除保险" if armed else "保险",C.WARN if armed and power else C.PALE)
    var rack:=int(packet.get("rack",-1))
    var rounds:=int(packet.get("rounds",0))
    var caption:="无可用挂载" if selected==0 else N.store_title(selected,true)
    var count:="× %d"%rounds if selected==1 else "%02d   × %d"%[rack+1,number] if selected>1 else "—"
    _print(caption,16,73,174,C.INK,21,1)
    _print(count,192,73,92,C.PALE,17,2,true)
    var phase:=clampi(int(packet.get("seeker",0)),0,SEEKER.size()-1)
    var available:=inhibit==""
    var status:String=BLOCK.get(inhibit,"—")
    if inhibit=="request" and not lock_hint.is_empty():status=C.UI.text("锁定")+"  "+lock_hint
    if inhibit=="wait":status+="  %.2f s"%float(systems.get("readyIn",0.))
    if inhibit=="empty" and selected==0:status="无可用挂载"
    if available and systems.get("trigger",false):status="扳机按下"
    _pair("射击",status,101,C.GOOD if available else C.WARN if armed else C.MUTED)
    var seek:String=SEEKER[phase] if selected>1 and selected not in [8,9] else "—"
    if phase==2 and seek!="—":seek+="  %d%%"%roundi(100.*float(systems.get("preparation",0.)))
    _pair("导引头",seek,127,C.GOOD if phase==5 and selected>1 else C.INK)
    var mounts:Array=own.get("mounts",[])
    var n:=mounts.size()
    if n>0:
        var width:=268./n
        for i in n:
            var mount:Array=mounts[i]
            var state:=int(mount[1])
            var loaded:=int(mount[0])>0 and state in [0,1]
            var tint:Color=C.DANGER if state==4 else C.WARN if state==1 else C.PALE if i==rack and loaded else C.INK if loaded else C.MUTED
            var x:=16.+i*width
            draw_rect(Rect2(x,140,width-2.,27.),Color(tint,.22 if i==rack and loaded else .08))
            var mark:="×" if state==4 else "%02d"%(i+1) if loaded else "–"
            _print(mark,x+maxf(0.,.5*width-9.),159,width-3.,tint,14,2)
            if loaded:draw_rect(Rect2(x,166,width-2.,2.),tint)
    else:_pair("挂点","—",160,C.MUTED)
    _rule(179)
    var fitted:=int(systems.get("gunCapacity",0))>0
    var block:String=systems.get("gunInhibit","unknown")
    var gun:String=BLOCK.get(block,"—")
    if block=="" and systems.get("cannon",false):gun="扳机按下"
    _pair("机炮",gun+"   %d"%rounds if fitted else "未安装",204,C.GOOD if fitted and block=="" else C.INK)
    var feeds:Array=systems.get("feeds",[])
    if fitted and not feeds.is_empty() and feeds[0].has("heat"):
        var step:=272./feeds.size()
        for i in feeds.size():
            var unit:Dictionary=feeds[i]
            var strip:=Rect2(16.+step*i,214.,step-4.,4.)
            draw_rect(strip,C.RULE if unit.connected else C.DANGER)
            strip.size.x*=clampf(float(unit.heat),0.,1.)
            draw_rect(strip,C.DANGER if unit.heat>.95 else C.WARN)
    elif fitted:_bar(float(systems.get("gunHeat",0.)),214,C.DANGER if block=="heat" else C.WARN)
    _pair("热焰弹",str(int(packet.get("flares",0))),246,C.INK if packet.get("flares",0)>0 else C.WARN)
    _pair("箔条",str(int(packet.get("chaff",0))),274,C.INK if packet.get("chaff",0)>0 else C.WARN)

func _sensor(fit:String,key:String,drive:String)->String:
    if not systems.get(fit,false):return "未安装"
    if not packet.get("powered",false):return "未供电"
    if not packet.get(key,false):return "关闭"
    return "开启" if packet.get(drive,false) else "不可用"

func _tracks()->void:
    var has_target:=not contact.is_empty()
    var pending:bool=systems.get("requested",false)
    var tag:="已锁定" if active_lock else "等待锁定" if pending else "已选中" if has_target else "未选中"
    var tint:Color=C.GOOD if active_lock else C.WARN if pending else C.PALE
    _badge(tag if possible else "不可用",tint)
    _print(mode,16,72,160,C.INK,21,1)
    _print(C.UI.text("航迹")+"   %02d"%packet.get("tracks",[]).size(),172,72,112,C.PALE,16,1,true)
    var radar:=_sensor("radarFit","radar","radarDrive")
    if systems.get("illuminating",false) and not radar_lock:radar="持续照射"
    elif radar_lock:radar="雷达锁定"
    elif radar=="开启":radar="雷达跟踪" if contact.get("radar",false) and not contact.get("shared",false) else "搜索中"
    _pair("雷达",radar,101,C.GOOD if radar_lock else C.INK)
    var ir:=_sensor("irstFit","irst","infraredDrive")
    if contact.get("irst",false) and ir=="开启":ir="跟踪中"
    _pair("红外搜索",ir,127,C.GOOD if ir=="跟踪中" else C.INK)
    _rule(139)
    var source:="—"
    if has_target:
        source="共享" if contact.get("shared",false) else "雷达" if contact.get("radar",false) else "红外" if contact.get("irst",false) else "目视" if contact.get("visual",false) else "本机"
        source=C.UI.text(source)+"   #%02d"%int(contact.id)
    _pair("当前目标",source,163,C.INK)
    var bearing:=posmod(roundi(float(contact.get("bearing",0.))),360)
    var distance:=float(contact.get("distance",0.))
    var span:="%.2f km"%(distance*.001) if distance>=1000. else "%.0f m"%distance
    _pair("方位 / 距离","%03d°   %s"%[bearing,span] if has_target else "—",190,C.INK)
    var quality:=clampf(float(packet.get("quality",0.)),0.,1.) if has_target else 0.
    _pair("锁定质量","%d%%"%roundi(quality*100.) if has_target else "—",218,tint)
    _bar(quality,229,tint)
    var thermal:=clampf(float(packet.get("signal",0.)),0.,1.) if has_target and not contact.get("shared",false) else 0.
    _pair("红外锁定" if thermal_lock else "红外信号","%d%%"%roundi(thermal*100.) if thermal>0. else "—",262,C.GOOD if thermal_lock else C.INK)
    _bar(thermal,273,C.WARN)

func _health()->void:
    var warn:bool=packet.get("warning",false)
    var caution:bool=packet.get("caution",false)
    var overload:bool=packet.get("overload",false)
    var flag:="过载警告" if overload else "主警告" if warn else "主警戒" if caution else "正常"
    _badge(flag,C.DANGER if warn or overload else C.WARN if caution else C.GOOD)
    var nz:=float(own.get("nz",packet.get("nz",1.)))
    _print("%+.2f G"%nz,16,76,126,C.DANGER if overload else C.INK,22,2)
    _print("%+.1f / %+.1f G"%[packet.get("minG",nz),packet.get("peakG",nz)],140,75,144,C.MUTED,14,2,true)
    var integrity:=clampf(float(own.get("integrity",1.)),0.,1.)
    _pair("机体完整度","%.1f%%"%(integrity*100.),103,C.INK if integrity>.9 else C.WARN)
    _bar(integrity,113,C.GOOD if integrity>.9 else C.WARN if integrity>.5 else C.DANGER)
    _pair("主要受损",worst if worst else "—",140,C.DANGER if severity>=1. else C.WARN if severity>0. else C.INK)
    _pair("结构断裂",str(int(packet.get("broken",0))),163,C.WARN if packet.get("broken",0)>0 else C.INK)
    _pair("机内燃油","%.0f kg"%packet.get("fuel",0.),186,C.WARN if packet.get("lowFuel",false) else C.INK)

func _draw()->void:
    if packet.is_empty():return
    draw_rect(Rect2(Vector2.ZERO,size),C.FLOATING)
    draw_rect(Rect2(0,0,3,size.y),C.PALE)
    draw_texture_rect(C.icon(ITEMS[kind][2]),Rect2(16,13,18,18),false,C.PALE)
    _print(ITEMS[kind][0],43,28,120,C.INK,16,1)
    _rule(44)
    if kind=="combat_health":_health()
    elif systems.is_empty() or not possible:
        _badge("不可用",C.MUTED)
        _print("未记录战斗状态" if systems.is_empty() else "本机无战斗系统",16,80,267,C.MUTED,16)
    elif kind=="combat_stores":_stores()
    else:_tracks()
