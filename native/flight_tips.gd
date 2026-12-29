# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Cards use local simulator data only. They are never navigation advice.
const SPD=preload("res://airspeed_units.gd")
const ROUTER=preload("res://hardware.gd")
const BASICS:=[
    "想看机翼从哪里开始断？把回放退到第一次擦碰，固定机位后用左右键逐步观察。",
    "先看接触点，再看过载。翼尖的局部载荷可能远高于座舱仪表上的读数。",
    "在「机体撞地」中只改下沉速度。对比两次擦地后，哪一侧的翼尖先离开地面？",
    "换一个坡度再试同一组下沉速度，留意最先接触跑道的部件。",
    "试一次空油和一次带油触地。燃油同时影响质量、惯量和起火条件。",
    "擦碰后先检查挂架连接。正常投放外挂也会减轻飞机，但不会折断挂架。",
    "在回放中按 F 固定世界机位，按 Shift + F 把观察角度锁在机身上。",
    "看回放时按 Tab 收起曲线，按 H 隐藏面板。再按一次即可恢复。",
    "回放时间栏可以直接输入秒数。切换到物理步时，还能输入带小数的步号。",
    "在回放里先找过载峰值，再切到结构完整度。两条曲线的转折点未必重合。",
    "在回放里点击上一事件，看看发动机停转前，供油和过载发生了什么变化。",
    "一次擦碰可能跨过很多物理步。把播放速度调到 1/16 倍，观察裂口扩展。",
    "暂停后打开部件页，先选机身，再点同一区域查看里面的设备。",
    "部件页点空白处可回到整机概览。先看失效项，再结合飞行日志定位原因。",
    "双路液压下降时检查发动机转速。蓄压器还可能维持一段时间的操纵。",
    "反复动舵会消耗液压余量。用同一初始条件，对比动杆与静置两次记录。",
    "油量表还有读数，发动机却停转了？在日志里找断油记录，并检查当时的过载。",
    "短暂低过载和持续低过载对供油的影响不同。集油器能暂时补上流量缺口。",
    "仪表上的总油量不能说明每个油箱的取油口都浸在油里。",
    "收油门后留意转速表。推力、转子转速和油门杆的位置会先后变化。",
    "空中启动受阻时，在本模拟器里先查看供油、电源和油门位置提示。",
    "一台发动机停转后，检查方向舵配平和侧滑，再比较两边发动机的推力。",
    "检查外观时，在组件页切换到无涂装视图，更容易看清轮舱和舵缝。",
    "在透明结构视图里转到机腹，看看轮胎和支柱分别收进哪里。",
    "在标准外观和气动载荷视图之间切换，可以对比舵面位置和受力区域。",
    "用机体前方和后方两个角度检查舵面。两侧副翼在滚转时通常反向偏转。",
    "同一次操纵分别在低速和高速试一次。舵面承受的铰链力矩会随动压变化。",
    "对比直接操纵与增稳时，保持挂载、速度和杆量一致，记录松杆后的滚转速度。",
    "刚开始滚转和匀速滚转的受力不同。前者还要克服绕机身纵轴的转动惯量。",
    "把相同的质量放得更靠近翼尖，机体改变滚转速度时需要更大的力矩。",
    "持续转弯时观察机翼弯曲，松杆后留意弹性回振和残留变形。",
    "机翼受损后，偏航也可能来自左右阻力差。只看左右升力容易漏掉这个变化。",
    "减速时留意迎角的变化。相同质量下，要维持平飞通常需要更高的升力系数。",
    "比较两次转弯时，先确认高度和真空速，避免把初始条件的差别算进操纵性能。",
    "相同真空速下，空气密度下降会减小动压。试着在不同高度比较舵面响应。",
    "顺风可以增加地速。查看飞行数据时先看清读数使用的是地速还是真空速。",
    "山地飞行时同时观察海拔和离地高度。两者的差就是当前位置的地面标高。",
    "航图按住左键或右键拖动平移，滚轮缩放。左键双击回到本机附近。",
    "在手册里输入机场代码，再从不同跑道端观察同一片地形。",
    "手册和设置左上方的箭头可以收起目录，为图鉴和地图留出空间。",
    "切换机型后先核对内油百分比。同为半油，不同机型带上的燃油质量可能差很大。",
    "在配置页直接输入内油公斤数，左侧百分比和参数卡会一起变化。",
    "把挂载改为空载，再检查推重比。记录对比时别忘了内油和起飞质量。",
    "想看性能随高度的变化，展开机体参数卡，再比较不同高度的曲线。",
    "推重比是瞬时推力与重量之比。比较两架飞机时请保持相同的高度和速度条件。",
    "飞行员耐受和机体强度是两个独立的设置。关闭黑视后，结构仍然会受力。",
    "绝对可靠只关闭随机故障。受力、断油、进水和碰撞仍然会损伤飞机。",
    "外设与按键支持按键名搜索。输入 Ctrl 可以查找使用它的组合键。",
    "给一个动作添加第二个绑定后，键盘和摇杆都可以执行它。",
    "在轴与校准中慢慢移动摇杆，先看原始输入，再调整死区与曲线。",
    "操纵轴小窗同时显示输入和舵面位置。两者分开时，可以检查液压与舵机行程。",
    "弹射需要三次独立按压。按住不放不会计作三次确认。",
    "发动机熄火时飞机仍有动能。比较停转时刻与液压告警出现的时刻。",
    "测卡顿时先让性能面板收集至少 100 帧，再读 1% Low。",
    "性能图的蓝线是帧耗时，绿线是模拟与记录耗时。拖动标题可以给飞机让出位置。",
    "画面帧率和物理步率使用不同的时钟。一次画面更新可以包含多个物理步。",
    "按 Alt + Shift + F 打开性能面板。对比正常飞行与大量碎片落地时的曲线。",
    "标记与信息页可以单独选择机型、距离、高度和速度。只保留需要的字段能减少遮挡。",
    "想让天空干净一些，可以关闭画面内标签，保留画面外方向提示。",
    "在配置和沙盒中使用相同的燃油量，便于核对受损后剩余的质量。",
    "飞行智能体可以读当前架次数据。提问时带上具体时刻，更容易对齐日志。",
    "从上次出现异常的时刻向前倒放，寻找第一条报警，往往比看最后的机体更有用。",
    "发生近距事件时，查看做功和结构变化。旁边的闪光本身不能证明已经接触机体。",
    "撞击后小块蒙皮和厚重发动机的减速不同。回放里可以固定在接触点做比较。",
    "水上试验时注意进气口和水面的位置。带坡度入水时，两侧可能先后接触。",
    "高频录制会占用磁盘空间。长时间试飞前，可以先整理不再需要的旧回放。",
    "设置搜索会定位到具体选项。试试搜索黑视、航迹或者机组。",
    "浅色主题适合明亮环境，也可以让外观跟随系统或日出日落切换。",
    "在「测试」中选择 AI 机体时，外部镜头可以观察它的结构和接触过程。"
]

