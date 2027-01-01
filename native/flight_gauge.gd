# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const SPD=preload("res://airspeed_units.gd")
## Four independent instruments. All forms consume the same SI sample.
## The chosen unit only affects the scale, text and needle conversion.
const C=preload("res://carbon.gd")
const KEYS:=["meter_a","meter_b","meter_c","meter_d"]
const SOURCES:={"cas":"校准空速","tas":"真空速","ground":"地速","mach":"马赫数",
    "altitude":"海拔高度","agl":"离地高度","climb":"升降率","heading":"航向",
    "nz":"法向过载","alpha":"迎角","beta":"侧滑角","fuel":"机内油量",
    "qbar":"动压","rpm":"1 号发动机转速","temperature":"1 号发动机排温","volts":"母线电压"}
const UNITS:={"auto":"跟随设置","kmh":"km/h","knots":"kt","mps":"m/s","mph":"mph",
    "m":"m","ft":"ft","fpm":"ft/min","kg":"kg","lb":"lb","kpa":"kPa","psi":"psi","c":"°C","f":"°F"}
const STYLES:={"dial":"指针表","digital":"数字表","tape":"垂直带式","cluster":"三表组合"}
const FORMS:={"round":"圆形","square":"方形"}
const WHEN:={"always":"始终","outside":"机外","inside":"座舱","airborne":"离地后","ground":"接地时",
    "gear":"放起落架时","approach":"进近时","warning":"过载或失速时"}
const SETS:={"cruise":"巡航监测","approach":"着陆进近","loads":"受力观测","energy":"动力与能源","speed":"速度对照","clear":"清除附加仪表"}
const PRESETS:={
    "cruise":[["tas","cluster","square","altitude","mach"],["heading","dial","round"],["fuel","digital","square"]],
    "approach":[["cas","tape","square"],["climb","dial","round"],["agl","cluster","square","alpha","ground"]],
    "loads":[["nz","dial","round"],["qbar","cluster","square","alpha","beta"],["climb","digital","square"]],
    "energy":[["rpm","dial","round"],["temperature","cluster","square","fuel","volts"]],
    "speed":[["cas","dial","round"],["tas","dial","square"],["ground","digital","square"],["mach","digital","round"]],
    "clear":[]}
const PLACEMENT:=[Vector2(0.,.08),Vector2(1.,.08),Vector2(1.,.9),Vector2(0.,.9)]
const OPTIONS:=["source","style","form","unit","condition","second","third"]
var option:Dictionary={}
var sample:Array=[]
var aux:Array=[]
var extra:Array=[]
var kind:=""

static func defaults(index:int)->Dictionary:
    return {"source":["cas","tas","ground","nz"][index],"unit":"auto","style":"dial","form":"round",
        "condition":"always","second":"altitude","third":"climb"}

static func units_for(source:String)->Array:
    match source:
        "ground","cas","tas":return ["auto","kmh","knots","mps","mph"]
        "altitude","agl":return ["auto","m","ft"]
        "climb":return ["auto","mps","fpm"]
        "fuel":return ["auto","kg","lb"]
        "qbar":return ["auto","kpa","psi"]
        "temperature":return ["auto","c","f"]
    return ["auto"]

static func configure(item:Dictionary,patch:Dictionary)->bool:
    var allowed:={"style":STYLES,"form":FORMS,"condition":WHEN,"source":SOURCES,"second":SOURCES,"third":SOURCES}
    for field in allowed:
        if patch.has(field) and not allowed[field].has(patch[field]):return false
    for field in allowed:
        if patch.has(field):item[field]=patch[field]
    if patch.has("unit"):item.unit=patch.unit
    if not item.unit in units_for(item.source):
        if patch.has("unit"):return false
        item.unit="auto"
    # A vertical scale or combined panel needs rectangular clipping.
    if item.style in ["tape","cluster"]:item.form="square"
    return true

static func dimensions(item:Dictionary)->Vector2:
    if item.style=="cluster":return Vector2(244,148)
    if item.style=="tape":return Vector2(143,209)
    if item.style=="digital" and item.form=="square":return Vector2(174,91)
    return Vector2(172,172)

