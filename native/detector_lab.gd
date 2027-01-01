# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## An educational optical bench. The coloured masks and response curves are
## synthetic exhibits, with no targeting, steering or operational data.
const DT:=1./120.
const WINDOW:=360
# family, display colour, aperture pattern, cooling demonstration.
# Patterns describe the gallery wheel only.
const MODELS:={
    10:["硫化铅类","eeac56",0,0],
    11:["早期红外","df8a52",1,0],
    12:["早期红外","ffbc70",1,0],
    43:["早期红外","ffbc70",1,0],
    13:["红外","48caad",2,1],
    14:["红外","85dfc2",3,1],
    2:["锑化铟类","64c8ff",2,1],
    3:["锑化铟类","67e1ea",3,2],
    4:["红外","ac9bf7",1,1],
    5:["红外","c7a3fb",3,2],
    15:["红外","7bd8d6",2,2],
    6:["半主动雷达","95cf90",4,0],
    42:["半主动雷达","95cf90",4,0],
    7:["半主动雷达","b6d782",4,0],
    16:["主动雷达","95cddc",5,0],
    26:["主动雷达","99d6b1",5,0],
    29:["红外训练模型","80ced9",2,0],
    30:["主动雷达","99d6b1",5,0],
    35:["主动雷达","a9cfe1",5,0],
    37:["主动雷达","95cddc",5,0],
    38:["主动雷达","95cddc",5,0],
    39:["成像红外","92dbc4",6,2],
    40:["红外","f4bb80",2,1],
    41:["成像红外","64c8ff",6,2],
    31:["红外训练模型","80ced9",2,0]}
const COOLING:=["自然散热","有限冷源","循环制冷"]
const PATTERNS:=["径向扇区","错位双环","斜纹盘","交错环带","外部照射","自身回波","光敏阵列"]
var code:=0
var tint:=Color.WHITE
var pattern:=0
var cooling:=0
var enabled:=true
var power:=true
var cooler:=true
var illuminated:=true
var ambient:=22.
var housing:=22.
var element:=22.
var energy:=240.
var cold_store:=440.
var phase:=0.
var angular_speed:=0.
var spot:=Vector2(.69,-.32)
var source:=.8
var transmitted:=0.
var signal_level:=0.
var power_draw:=0.
var trace:=PackedVector2Array()
var remainder:=0.
var joules_used:=0.
var ambient_heat:=0.
var heat_pumped:=0.
const HOUSING_CAPACITY:=10.
const SENSOR_CAPACITY:=2.5

func _init(type:int)->void:
    code=type
    enabled=MODELS.has(code)
    if not enabled:return
    var p:Array=MODELS[type]
    tint=Color(p[1])
    pattern=p[2]
    cooling=p[3]
    bands=rings()
    trace.resize(WINDOW)

static func radio_type(id:int)->bool:
    return MODELS.has(id) and MODELS[id][2] in [4,5]

func radar()->bool:
    return radio_type(code)

func active_radar()->bool:
    return pattern==5

func imaging()->bool:
    return pattern==6

func principle()->String:
    if active_radar():
        return "主动雷达自带发射器，接收目标反射回来的信号。展台可改变反射强度，断电时发射和接收都会停止。"
    if radar():
        return "半主动雷达接收来自其他发射器的照射回波。遮挡照射路径，观察接收信号的衰减。"
    if imaging():
        return "成像红外通过阵列记录各方向的亮度。拖动光点观察不同单元的读数。展台将双波段简化为一幅图像。"
    return "红外展台用转动的遮光盘演示光信号调制。拖动光点、改变冷却条件，观察入射和输出。盘面是教学示意。"

# The diagram samples the same source as the bench. A point spread over a
# few adjacent cells shows the transition at the edge of the field.
const GRID:=13
func cell_input(x:int,y:int)->float:
    var q:=Vector2(2*x+1-GRID,2*y+1-GRID)/float(GRID)
    if not illuminated or q.length_squared()>1.:return 0.
    return source*exp(-q.distance_squared_to(spot)*44.)