var groups:Dictionary={}
var seen:Dictionary={}

func add(category:String,text:String)->void:
    if text.is_empty() or seen.has(text):return
    if not groups.has(category):groups[category]=[]
    groups[category].append(text)
    seen[text]=true

func populate(fleet:Dictionary,fields:Array,id:String="")->void:
    for item in BASICS:add("试飞提示",item)
    for action in ROUTER.ACTIONS:
        var keys:Array=ROUTER.STICK_PRESET.get(action,[]).filter(func(k):return not k.contains(":"))
        if keys.is_empty():continue
        var name_:String=ROUTER.ACTIONS[action]
        add("默认按键","%s    %s。可在外设与按键中搜索「%s」重新绑定。"%["  /  ".join(keys),name_,name_])
    var models:=fleet.keys()
    models.sort()
    for code in models:
        var p:Dictionary=fleet[code]
        var span:=float(p.span_m)
        var area:=float(p.area_m2)
        var mass:=float(p.mass_empty_equipped_kg)
        var fuel:=float(p.fuel_capacity_kg)
        var length:=float(p.length_m)
        var name_:=preload("res://designations.gd").short_name(code)
        var lever:=absf(float(p.contact_m[1])-float(p.contact_m[2]))
        var ratio:=span*span/area
        add("机型数据","%s 的翼展 %.2f 米，机长 %.2f 米。正面和侧面的轮廓，哪个方向占用的空间更大？"%[name_,span,length])
        add("机翼","%s 的参考翼面积为 %.1f 平方米。按翼展平方除以翼面积计算，展弦比约 %.2f。"%[name_,area,ratio])
        add("载荷","%s 从半油加到满油，质量增加约 %.0f 千克。相同过载下，机翼还要承担这部分重量。"%[name_,fuel*.5])
        add("翼载荷","按模拟器的空机和内油数据，%s 半油、无外挂时的翼载荷约为 %.0f 千克每平方米。"%[name_,(mass+.5*fuel)/area])
        add("惯量","%s 的滚转参考惯量约为 %.0f 千克·平方米。惯量越大，相同力矩产生的角加速度越小。"%[name_,p.inertia_kg_m2[0]])
        add("起落架","%s 的前轮与主轮纵向相距约 %.2f 米。前后轮同时接地时，支点间距会影响载荷分配。"%[name_,lever])
        add("机型数据","%s 使用 %d 台 %s。这里列的是模拟器建模参数，具体批次可能有差异。"%[name_,p.engine_count,p.engines[0].id])
        add("配重","%s 的内油容量约 %.0f 千克，占满油无外挂质量的 %.1f%%。飞行途中这个比例会持续下降。"%[name_,fuel,100.*fuel/(mass+fuel)])
        add("转动","按 %s 的参考惯量计算，俯仰轴惯量约为滚转轴的 %.1f 倍，两个方向的杆感会有区别。"%[name_,p.inertia_kg_m2[1]/p.inertia_kg_m2[0]])
        var arm:=span*.5
        add("滚转","%s 以每秒 90 度的角速度滚转时，距纵轴 %.2f 米的点相对轴线每秒会走过 %.1f 米。"%[name_,arm,arm*PI*.5])
        add("载荷","%s 在半油无外挂、水平匀速飞行时，若忽略推力的竖直分量，需约 %.1f 千牛升力。"%[name_,(mass+.5*fuel)*.00980665])
        add("机型对照","%s 的参考主轮间距约 %.2f 米，约占翼展的 %.1f%%。可用这两个尺寸核对正面轮廓。"%[name_,p.contact_m[3]*2.,p.contact_m[3]*200./span])
    var visited:Dictionary={}
    for base in fields:
        var name_:=str(base.name)+" "+str(base.end)
        add("跑道辨认","在航图中找%s。它的另一端标为 %s，模拟跑道长 %d 米、宽 %d 米。"%[name_,base.opposite,base.length,base.width])
        add("机场观察","%s 的场景标高是 %d 米。飞越跑道时，比较海拔和离地高度的差值。"%[name_,base.alt])
        for wind in [0,90,180,270]:
            var angle:=deg_to_rad(wind-float(base.heading))
            var cross:=5.*sin(angle)
            var head:=5.*cos(angle)
            var cross_text:="几乎没有侧风" if absf(cross)<.05 else ("右" if cross>0 else "左")+"侧风约 "+SPD.format_speed(absf(cross),id,1)
            var along:="沿跑道分量接近零" if absf(head)<.05 else ("顶风" if head>0 else "顺风")+"约 "+SPD.format_speed(absf(head),id,1)
            add("风向练习","在%s，若风从 %03d° 吹来，风速 %s，%s，%s。"%[name_,wind,SPD.format_speed(5.,id,1),cross_text,along])
        if visited.has(base.id):continue
        visited[base.id]=true
        var dests:Dictionary={}
        for dest in fields:
            if dest.id==base.id or dests.has(dest.id):continue
            dests[dest.id]=true
            var east:float=(dest.lon-base.lon)*cos(deg_to_rad(.5*(dest.lat+base.lat)))
            var north:float=dest.lat-base.lat
            var km:=Vector2(east,north).length()*111.195
            var heading:=roundi(rad_to_deg(atan2(east,north))+360.)%360
            add("航图练习","从%s到%s，地图直线距离约 %.0f 千米，方向约 %03d°。打开航图找一找沿途的地标。"%[base.name,dest.name,km,heading])
    for speed in [90,120,150,180,210,240,270,300]:
        for bank in [20,30,45,60,70]:
            var angle:=deg_to_rad(bank)
            var radius:float=speed*speed/(9.80665*tan(angle))
            add("转弯练习","理想协调平飞转弯，真空速 %s、坡度 %d° 时，半径约 %.2f 千米，过载约 %.2f g。"%[SPD.format_speed(speed,id,1),bank,radius*.001,1./cos(angle)])
        for rate in [30,60,120,180,240,360,480,540,720]:
            add("回放读数","以 %s 匀速飞行，%d Hz 的记录中每一步约移动 %.2f 米。细小接触可能发生在两步之间。"%[SPD.format_speed(speed,id,1),rate,float(speed)/rate])

func pick()->Array:
    var rng:=RandomNumberGenerator.new()
    rng.randomize()
    var categories:=groups.keys()
    var category:String="试飞提示" if rng.randf()<.38 else categories[rng.randi_range(0,categories.size()-1)]
    var choices:Array=groups[category]
    return [category,choices[rng.randi_range(0,choices.size()-1)]]