static func matches(condition:String,hud:Control)->bool:
    var state:Dictionary=hud.state
    match condition:
        "outside":return not hud.camera.inside()
        "inside":return hud.camera.inside()
        "ground":return state.get("wow",false)
        "airborne":return not state.get("wow",false)
        "gear":return state.get("gearDown",false)
        "approach":return state.get("approach",false)
        "warning":return state.get("stalls",false) or state.get("overload",false)
    return true

# [caption, value, units, dial min, dial max, decimals]. Ranges are
# display scales. Values beyond a stop remain readable numerically.
static func measure(source:String,choice:String,h:Dictionary,p:Dictionary,system:int)->Array:
    var imperial:=system==2 or (system==0 and str(p.get("id","")).begins_with("F-"))
    var value:=float(h.get(source,0.))
    var unit:=choice
    var lo:=0.
    var hi:=100.
    var decimals:=0
    var label:String=SOURCES[source]
    match source:
        "ground","tas","cas":
            if source=="ground":
                var v:Array=p.velocity
                value=Vector2(v[0],v[2]).length()
            if choice=="auto":unit="knots" if SPD.use_knots(str(p.get("id","")),system) else "kmh"
            var factor:=float({"knots":1.94384449,"kmh":3.6,"mps":1.,"mph":2.236936}[unit])
            value*=factor
            hi=ceil(maxf(value,160.*factor)/(100. if unit!="mps" else 50.))*(100. if unit!="mps" else 50.)
        "climb":
            if choice=="auto":unit="fpm" if imperial else "mps"
            if unit=="fpm":value*=196.850394
            else:decimals=1
            hi=6000. if unit=="fpm" else 30.
            lo=-hi
        "altitude","agl":
            if choice=="auto":unit="ft" if imperial else "m"
            if unit=="ft":value*=3.2808399
            hi=50000. if unit=="ft" else 16000.
            if source=="agl" and value<1000.:hi=1000.
        "fuel":
            if choice=="auto":unit="lb" if imperial else "kg"
            if unit=="lb":value*=2.20462262
            hi=maxf(5000.,ceil(value/5000.)*5000.)
        "nz":unit="g";lo=-4.;hi=10.;decimals=2
        "mach":unit="M";hi=2.5;decimals=3
        "alpha","beta":unit="°";lo=-30.;hi=30.;decimals=1
        "heading":unit="°";value=fposmod(value,360.);hi=360.
        "qbar":
            if unit=="auto":unit="psi" if imperial else "kpa"
            value*=.000145037738 if unit=="psi" else .001
            hi=10. if unit=="psi" else 70.
            decimals=2
        "volts":unit="V";hi=32.;decimals=1
        "rpm","temperature":
            var engines:Array=h.get("engines",[])
            label=preload("res://aircraft_inventory.gd").engine_name(str(p.get("id","")),0)+(" 转速" if source=="rpm" else " 排温")
            var e:Dictionary={} if engines.is_empty() else engines[0]
            if source=="rpm":
                unit="%";value=e.get("n2",0.);hi=115.;decimals=1
            else:
                value=e.get("egt",0.)
                if unit=="auto":unit="c"
                if unit=="f":value=value*1.8+32.
                hi=2000. if unit=="f" else 1100.
    return [label,value,str(UNITS.get(unit,unit)),lo,hi,decimals]

func read(hud:Control)->void:
    if option.is_empty() or hud.state.is_empty():return
    var units:=int(hud.settings.get("units",0))
    sample=measure(option.source,option.unit,hud.state,hud.p,units)
    if option.style=="cluster":
        aux=measure(option.second,"auto",hud.state,hud.p,units)
        extra=measure(option.third,"auto",hud.state,hud.p,units)
    queue_redraw()

func _label(value:String,center:Vector2,px:int,ink:Color,strong:=false,max_width:=165.)->void:
    value=C.UI.text(value)
    var font:=C.font(1 if strong else 0)
    var w:=font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    while w>max_width and px>10:
        px-=1
        w=font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    draw_string(font,center+Vector2(-w*.5,(font.get_ascent(px)-font.get_descent(px))*.5),value,
        HORIZONTAL_ALIGNMENT_LEFT,-1,px,ink)

