# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## An isolated pair of virtual cells. Only changes to the fixture or
## ammunition run the solver. Scrubbing reads the returned samples.
const C=preload("res://carbon.gd")
const UI=preload("res://ui_language.gd")
const BOOK=preload("res://handbook.gd")
const TYPES=preload("res://trial_stores.gd")
const HISTORY=preload("res://flight_history.gd")
signal close
var session:Dictionary
var observed:Dictionary={}
var types:Array[Button]=[]
var supports:Array[Button]=[]
var light:Button
var play:Button
var slider:HSlider
var diagram:Rect2
var ledger:Rect2
var wide:=false
var moving:=false
var caption:=0.
var elapsed:=0.

func setup(shared:Dictionary)->float:
    session=shared
    name="CartridgeStudy"
    var gun:Dictionary=shared.guns[shared.index]
    if shared.get("couponGun",-1)!=gun.id:
        shared.couponGun=gun.id
        shared.couponRound=int(gun.roundKind)
        shared.couponSupport=2
        shared.couponLight=false
    wide=size.x>=780.
    var x:=0.
    var head:=0.
    var back:=C.button(self,"供弹",0.,0.,105.,33.,close.emit,"secondary","arrow--left",14)
    back.name="ReturnFeed"
    var w:=size.x
    var title:=C.label(self,str(gun.title),115.,0.,maxf(80.,w-116.),33.,16,C.INK,1)
    title.name="RoundTitle"
    if wide:
        title.size.x=maxf(110.,w*.23-112.)
        x=w*.23
    else:head=40.
    var width:=(w-x)*.44
    var step:=width/3.
    for i in 3:
        var key:=i+1
        var button:=C.button(self,TYPES.ROUNDS[key],x+i*step,head,step-3.,33.,
            choose.bind(key),"secondary","",14)
        button.name="Round"+str(key)
        types.append(button)
    x+=width+9.
    step=(w-x)/4.
    for i in 3:
        var text_:String=["空隙","单层","加支承"][i]
        var button:=C.button(self,text_,x+i*step,head,step-3.,33.,
            fixture.bind(i),"secondary","",14)
        button.name="Support"+str(i)
        supports.append(button)
    light=C.button(self,"低速",x+3.*step,head,step,33.,slow,"secondary","",14)
    light.name="SlowSample"
    light.tooltip_text=UI.text("低速用同一弹体检查轻载接触。")
    var y:=head+42.
    var left:=w*.53 if wide else w
    diagram=Rect2(0.,y,left,125.)
    ledger=Rect2(left+19.,y,w-left-19.,125.) if wide else Rect2(0.,y+167.,w,125.)
    caption=diagram.end.y+8.
    play=C.button(self,"重看",0.,caption,84.,31.,animate,"secondary","",14)
    play.name="TraceRound"
    slider=HSlider.new()
    slider.name="RoundTime"
    slider.max_value=1.
    slider.step=.0001
    C.place(self,slider,96.,caption+1.,left-199.,30.)
    slider.drag_started.connect(_pause)
    slider.value_changed.connect(func(_v):queue_redraw())
    sample()
    return maxf(caption+36.,ledger.end.y)+2.

func choose(kind:int)->void:
    if kind==session.couponRound:return
    session.couponRound=kind
    sample()

func fixture(which:int)->void:
    if which==session.couponSupport:return
    session.couponSupport=which
    sample()

func slow()->void:
    session.couponLight=not session.couponLight
    sample()

func sample()->void:
    _pause()
    slider.value=1.
    for i in types.size():C.skin(types[i],"selected" if session.couponRound==i+1 else "secondary")
    for i in supports.size():C.skin(supports[i],"selected" if i==session.couponSupport else "secondary")
    C.skin(light,"selected" if session.couponLight else "secondary")
    observed=session.device.coupon(session.index,session.couponRound,session.couponSupport,session.couponLight)
    queue_redraw()

func _pause()->void:
    moving=false
    play.text=UI.text("重看")
    set_process(false)

func animate()->void:
    if moving:
        _pause()
        return
    moving=true
    elapsed=0.
    slider.value=0.
    play.text=UI.text("暂停")
    set_process(true)

func _process(dt:float)->void:
    elapsed+=maxf(0.,dt)
    slider.value=minf(1.,elapsed/2.5)
    if slider.value>=1.:_pause()

func _point(v:Vector2)->Vector2:
    return diagram.get_center()+Vector2(v.x*diagram.size.x*.47,-v.y*diagram.size.y*.62)

func _label(at:Vector2,words:String,width:float,color:Color,px:=14,right:=false)->void:
    var font:=C.font()
    var fit:=BOOK.point_size(words,font,width,px,11)
    draw_string(font,at,words,HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT,width,fit,color)

