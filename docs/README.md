[项目首页](../README.md)　/　[飞行速查](quick-flight.md)　/　[五轮进度与缺口](status.md)　/　[试玩与更新](releases.md)　/　[从源码构建](build.md)

# 飞行与模拟

一架飞机起飞前，轮胎托着它的重量。速度上来后，机翼逐渐接过这份载荷。轮子离开跑道，支柱伸长，轮地摩擦声消失。从这一刻起，可以沿着同一组运动，追到结构受力、油箱里的液面、座舱的读数和耳机里的声音。

![三架 F-15C 在清晨的云层上方编队，阳光映在座舱和垂尾上](media/flight/eagle-00540-04.webp)

*图 1　清晨的 F-15C 编队。三架飞机在同一时刻飞过云顶。*

从[第一次飞行](simulation/flight.md)顺读，每篇末尾都能翻到下一篇。准备做试验，可以直接去[接地](simulation/gear.md)或[回放](simulation/replay.md)。想先听一听，打开[四次敲击](media/listen/panels.wav)，再到[声音与传播](simulation/sound.md)对着频谱找区别。

**看动作**　[离架后的转弯](simulation/sensors.md#从机翼下方到云层上方)　·　[米格放轮与近景](simulation/gear.md#从关着的轮舱看到放下的机轮)　·　[双机交会慢放](../README.md#断口之后时间还在走)　·　[空油和带油对照](simulation/damage.md#为什么有时能看到火球)

## 从驾驶杆到机翼

**01　[第一次飞行](simulation/flight.md)**　在闽江上空切换视角，看清杆、舵和航迹之间的关系。

**02　[机队与手册](simulation/fleet.md)**　从一架米格找到它的发动机、挂点和救生设备。

[安-22A 运输机](antei.md)　从双排桨、七条支柱和两层机组舱，检查单发关车、单轮组离地和桨叶擦地。

**03　[物理世界](simulation/physics.md)**　一秒钟里，力、力矩和位置如何变化。

**04　[机翼与气流](simulation/aerodynamics.md)**　从动压读到翼尖弯曲，分辨阵风和操纵的影响。

**05　[发动机、电力与液压](simulation/power.md)**　关掉一台发动机后，沿着传动和管路查下去。

## 从装载到接地

**06　[燃油与外挂](simulation/fuel.md)**　分清油箱自重、可用燃油、供油和离架时刻。

**07　[起落架与接地](simulation/gear.md)**　在相同速度下改变下沉率，叠加两条轮载曲线。

**08　[材料与断裂](simulation/damage.md)**　追踪一段客舱和一片机翼在脱离后的运动。

**09　[声音与传播](simulation/sound.md)**　试听材料、气流、压力波和九秒钟的擦地过程。

## 飞机内外的世界

**10　[天气与光照](simulation/weather.md)**　在同一时刻对照云顶、降水和座舱能见度。

**11　[海峡与地景](simulation/terrain.md)**　沿河流、桥梁和岛岸辨认地形，区分测绘与估高。

**12　[建模与验证](simulation/models.md)**　用三视投影找出外形偏差，再让机构走完整个行程。

**13　[传感器与挂载展台](simulation/sensors.md)**　看清观察方向、离架朝向和实际航迹的区别。

**14　[机组与救生](simulation/crew.md)**　从座舱过载、视野变化跟到座椅分离。

## 把一次飞行留给别人看

**15　[试验与回放](simulation/replay.md)**　找到第一处异常，换机位重看，再做一次单变量对照。

**16　[联机与接管](simulation/network.md)**　认清房间时钟、座位权限和输入交接。

**17　[控制台与飞行智能体](simulation/agent.md)**　用本地命令查参数，核对带时间链接的回放回答。

## 深入查阅

| 想追到哪里 | 资料与复现 |
| --- | --- |
| 启动、操纵、外设、显示与命名 | [按键与操作](quick-flight.md) · [飞行百科](handbook.md) · [界面验收](ui-checklist.md) |
| 飞行动力学与机载系统 | [物理设计](physical-world.md) · [动力学来源](flight-model.md) · [电力与液压](accessory-power.md) · [挂架与外油](external-stores.md) |
| 结构、碰撞与声音 | [翼段与接触](structural-flight.md) · [飞行与碰撞验收](flight-regressions.md) · [声场与录音](physical-audio.md) · [基础音效库](sound.md) |
| 机型、资料和验证 | [机型总表](requirements/aircraft.md) · [批次计划](fleet-plan.md) · [原型核查](route-models.md) · [加载图与重拍](photographs.md) · [几何记录](geometry.md) · [活动件、受力与破坏](model-verification.md) |
| 逐机记录 | [歼-10A](firebird.md) · [三叉戟 1E](trident.md) · [歼-8I](shenyang.md) · [经国号](chingkuo.md) · [图-154M](tupolev.md) · [A340-313](a340-gear.md) · [米格、歼-12 与 F-15C 等机型](geometry.md) |
| 地图、地物和机场 | [海峡地景](terrain.md) · [近岸水域与地基](coast.md) · [铁路、地铁与轻轨](railways.md) · [道路与桥隧](transport.md) · [机场和照片](airfields.md) |
| 跨进程与协作 | [房间服务与角色](../server/README.md) · [命令和 MCP](console.md) · [飞行问答、附图与数据范围](flight-agent.md) |
| 参与开发 | [构建与复现](build.md) · [架构与目录](architecture.md) · [开源依赖](../third_party/README.md) · [开发记录](development-log.md) · [交接入口](HANDOFF.md) · [需求索引](requirements/inputs.md) |

## 版本与历史

[本版试飞说明](2026.12.29.0.md)介绍仪表组合、手册、回放自由镜头和高空路网。[午间核对表](requirements/delivery-2026.12.29.0.md)列出测试条件和剩余问题。[照片与署名](aircraft-photographs.md)列出实拍机型与使用许可。[来弹资料](simulation/stores.md)可对照手册展品的分组与质量来源。

文中实机画面取自项目原生客户端。测量图使用模拟数据，外部照片与三视资料只用于核对机型，机场照片按各自[署名和许可](../data/airfield-guide/NOTICE.md)使用。当前源码和旧试玩包可能有不同的机型、操作与物理步率。找旧版本的问题请先查[历次交付说明](releases.md)。

[立项稿](project.md)、[早期开发大纲](development.md)和[桌面 FlightGear 桥接记录](flightgear.md)保留了早期实验。今天运行原生客户端不需要单独启动 FlightGear 桌面程序。
