# 飞行模型与试验边界

## 动力学来源

PhysicalAirCombat 编译了 [FlightGear 2024.1 的 JSBSim 源码](https://gitlab.com/flightgear/flightgear/-/tree/f23dba62df7abce3355ea96d5713ad87cffeb907/src/FDM/JSBSim)，使用兼容的独立版 SimGear 属性树、文件与 XML 层。详细版本见[第三方清单](../third_party/README.md)。每架玩家机各持有一个 FGFDMExec，新架次主步长 1/480 秒，旧录像沿用记录的频率，独立积分位置、姿态、平动和转动。渲染代码没有写入姿态的接口。

[机体](../data/aircraft.json)和[发动机](../data/engines.json)的定义使用米、千克、牛顿或字段后缀标注的单位。以 `python tools/aircraft.py` 生成 [JSBSim 文件](../data/fdm/)和 C++ 机型常量，`--check` 用于检测漂移。JSBSim 结构坐标原点为设计重心，X 朝后，Y 向右，Z 向上。外部接口保留 SI 量和明确标注的角度。飞机俯仰、滚转和驾驶员右舵在输入层分别以抬头、右滚和向右为正。

## 参数可信度

| 数据 | 使用依据与边界 |
| --- | --- |
| F-20 | [Northrop 原型机概述](https://man.fas.org/dod-101/sys/ac/f-20.htm)、[厂商宣传册](https://usaf-sig.org/index.php/references/downloads/4-technical-orders/38-type-specific/97-f-20-tigershark-northrop?download=586%3Anorthrop-f-20-tigershark)与 [NASA 的测试构型](https://ntrs.nasa.gov/api/citations/19960054381/downloads/19960054381.pdf#page=110)对原型机与后续方案各有不同数据。采用单 F404、约 75.6 kN 加力推力、17.28 平方米参考面积和 2,050 千克游戏油箱容量。几何比例依据见[外形校准](geometry.md)。 |
| F-5E | 外形、几何和基准载荷按 [NASA-TM-SX-3556，表 I、II 和图 1](https://ntrs.nasa.gov/citations/19980227417)校准，翼展 8.13 米，参考面积 17.30 平方米，平均气动弦长 2.4557 米。动力和外形另参考 [Hickory Aviation Museum](https://www.hickoryaviationmuseum.org/aircraft/northrop-f-5-tiger-ii/)、[瑞士空军资料](https://www.vtg.admin.ch/dam/de/sd-web/0AJyLROoJgBb/84_003_d_e_PatrouilleSuisse2013_web.pdf#page=18)及[公开的机型概述](https://usaf-sig.org/index.php/references/downloads/4-technical-orders/38-type-specific/52-f-5-tiger-ii-northrop?download=111%3At-o-1f-5e-1-flight-manual-for-the-f-5e-f#page=16)。 |
| MiG-29A | 参考 [Aerospaceweb 的基础几何与配置表](https://aerospaceweb.org/aircraft/fighter/mig29/)及[9-12A 的外形数据](https://www.wardrawings.be/Modern/Site/Air/Poland/Fighters/MiG-29/MiG-29_9-12A.htm)。采用约 11.36 米翼展、38 平方米参考面积与双 RD-33。将 81.4 kN 作为单台加力推力设计值。 |
| 估算部分 | 除下述校准点外，空重、惯量、载荷限制、舵效、失速曲线、阻尼、随高度与马赫数变化的推力表、油耗、重心、轮胎、液压与启动时序都属于游戏模型。尚未获得两机完整风洞或试飞数据，不能用来预测真机性能、代替训练或指导操作。 |

### F-5E 载荷标定

取 NASA 表 II 的飞机全尺寸基准工况 1，无外挂、55% 内油、机炮弹药用尽。用已知载荷扣除模型油箱贡献，反算空机惯量，再通过 JSBSim 的质量平衡模块读回。三轴参考值分别为 4,610、52,063、55,317 kg·m²。求解器加载油箱后分别为 4,609.36、52,062.6、55,315.9 kg·m²。相对差均小于 0.1%。该数据用于拟合，无法独立验证其他挂载或失速行为。

## 机体寿命的小时基准

设置页的「设计寿命」给每种机体提供一个飞行小时基准。「已飞小时」表示当前机体的使用经历。相同的 2,000 小时，对米格-29A 相当于基准的 80%，对 F-15C 相当于 25%。达到基准不会在那一刻自动折翼。具体损伤仍由材料、载荷和连接状态决定。

表中「资料」采用公开的同型小时数，注明具体口径。「估算」包括同系列类比、运营记录和模拟假设。一个起降循环、一个飞行小时和一个日历年分别计量。大型客机有时同时给出小时和循环限制，模拟这里只用小时作为参考。所有数值仅用于游戏，不能判断现实飞机能否继续运行。

| 机体 | 基准（飞行小时） | 取值和依据 |
| --- | ---: | --- |
| F-20 | 4,000 | 估算。原型机缺少运营定寿数据，沿用 [F-5E 结构疲劳试验中的原设计值](https://www.mnd.gov.tw/en/File/30487#page=10)。 |
| MiG-29A | 2,500 | 资料。[《Take-Off》2011 年印度航展专刊第 24 页](https://firangionindia.wordpress.com/wp-content/uploads/2012/07/to-feb11-aero-india-2011.pdf#page=24)列明基本型的指定寿命，升级型的 4,000 小时另计。 |
| F-15C | 8,000 | 资料。[美国空军空战司令部](https://www.acc.af.mil/News/Article/1073678/nellis-f-15s-odometer-hits-10000-flight-hours/)记载早期要求为 4,000 小时。这里采用结构试验后延至 8,000 小时的标准，未套用个别机体突破一万小时的记录。 |
| 歼-7G | 3,000 | 估算。[《航空报》对陆英育的报道](https://news.sohu.com/20051019/n227243545.shtml)记载歼七系列总寿命由 1,800 小时增至 3,000 小时。这里借用系列值，大修间隔另计。 |
| 歼-10A | 4,000 | 估算。按[歼十系列结构寿命报道](https://mil.news.sina.com.cn/zhengming/2020-12-01/doc-iiznezxs4582212.shtml)提到的下限取整，未把疲劳试验的多倍加载当作可飞小时。 |
| 歼-8I | 2,000 | 估算。参考[早期歼-8A 的结构寿命报道](https://mil.sina.cn/sd/2017-12-04/detail-ifypikwt6770692.d.html)，取延寿前的量级。 |
| F-CK-1A 经国号 | 8,000 | 估算。[航空所所长邱祖湘受访时](https://def.ltn.com.tw/article/breakingnews/5290130)给出 IDF 系列设计小时数。未单独核实 A 型各批次。 |
| F-5A | 4,000 | 估算。参考 [Northrop 的 F-5E 疲劳试验计划](https://www.abbottaerospace.com/downloads/usdc-ad-a032-403-northrop-u-s-air-force-f-5e-aircraft-fatigue-structural-integrity-program/)和[原设计值](https://www.mnd.gov.tw/en/File/30487#page=10)，未套用加强型延寿数据。 |
| 歼-12 | 1,800 | 估算。[南京航空航天大学航空航天馆](https://njhkhtg.nuaa.edu.cn/2023/0805/c18250a316764/page.htm)记载该型只有试验机和原型机。采用[同期歼七系列早期值](https://news.sohu.com/20051019/n227243545.shtml)作为轻型机参照。 |
| 737-800 | 66,000 | 估算。按 [Aircraft Commerce 第 70 期的 737-800 利用率](https://www.aircraft-commerce.com/wp-content/uploads/aircraft-commerce-docs/Aircraft%20guides/737NG-600-700-800-900/ISSUE70_737NG_MTCE.pdf#page=1)，以年均 3,300 飞行小时和游戏假设的 20 年运营期相乘。[FAA 表格](https://www.govinfo.gov/content/pkg/FR-2010-11-15/html/2010-28363.htm)给 737NG 的 75,000 指循环数。 |
| 三叉戟 1E | 23,000 | 估算。[法恩伯勒航空科学信托的 G-AWZI 记录](https://airsciences.org.uk/aircraft-on-display-hawker-siddeley-trident-3-g-awzi/)列出这架三叉戟 3 累计飞行约 23,210 小时，着陆 19,482 次。将飞行小时向下取整用作同系列参照。 |
| 图-154M | 30,000 | 估算。[波兰调查报告的航空技术附件 4 第 84 页](https://www.gov.pl/attachment/38bb9575-3840-48ca-ae15-6bd39fe7efef#page=84)列出 101 号机适用的 30,000 飞行小时和 15,000 个航次。仅借用前一项。 |
| A340-313 | 80,000 | 估算。依据 [FAA 表中普通 A340-300 的默认有效范围](https://www.govinfo.gov/content/pkg/FR-2010-11-15/html/2010-28363.htm)，取 80,000 飞行小时，另有 20,000 循环。未采用 WV027 短程或 WV050 增强构型的数值。 |

[机型小时表](../data/service.json)逐条记录 `hours`、`estimated` 和 `reference`。修改后用 `python tools/aircraft.py` 同步[界面机队表](../data/fleet.json)与[原生常量](../src/aircraft/specs.inc)，再用 `python tools/aircraft.py --check` 核对。缺少已收录机型、非正整数小时、没有估算标志或依据为空时，生成器会报告具体机型。未收录的试验机可以保留未知值。

## 计算路径

- 升力系数按迎角表插值，结合跨声速修正、[襟翼和前缘增升](physical-world.md#襟翼和前缘增升)、地效、尾翼偏转、俯仰速率与剩余结构面积。阻力包括基础阻力、诱导阻力、波阻、侧滑、分离、外挂、起落架与损伤。滚转、俯仰和偏航采用独立力矩系数。大迎角和反向气流段是连续外推的模拟值。
- [涡轮发动机](https://wiki.flightgear.org/JSBSim_Engines)分别计算高低压转子、温度、燃油和推力。游戏的启动指令先检查电源、油门、供油、故障和启动器占用，转速达到条件后再打开供油。达到稳定工况后发电和液压供给可用。干推到加力有转速条件及过渡时间。
- 油箱与两组外挂分别计入质量和惯量。每个起落架有弹簧、阻尼、轮胎摩擦、转向或刹车。收放需要液压，轮载、超速和故障可阻止动作。
- 空中初始条件使用零步长动力学求解迎角、油门和纵向配平，目标是同时平衡纵向、法向和俯仰角加速度。解不收敛时报告不可配平。飞行中的辅助增稳通过真实舵面输入，补偿纬度、高度、地球曲率与东西向速度造成的法向载荷差异。
- 实际地形高度与初始高度使用统一海拔参考。当前飞行模型用机体下方局部切平面估算轮胎接触。地形源和垂直基准的误差会影响地面相交结果。

## 飞行辅助、自动驾驶与起始配平

机上自己的传动、感力、增稳和电传见[机载操纵系统](flight-controls.md)。本节的辅助是另外叠加的一层。

键鼠飞行辅助、定高定向和起始配平都只给出舵面请求。舵机速率、液压、气动和结构照常计算，辅助不会改写姿态或载荷。各机型共用一套公式，机型差别来自机体数据。下面的增益是拟合值，不代表任何一型真实飞控的参数。

| 环节 | 做法 | 依据的机体数据 |
| --- | --- | --- |
| 大型机与战斗机的区分 | 限制载荷低于 4 g 的机型使用较慢的俯仰增益，与是否开启辅助、由谁驾驶无关 | 限制载荷 |
| 俯仰阻尼与自动配平 | 阻尼随升降舵效能放大，自动配平的积分速度随俯仰惯量和动压放慢，避免比机体的俯仰响应更快 | 俯仰惯量、动压 |
| 推杆目标 | 增稳档推满杆时以推杆限额为目标，取拉杆限额的 44%，最多 3 g。过载告警使用同一个值 | 限制载荷 |
| 定向 | 航向差决定转弯率，转弯率按当时速度换算成坡度，坡度差决定滚转率，滚转率再换算成副翼 | 翼展、速度、副翼效能 |
| 定高 | 高度差决定爬升率，爬升率差决定过载增量，并补足坡度损失的升力 | 限制载荷 |
| 起始配平 | 同时求解迎角、油门和俯仰舵面。推力不足以平飞时保持油门，单独平衡升力和俯仰，并记录剩余的减速度 | 全部气动与推力数据 |

已知边界：

- 自动驾驶没有自动油门，推力不足时会减速。
- 歼-7G 与幻影 2000-5 在 3000 米、300 米每秒时，不开加力的推力不足以平飞，起始后会缓慢减速。
- 直接操纵、自动配平和最小增稳走各型自己的操纵系统。电传机有过载限制，机械操纵机型没有，高速猛拉仍可能拉断机体。
- 推杆限额的 44% 是全机队共用的拟合比例，没有逐型手册依据。

`control_survey` 逐型测量这些响应，`check` 只跑曾经出错的工况，并已加入 CTest：

```sh
build-sim/control_survey . check
build-sim/control_survey . B737-800        # 七档辅助，空油与满油
build-sim/control_survey . B737-800 pull   # 满杆拉、推各四秒
```

## 平尾弯曲与画面抖动

平尾按根部固定的悬臂梁弯曲，左右各算一次，鸭翼同法。截面取自 `data/shells/*.json` 的平尾剖面，盒段宽取弦长的 0.48、高取厚度的 0.79，与机翼相同。蒙皮厚度由该件质量的 32% 得出。刚度、广义质量和频率都由这些量积分，没有逐型系数。737 为 8.4 Hz、每千牛 1.7 mm，战斗机为 23–65 Hz。载荷是该面自身迎角与舵偏产生的法向力减去自重和过载惯性力，超过屈服应变后不再增大。

以前用整机俯仰力矩乘固定系数，再把整块平尾连根部上下平移。737 拉杆时平尾会在三分之一秒内从 −50 mm 跳到 +57 mm，看上去像机尾在抖。现在根部留在机身上，翼尖按载荷移动。

简化与已知边界：

- 画面用一个绕根肋的小转角代替三次弯曲形状，翼尖位移准确，翼中段略偏大。
- 平尾没有扭转自由度，全动平尾转轴的柔度没有单列。
- 弯曲只用该面自身的气动力。结构求解还会把整机力矩的对账余量按面积分给机身和平尾，两者相差可达数十千牛，尚未统一。
- 65 型中没有平尾剖面表的，用结构模块的矩形近似。

`shake_survey` 逐步检查 14 型拉杆后机翼是否停稳、平尾是否跳动。查其他工况用 `tools/shake.py flight`，查屏幕上的像素与仪表读数用 `native/tests/picture_shake.gd` 和 `tools/shake.py picture`。

## 复现试验

```sh
cmake -S . -B build-sim -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build-sim -j 4
ctest --test-dir build-sim --output-on-failure
ctest --test-dir build-sim -V -R "^flight$"
```

[回归测试](../tests/flight_checks.cpp)逐机执行断电与大油门联锁、冷机顺序启动、停机刹车、起飞收轮、加力、稳定平飞、滚转、拉杆、非对称推力、外挂质量变化、泄漏、失效和大迎角恢复。除 2,400 米高度、170 米/秒真空速的 90 秒稳定性试验，还组合三种高度、两档燃油、420 千克外挂检验配平，并拒绝超出范围的低速平飞解。它们检验内部一致性和回归。外部性能验证需要相同构型、气象、操作与原始试飞记录。
