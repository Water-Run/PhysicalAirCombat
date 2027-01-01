# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## An educational optical bench. The coloured masks and response curves are
## synthetic exhibits, with no targeting, steering or operational data.
const WINDOW:=360
# Only the name and display tint belong to the page. The native model
# owns the apertures, pixel response, thermal budget and decay.
const MODELS:={
    10:["硫化铅类","eeac56"],
    11:["早期红外","df8a52"],
    12:["早期红外","ffbc70"],
    43:["早期红外","ffbc70"],
    13:["红外","48caad"],
    14:["红外","85dfc2"],
    2:["锑化铟类","64c8ff"],
    3:["锑化铟类","67e1ea"],
    4:["红外","ac9bf7"],
    5:["红外","c7a3fb"],
    15:["红外","7bd8d6"],
    6:["半主动雷达","95cf90"],
    42:["半主动雷达","95cf90"],
    7:["半主动雷达","b6d782"],
    16:["主动雷达","95cddc"],
    26:["主动雷达","99d6b1"],
    29:["红外训练模型","80ced9"],
    30:["主动雷达","99d6b1"],
    35:["主动雷达","a9cfe1"],
    37:["主动雷达","95cddc"],
    38:["主动雷达","95cddc"],
    39:["成像红外","92dbc4"],
    40:["红外","f4bb80"],
    41:["成像红外","64c8ff"],
    31:["红外训练模型","80ced9"]}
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
var energy:=0.
var cold_store:=0.
var battery:=0.
var sink:=0.
var period:=0.
var skirt:=0.
var phase:=0.
var angular_speed:=0.
var spot:=Vector2(.69,-.32)
var second:=Vector2(-.55,.27)
var paired:=false
var observed:=Vector2.ZERO
var gain:=1.
var input_light:=0.
var heat_error:=0.
var pixels:=PackedFloat64Array()
var device:RefCounted
var bands:Array
static var layouts:Dictionary={}
var source:=.8
var transmitted:=0.
var signal_level:=0.
var power_draw:=0.
var trace:=PackedVector2Array()
var remainder:=0.
var joules_used:=0.
var ambient_heat:=0.
var heat_pumped:=0.
const GRID:=13

static func profile(type:int)->Dictionary:
    if layouts.has(type):return layouts[type]
    if not ClassDB.class_exists("FlightDetector"):return {}
    var probe:RefCounted=ClassDB.instantiate("FlightDetector")
    var layout:Dictionary=probe.configure(type)
    layouts[type]=layout
    return layout

func _init(type:int)->void:
    code=type
    enabled=MODELS.has(type) and ClassDB.class_exists("FlightDetector")
    if not enabled:return
    device=ClassDB.instantiate("FlightDetector")
    var setup:Dictionary=device.configure(type)
    enabled=not setup.is_empty() and int(setup.get("grid",0))==GRID
    if not enabled:return
    layouts[type]=setup
    tint=Color(MODELS[type][1])
    pattern=setup.pattern
    cooling=setup.cooling
    bands=setup.bands
    battery=setup.battery
    sink=setup.sink
    period=setup.period
    skirt=setup.skirt
    trace.resize(WINDOW)
    refresh()

static func radio_type(id:int)->bool:
    return int(profile(id).get("pattern",-1)) in [4,5]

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

func cell_input(x:int,y:int)->float:
    if x<0 or x>=GRID or y<0 or y>=GRID or pixels.size()!=GRID*GRID:return 0.
    return pixels[y*GRID+x]

func running()->bool:
    return enabled and power and energy>0.

func refresh(steps:=0)->void:
    if not enabled:return
    var flags:=int(power)+2*int(cooler)+4*int(illuminated)+8*int(paired)
    var result:Dictionary=device.observe(steps,spot,second,source,ambient,flags)
    if result.is_empty():return
    housing=result.housing
    element=result.element
    energy=result.energy
    cold_store=result.cold
    phase=result.phase
    angular_speed=result.omega
    power_draw=result.watts
    joules_used=result.used
    ambient_heat=result.ambient
    heat_pumped=result.pumped
    heat_error=result.error
    input_light=result.input
    transmitted=result.transmitted
    signal_level=result.output
    observed=result.spot
    gain=result.gain
    if imaging():pixels=result.pixels
    var batch:PackedVector2Array=result.trace
    if batch.size()>0:
        # Update the history once per display frame. The optical time step
        # never depends on the refresh rate or the size of the plot.
        trace=trace.slice(batch.size())
        trace.append_array(batch)

func advance(seconds:float)->void:
    if not enabled or not is_finite(seconds) or seconds<=0.:return
    remainder+=seconds
    var count:=floori((remainder+1.e-11)/period)
    if count==0:return
    remainder=maxf(0.,remainder-count*period)
    while count>0:
        var batch:=mini(count,WINDOW)
        refresh(batch)
        count-=batch

func balance_error()->float:
    return heat_error