static func _value(row:Array)->String:
    return String.num(row[1],row[5])

func _draw()->void:
    if sample.is_empty():return
    var mid:=size*.5
    var circular:bool=option.form=="round"
    var low:float=sample[3]
    var high:float=sample[4]
    var reading:float=sample[1]
    var fraction:=clampf((reading-low)/(high-low),0.,1.)
    if circular:
        draw_circle(mid,85.,C.FLOATING,true,-1.,true)
        draw_arc(mid,84.,0.,TAU,96,C.RULE,1.8,true)
    else:
        draw_rect(Rect2(Vector2.ZERO,size),C.FLOATING)
        draw_rect(Rect2(0,0,3,size.y),C.PALE)
    match option.style:
        "dial":
            var begin:=PI*.76
            var sweep:=PI*1.48
            draw_arc(mid,72.,begin,begin+sweep,85,C.RULE,3.,true)
            if fraction>.001:draw_arc(mid,72.,begin,begin+sweep*fraction,85,C.PALE,3.,true)
            for k in 41:
                var u:=k/40.
                var d:=Vector2.from_angle(begin+u*sweep)
                draw_line(mid+d*66.,mid+d*(57. if k%5==0 else 62.),C.INK if k%5==0 else C.MUTED,1.5,true)
                if k%10==0:_label(String.num(lerpf(low,high,u),1 if high<5. else 0),mid+d*46.,11,C.MUTED,false,36.)
            var needle:=Vector2.from_angle(begin+sweep*fraction)
            draw_line(mid-needle*9.,mid+needle*65.,C.PALE,3.,true)
            draw_circle(mid,5.,C.PALE)
            draw_circle(mid,2.,C.BASE)
            _label(sample[0],mid+Vector2(0,-18),13,C.INK,true,80.)
            _label(_value(sample),mid+Vector2(0,23),23,C.INK,true,76.)
            _label(sample[2],mid+Vector2(0,53),13,C.PALE)
        "cluster":
            _label(sample[0],Vector2(65,20),15,C.MUTED)
            _label(_value(sample),Vector2(84,53),32,C.INK,true,134.)
            _label(sample[2],Vector2(190,53),17,C.PALE)
            draw_line(Vector2(13,80),Vector2(231,80),C.RULE)
            draw_line(Vector2(122,87),Vector2(122,138),C.RULE)
            for side in 2:
                var x:=63.+side*116.
                var v:=aux if side==0 else extra
                if v.is_empty():continue
                _label(v[0],Vector2(x,98),13,C.MUTED)
                _label(_value(v)+" "+v[2],Vector2(x,123),17,C.INK,true,108.)
        "tape":
            _label(sample[0],Vector2(mid.x,17),15,C.INK,true)
            var step:=pow(10.,floorf(log((high-low)/8.)/log(10.)))
            var base:=floorf(reading/step)*step
            for i in range(-4,5):
                var v:=base+float(i)*step
                var y:=104.-(v-reading)/step*19.
                if y<33. or y>174.:continue
                draw_line(Vector2(91,y),Vector2(99,y),C.MUTED,1.5)
                _label(String.num(v,2 if step<1 else 0),Vector2(118,y),12,C.MUTED,false,42.)
            draw_rect(Rect2(7,85,82,38),C.TINT)
            draw_colored_polygon(PackedVector2Array([Vector2(88,93),Vector2(97,104),Vector2(88,115)]),C.PALE)
            _label(_value(sample),Vector2(49,104),23,C.INK,true,75.)
            _label(sample[2],Vector2(mid.x,191),15,C.PALE)
        _:
            _label(sample[0],mid-Vector2(0,27),15,C.MUTED)
            _label(_value(sample),mid+Vector2(0,1),29,C.INK,true,128.)
            _label(sample[2],mid+Vector2(0,29),14,C.PALE)