func _drawing(now:float)->void:
    var s:=observed
    draw_rect(diagram,C.BASE)
    var center:=diagram.get_center()
    for i in range(-4,5):
        var x:=center.x+float(i)*diagram.size.x*.1
        draw_line(Vector2(x,diagram.position.y),Vector2(x,diagram.end.y),Color(C.RULE,.45))
    for span:Vector2 in s.sheets:
        var a:=_point(Vector2(span.x,.55))
        var b:=_point(Vector2(span.y,-.55))
        draw_rect(Rect2(a,b-a),Color(C.PALE,.15))
        draw_rect(Rect2(a,b-a),C.MUTED,false,1.)
        var x:=a.x+11.
        while x<b.x:
            draw_line(Vector2(x,a.y),Vector2(maxf(a.x,x-16.),b.y),Color(C.MUTED,.17))
            x+=15.
    var travel:PackedVector2Array=s.travel
    var z:float=travel[0].y
    for i in range(1,travel.size()):
        var a:=travel[i-1]
        var b:=travel[i]
        if now>=b.x:
            z=b.y
            continue
        z=lerpf(a.y,b.y,clampf((now-a.x)/maxf(.000000001,b.x-a.x),0.,1.))
        break
    var front:=_point(Vector2(z,0.))
    draw_line(_point(Vector2(-1.,0.)),front,C.PALE,2.4,true)
    var origin:=_point(Vector2(s.stop,0.))
    var hot:=false
    for row:Array in s.samples:
        if now<row[0]:continue
        var p:=_point(row[1])
        var light_:Color=C.TRAJECTORY if row[4] else C.INK
        var heat:=float(row[3])
        if row[4]:
            draw_line(origin,p,Color(light_,.38),1.1,true)
        if heat>0.:
            hot=true
            draw_circle(p,minf(6.,1.8+sqrt(heat)*.41),Color(C.DANGER,.56))
        if row[5]>0.:draw_circle(p,3.4,C.INK,false,1.,true)
        draw_circle(p,1.8 if row[4] else 2.5,light_)
    var status:="未接触" if not s.touched else "弹体破裂" if s.broken else "穿出" if s.remaining>0. else "未穿出"
    if now<s.openTime or (not s.broken and slider.value<1.):
        draw_circle(front,4.,C.PALE)
        status="行进中"
    elif s.broken:
        draw_circle(origin,6.,C.TRAJECTORY,false,1.8,true)
        draw_circle(origin,2.4,C.TRAJECTORY)
    var position:=diagram.position+Vector2(9.,16.)
    _label(position,"%.0f m/s"%s.speed,130.,C.MUTED,13)
    _label(position,UI.text(status),diagram.size.x-18.,C.INK,14,true)
    _label(Vector2(145.,diagram.end.y-5.),UI.text("受力点投影"),diagram.size.x-154.,C.MUTED,12,true)
    if hot:_label(Vector2(9.,diagram.end.y-5.),UI.text("破口受热"),135.,C.DANGER,12)
    _label(Vector2(0.,caption+21.),"%.3f ms"%(now*1000.),diagram.size.x,C.INK,14,true)

func _amount(label:String,value:float,x:float,y:float,width:float,color:Color)->void:
    _label(Vector2(x,y),UI.text(label),width*.57,C.MUTED,14)
    _label(Vector2(x,y),HISTORY.energy(value),width,color,15,true)

func _balance()->void:
    var s:=observed
    var x:=ledger.position.x
    var y:=ledger.position.y+16.
    var w:=ledger.size.x
    _amount("相对动能",s.incident,x,y,w*.48,C.INK)
    _amount("模拟储能",s.reserve,x+w*.52,y,w*.48,C.INK)
    var out:=float(s.escaped)+float(s.outHeat)+float(s.recoil)+float(s.air)
    var total:=float(s.incident)+float(s.reserve)
    var colors:=[C.PALE,C.MUTED,C.TEAL,C.TRAJECTORY,C.DANGER,C.RULE]
    var values:=[s.work,s.shell,s.remaining,s.dispersed,s.heat,out]
    var names:=["直接做功","弹体变形","穿出余能" if s.touched else "余能","破片做功","破口受热","其余能量"]
    var a:=x
    for i in values.size():
        var width:=w*float(values[i])/maxf(.0001,total)
        if width>0.:
            draw_rect(Rect2(a,y+10.,width,9.),colors[i])
            a+=width
        var start:=x+float(i%2)*w*.52
        var base:=y+43.+float(i>>1)*26.
        draw_rect(Rect2(start,base-10.,6.,10.),colors[i])
        _amount(names[i],values[i],start+11.,base,w*.48-11.,C.INK)
    tooltip_text=UI.text("空气耗散")+" "+HISTORY.energy(s.air)+"   "+UI.text("逸出")+" "+HISTORY.energy(s.escaped)+"\n"+UI.text("反冲")+" "+HISTORY.energy(s.recoil)+"   "+UI.text("未吸收热量")+" "+HISTORY.energy(s.outHeat)

func _draw()->void:
    if observed.is_empty():return
    _drawing(slider.value*float(observed.time))
    _balance()