func _brightest()->float:
    var centre:=Vector2i((spot+Vector2.ONE)*(.5*GRID))
    var peak:=0.
    for y in range(maxi(0,centre.y-1),mini(GRID,centre.y+2)):
        for x in range(maxi(0,centre.x-1),mini(GRID,centre.x+2)):
            peak=maxf(peak,cell_input(x,y))
    return peak

func running()->bool:
    return enabled and power and energy>0.

# Radius bands and opening limits used both by the diagram and the samples.
func rings()->Array:
    match pattern:
        0:return [[.13,.98,5,.48,0.]]
        1:return [[.13,.55,4,.47,0.],[.55,.98,4,.59,.64]]
        2:return [[.13,.40,7,.38,.12],[.40,.70,7,.49,.25],[.70,.98,7,.61,.39]]
        3:return [[.13,.33,3,.62,.1],[.33,.62,6,.45,.4],[.62,.98,9,.56,.14]]
    return []

func aperture(point:Vector2)->float:
    var r:=point.length()
    if r>=1.:return 0.
    if radar():return 1. if illuminated and (not active_radar() or running()) else 0.
    if imaging():return 1. if illuminated else 0.
    for band in bands:
        if r<band[0] or r>=band[1]:continue
        var angle:=fposmod(point.angle()-phase-float(band[4]),TAU)
        return 1. if fposmod(angle*float(band[2])/TAU,1.)<float(band[3]) else 0.
    return 0.

var bands:Array

func advance(seconds:float)->void:
    if not enabled or seconds<=0.:return
    remainder+=seconds
    while remainder+1.e-10>=DT:
        _step()
        remainder-=DT

func _step()->void:
    var powered:=running()
    var active:=cooler and powered and cooling>0 and cold_store>0.
    var demand:=0.
    if powered:
        demand=(1.5 if active_radar() else .95 if radar() else .72)+(.91 if active else 0.)
    var drawn:=minf(energy,demand*DT)
    energy-=drawn
    joules_used+=drawn
    power_draw=drawn/DT
    # Two lumped thermal nodes. Electrical work returns as heat. Pumped
    # heat leaves one node and enters the other, including the last step.
    var natural:=(ambient-housing)*.75*DT
    var conduction:=(housing-element)*.135*DT
    var pumped:=0.
    if active:
        var cop:=1.55 if cooling==1 else 2.1
        pumped=minf(cold_store,drawn*cop/(1.+.014*maxf(0.,housing-element)))
        if cooling==1:cold_store-=pumped
    ambient_heat+=natural
    heat_pumped+=pumped
    housing+=(natural-conduction+pumped+.85*drawn)/HOUSING_CAPACITY
    element+=(conduction-pumped+.15*drawn)/SENSOR_CAPACITY
    if not radar() and not imaging():
        angular_speed=lerpf(angular_speed,1.27 if powered else 0.,1.-exp(-DT/.22))
        phase=fposmod(phase+angular_speed*DT,TAU)
    # Integrate a finite light spot over the actual mask. The radio bench
    # shows a varying external illumination sample without an optical wheel.
    var fraction:=0.
    if radar():fraction=aperture(Vector2.ZERO)
    elif illuminated and not imaging():
        fraction=aperture(spot)*2.
        for k in 8:
            fraction+=aperture(spot+Vector2.from_angle(k*TAU/8.)*.052)
        fraction*=.1
    transmitted=_brightest() if imaging() else source*fraction
    var thermal_gain:=1. if radar() else clampf(.76-.009*(element-12.),.12,1.)
    var target:=transmitted*thermal_gain if powered else 0.
    signal_level=lerpf(signal_level,target,1.-exp(-DT/(.049 if cooling==0 else .032)))
    trace.remove_at(0)
    trace.append(Vector2(transmitted,signal_level))

func balance_error()->float:
    return (housing-22.)*HOUSING_CAPACITY+(element-22.)*SENSOR_CAPACITY-joules_used-ambient_heat
