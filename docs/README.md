[PhysicalAirCombat](../README.md)　/　[飞行速查](quick-flight.md)　/　[版本记录](releases.md)

# 飞行与模拟

本手册以一次试飞为主线。先选机和起点，再从操纵、载荷与系统状态理解飞行。遇到异常时，回到最早发生变化的那一帧，查明仪表、声音和机体动作各自记录了什么。

![福州长乐 03 短五边，737-800 从水面上空接近跑道](media/20261229/changle-final.png)

*图 1　从长乐 03 跑道入口前 3.4 公里开始进近。机外画面取自本次模拟的连续三秒，每 40 个物理步采样一次。*

[语言与地名](language30.md) · [多机任务与观战](local-participants.md) · [地图范围和长期规划](requirements/map-plan.md) · [地名设置、交通图层和比例尺](chart30.md) · [机场手册与场景](scenery30.md) · [内饰、沿革和发动机试听](handbook30.md) · [12 月 30 日机体对照](flight-review30.md) · 歼‑8I 座舱盖开启时，后铰链与固定机背的间距怎样变化？

![歼-8I 座舱盖半开位置](media/dec30/j8-opening.webp)

| 阅读路径 | 先读 | 然后做一次对照 |
|---|---|---|
| 第一次飞行 | [起点与操纵](simulation/flight.md) | 在[选点与交通图](map-updates.md)中切换地名，再确认目标跑道。 |
| 认识一架飞机 | [机队](simulation/fleet.md) | 在[仿真基线](simulation-grade.md)中找到相同型号，区分照片依据、估算与实测。 |
| 解释飞行结果 | [受力与运动](simulation/physics.md) | 对照[接地](simulation/gear.md)、[机翼](simulation/aerodynamics.md)和[声音](simulation/sound.md)，每次只改变一个初始量。 |
| 重现异常 | [试验与回放](simulation/replay.md) | 记下版本、机型、预设、首个异常事件与时间，用[控制台](simulation/agent.md)复查。 |

以下各章均可独立查阅。实拍照片附署名与许可，程序截图和动图用于说明复现条件。模型读数仅适用于本模拟器。

## 从驾驶杆到机翼

**01　[第一次飞行](simulation/flight.md)**　在闽江上空切换视角，看清杆、舵和航迹之间的关系。

**02　[机队与手册](simulation/fleet.md)**　从一架米格找到它的发动机、挂点和救生设备。

[安-22A 运输机](antei.md)　从双排桨、七条支柱和两层机组舱，检查单发关车、单轮组离地和桨叶擦地。

[苏-15TM 截击机](flagon.md)　从红 16 号的驾驶席查看双转子表针和引气指示，再用机翼载荷核对吹气襟翼。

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

[设置与调试面板](settings.md)收录六类设置、飞行时置顶、帧率与速度单位、军标和本机记录导出。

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

## 地图、座舱与量测

- [交通与地图更新](map-updates.md)说明如何对照两期 OSM 要素，定位道路、楼群和水域的变化。
- [地标和周围街坊](landmarks29.md)、[桥隧](transport.md)与[全图道路复测](roads-review29.md)分别记录建模依据和跨区问题。
- [座舱观察](cockpit-review.md)、[机队验收](fleet-review29.md)、[实机照片](aircraft-photographs.md)与[来弹资料](simulation/stores.md)列出资料来源。机场照片见[单独许可](../data/airfield-guide/NOTICE.md)。

## 版本与历史

[本版试飞说明](2026.12.29.1.md)　·　[晚间实测](requirements/delivery-2026.12.29.1.md)　·　[午间对照](requirements/delivery-2026.12.29.0.md)　·　[历史版本](releases.md)　·　[五轮范围](status.md)　·　[开发记录](development-log.md)　·　[需求索引](requirements/inputs.md)

按收到的程序目录核对版本。开发提交可能先于试玩版，旧版的交付记录和原始条件均独立保留。
