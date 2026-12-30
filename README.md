# PhysicalAirCombat

[开始飞行](docs/quick-flight.md)　·　[图文手册](docs/README.md)　·　[机队与仿真基线](docs/simulation-grade.md)　·　[本版说明](docs/2026.12.29.4.md)　·　[五轮进度](docs/status.md)　·　[构建](#从源码构建)

PhysicalAirCombat 是一款以台湾海峡为飞行区域的原生飞行模拟器。飞机在同一套受力与系统状态下运动。座舱仪表、机外活动件、声音和回放分别展示这次飞行的不同侧面。

![米格-29 9.12 在闽江上空滚转，R-73 在近景转向，云层下露出山谷](docs/media/flight/fulcrum-turn.webp)

*图 1　米格-29 9.12「支点-A」与 R-73，离架后 0.70 秒。换到[沿航迹的机位](docs/simulation/sensors.md)可以看[离架后转向的连续慢放](docs/simulation/sensors.md#从机翼下方到云层上方)。*

[游戏语言与地名](docs/language30.md) · [多机任务编辑与观战](docs/local-participants.md) · [新增地景](docs/scenery30.md) · [机队实机复核](docs/aircraft30.md)

## 这一版可以怎样试飞

| 想看什么 | 从哪里开始 | 可以核对什么 |
| --- | --- | --- |
| 起点与航线 | 开始 → 自由飞行 → 地图选点 | 在任意陆地或水面选点。直接选择本机巡航，或分别修改高度、航向和真空速。 |
| 一次稳定进近 | 737-800 → 福州长乐 03 → 进近着陆 | 选择距入口 3.4、6.8 或 12 公里的五边，比较跑道透视和下沉率。 |
| 坐进不同机型 | F1 进入座舱，多席机用 Shift + F1 | 观察 737 双席、轰-6N 与 B-52H 的成员视角，以及歼-12 的光学分划。 |
| 原理与证据 | 手册 → 机体图鉴 | 从三维检视进入机身、动力、挂载和试算。对照[实拍与许可](docs/aircraft-photographs.md)及[模型验收](docs/model-verification.md)。 |
| 试验与复盘 | 测试 → 选择预设 → Esc → 模拟 → 回放 | 按住左右键连续浏览，或选 1/64 倍慢放。比较结构、过载、速度与事件先后。 |

本版可见 18 型飞机。其中 12 型有驾驶席，6 型供 AI 飞行。查看[逐型对照](docs/simulation/fleet.md)时，可以区分能驾驶的模型、仅可观察的模型和[后续计划](docs/requirements/aircraft.md)。[安-22A](docs/antei.md)是本次加入的 AI 运输机，试飞记录展示了四组对转桨、起落架和受载时的构件间隙。

| 四发客机进近 | 海湾上空转弯 |
| --- | --- |
| ![汉莎 A340-313 放轮接近跑道](native/gallery/rhine-gear.webp)<br>*图 2　汉莎 A340-313 进近。可对照翼下主轮、中央支柱和前轮的位置。* | ![福州航空 737-800 在海湾上空转弯](native/gallery/boeing-turn.webp)<br>*图 3　福州航空 737-800 转弯。沿窗带可见重新排布的机身字标。* |

## 先飞一段

保留完整的 Windows 目录，运行 `PhysicalAirCombat.exe`。主程序会从相邻的 `PhysicalAirCombat.pck`、`aircombat.dll` 和 `data` 读取场景、仿真与地景。首次试飞可选择福州义序、晴空和白天时刻。想直接起飞就选「跑道起飞」，想跳过地面操作就选「自由飞行」。

| `F1` 进座舱 | `F2` 从机外观察 |
| --- | --- |
| ![米格座舱的平显、仪表和前方僚机](docs/media/flight/flying.webp)<br>*图 4　米格座舱内，平显和仪表随飞行状态更新。* | ![闽江上空的米格，左下角显示操纵输入和舵面](docs/media/flight/orbit.webp)<br>*图 5　机外跟随视角，左下角对照杆量与实际舵偏。* |

`Q` / `E` 左右滚转，`W` / `S` 推拉杆，`A` / `D` 控制方向舵，`Page Up` / `Page Down` 调整油门。按 `Esc` 打开飞行菜单，点「模拟 → 回放」重看刚才的动作。完整流程见[第一次飞行](docs/simulation/flight.md)。

**如何选择机型。** 初学可以选 F-20，熟悉后对照[歼-10A「猛龙」](docs/firebird.md)、[歼-8I](docs/shenyang.md)和 [F-CK-1A 经国号](docs/chingkuo.md)的座舱。737-800、歼-12 和 B-52H 的驾驶席也已开放。要看不同起落架，可到手册观察 [三叉戟 1E](docs/trident.md)、[图-154M](docs/tupolev.md)和 [A340-313](docs/a340-gear.md)。

## 云层上方与机翼下面

![清晨的三架 F-15C 在阳光照亮的云层上方高速编队](docs/media/flight/eagle-00540-03.webp)

*图 6　三架 F-15C 从 8,620 米高度进入编队。拍摄这一帧时，本机达到马赫 1.03。*

远看时，三架飞机沿着相近的方向飞行。近看时，每架飞机又在单独响应气流。翼尖和翼根距重心不同，滚转时迎到的风也不同。机翼受载会弯曲，挂在翼下的油箱跟着它移动。燃油不断转入机内，箱体留在原处，继续贡献重量和阻力。

在「手册」中选择一架飞机，沿设备名称进入发动机、雷达或座椅展台。切换内构后，对照机匣、油箱和翼根的位置。每一种模型的已知估算列在[仿真基线](docs/simulation-grade.md)中。

| 手册里的机体与试验 | 飞行中的外油与内部结构 |
| --- | --- |
| ![浅色机体手册和米格的试算页](docs/media/flight/light-manual-lab.webp)<br>*图 7　米格-29 的机体页，可从这里进入试算和接地试验。* | ![歼-10A 带副油箱飞过闽江，半透明视图展示内部构件](docs/media/flight/light-tank-J-10A-section.webp)<br>*图 8　歼-10A 带副油箱飞越闽江，半透明视图显示内外油的位置。* |

## 一次触地，从轮载读到声音

试试「手册 → F-20 → 接地」。固定真空速 76 m/s、内油 50%、起落架放下，先用 1.5 m/s 下沉，再把下沉速度改到 9 m/s。两次都从跑道上方 6 米开始。手册把两条轮载曲线画在一起，可以直接对照支柱何时开始承重、冲击有多长、机组承受了多少过载。

![手册把两次接地测量叠在一起，显示机体和轮载随时间的变化](docs/media/flight/dark-landing-trace.webp)

*图 9　F-20 两次接地的轮载曲线。改变下沉速度后，比较峰值和承重时间。*

有轮载才有轮地摩擦。轮速跟不上地速，轮胎在跑道上滑动，声音就会改变。碰撞引起的振动还取决于材料、质量、厚度和受力位置。声音在空气里传播到听者，又受到风、舱盖和破口的影响。

**戴耳机前请调低音量。** 以下 WAV 由原生混音器输出，保留了各段的相对电平。

| 试听 | 可以听出什么 |
| --- | --- |
| [四次敲击](docs/media/listen/panels.wav) | 每两秒换一次条件。等质量的铝件和钢件音色不同，换成等厚后，主振动频率重新靠近。 |
| [同一声压力脉冲](docs/media/listen/cabin.wav) | 依次听关闭、出现破口和打开座舱盖的差别。 |
| [737 擦地的九秒钟](docs/media/listen/contact-737-39m.wav) | 在延续的刮擦声中，寻找残件再次落地的短促撞击。 |

[声音与传播](docs/simulation/sound.md)里可以对照波形和接触功，另有风转、阵风、雷声与燃烧的试听。

## 断口之后，时间还在走

![波音 737 与歼-7G 交会，破口扩大，后机身同前段分开，四分之一速循环](docs/media/motion/crossing.png)

*图 10　从接触前到后机身分离。第 264 至 584 步，每隔 8 步取一帧，按四分之一速播放。看[带油与空油同步慢放](docs/simulation/damage.md#为什么有时能看到火球)。*

双机交会时，一架 737 的后机身被切开。外壳缺了一大块，剩下的连接还能不能传力？把回放退到裂口刚出现的一刻，检查承力路径。失去支撑后，尾段带着自己的质量、线速度和转动离开机身。

| 第 396 步，后机身破开 | 第 680 步，前后段已分离 |
| --- | --- |
| ![从左后方看 737 中段受损和局部闪燃](docs/media/flight/crossing-00396-01.webp)<br>*图 11　第 396 步，近侧蒙皮已经破开，尾段尚在机身附近。* | ![从水平世界机位看两段之间的空隙](docs/media/flight/crossing-00680-00.webp)<br>*图 12　第 680 步，水平机位下能看到两个舱段之间的空隙。* |

「测试」提供 8 类 86 项预设。单机新架次每秒推进 540 个物理步，接触事件还能记录在一步中的什么位置。换一个起始高度、油量或接触角度，查看[材料与断裂](docs/simulation/damage.md)和[回放](docs/simulation/replay.md)，可以查出两次结果最早从哪里分开。

## 沿海峡找一条航线

从福州南站上空看西侧内河和胪雷街坊，再向东南飞往长乐。航图选择「交通」，可分辨公路、铁路、城市轨道、公交和轮渡。地名和站名均可单独打开。路网覆盖、桥隧与会失真的地方分别见[地图复核](docs/map-updates.md)和[路面验收](docs/roads-review29.md)。

![从鼓浪屿上空望向厦门湾，水道、桥和沿岸城区延伸到远处山脊](docs/media/flight/tour-island.webp)

*图 13　厦门湾的低空视角。近处是鼓浪屿，隔水是厦门岛城区。*

从闽江口向南，沿海湾、岛屿和城市飞行。地景覆盖福建、台湾本岛和海峡诸岛。地形高程、卫星地表、建筑轮廓和交通网来自不同资料。缺少实测楼高和岛礁高度的区域使用估算，详见[海峡与地景](docs/simulation/terrain.md)。

天气可以手动设定，也可以从 [Open-Meteo](https://open-meteo.com/) 读取出发地条件。打开暂停菜单的天气页，对照同一时刻的[云顶与降水](docs/simulation/weather.md)。沿着雨带飞行时，座舱能见度、左右翼尖的风差和气流声都值得留意。

## 继续读

[设置与调试面板](docs/settings.md)收录六类设置、飞行时置顶、帧率与速度单位、军标和本机记录导出。

从[图文手册](docs/README.md)顺读 17 篇正文，或按主题查找。独立附录收录[来弹资料](docs/simulation/stores.md)、[交通图与地图更新](docs/map-updates.md)、[座舱复核](docs/cockpit-review.md)和[机队试飞](docs/fleet-review29.md)。

- **飞行**　[第一次飞行](docs/simulation/flight.md)　·　[机队与手册](docs/simulation/fleet.md)
- **受力**　[物理世界](docs/simulation/physics.md)　·　[机翼与气流](docs/simulation/aerodynamics.md)　·　[发动机、电力与液压](docs/simulation/power.md)
- **机体**　[燃油与外挂](docs/simulation/fuel.md)　·　[起落架与接地](docs/simulation/gear.md)　·　[材料与断裂](docs/simulation/damage.md)
- **环境**　[声音与传播](docs/simulation/sound.md)　·　[天气与光照](docs/simulation/weather.md)　·　[海峡与地景](docs/simulation/terrain.md)
- **设备**　[建模与验证](docs/simulation/models.md)　·　[传感器与挂载展台](docs/simulation/sensors.md)　·　[机组与救生](docs/simulation/crew.md)
- **复盘与协作**　[试验与回放](docs/simulation/replay.md)　·　[联机与接管](docs/simulation/network.md)　·　[控制台与飞行智能体](docs/simulation/agent.md)

单机与回放可以离线使用。反引号打开飞行智能体，`Alt` + 反引号直达控制台。两者在同一个全屏页面顶部切换。配置外部模型服务后，所选对话、遥测和允许发送的图片可能交给该服务。详见[问答与隐私](docs/flight-agent.md)。

## 开发实测

[航图与地名](docs/chart30.md) · [机体图鉴与发动机试听](docs/handbook30.md) · [机场图鉴](docs/scenery30.md) · [当前边界与后续地图规划](docs/requirements/map-plan.md)

| 河源周边的跨省交通 | 翔安机场的游戏模型与卫星图 |
| --- | --- |
| ![河源周边铁路、公路与地名](docs/media/dec30/heyuan-transport.webp) | ![翔安机场模型、建设期影像与跑道资料](docs/media/dec30/guide-XMAA-07.webp) |

开发中的航图向西覆盖整个河源市，最西端再留约 49 公里。图内 46 个场址的 55 条游戏跑道可从手册按机场查找，同场跑道在一页切换。卫星图标有年份，机场转场预览和历史资料另行注明。

| 维多利亚港入夜 | 台北 101 |
| --- | --- |
| ![香港岛夜间建筑和道路灯光](docs/media/dec30/district-hk-evening.webp) | ![台北信义区](docs/media/dec30/district-taipei101.webp) |

交通图可以分别选择高速公路、地铁、高铁等线路。默认使用界面语言显示地名，也可以选择保留当地写法。

![河源扩区的航图联测画面](docs/media/dec30/west-full.webp)

*开发图幅联测，向西覆盖河源及周边。图中包含正在验收的交通数据。*

© [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright) · [地图数据许可](data/city/NOTICE.txt)

[对照苏‑15TM 的翼根、轮舱和歼‑8I 的座舱后框](docs/flight-review30.md) · [查看进气、供压和碰撞测试](docs/physics30.md)

| 苏‑15TM 收轮平飞 | 歼‑8I 座舱后框闭合 |
| --- | --- |
| ![苏-15TM 全机正面](docs/media/dec30/flagon-trim.webp) | ![歼-8I 座舱后框与机背](docs/media/dec30/j8-closed.webp) |

## 从源码构建

原生客户端使用 Godot 与 C++。物理核心直接编译 FlightGear 的 JSBSim，并扩展翼段气动、机载系统、结构连接、材料破坏和声场。TypeScript 与 Python 负责离线资产和测试。核心回归可独立运行。

```sh
cmake -S . -B build-sim -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build-sim --parallel
ctest --test-dir build-sim --output-on-failure
```

[完整构建与画面复现](docs/build.md)　·　[加载图与重拍](docs/photographs.md)　·　[架构](docs/architecture.md)　·　[房间服务](server/README.md)　·　[第三方清单](third_party/README.md)　·　[开发记录](docs/development-log.md)

## 许可和数据

项目软件采用 [GPL v3 或更高版本](LICENSE)。第三方代码及资产保留各自许可，见 [third_party](third_party/README.md)。地图含 [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)的数据，海峡图幅内的衍生城市数据库遵循 [ODbL](data/city/NOTICE.txt)。卫星产品为 [ESA WorldCover 和修改后的 Copernicus Sentinel 数据](data/surface/NOTICE.txt)。高程来源见[地形署名](data/terrain/NOTICE.txt)。机场照片各自保留 [CC BY、CC BY-SA 或 CC0 标记](data/airfield-guide/NOTICE.md)。月球反照率与法线贴图源自公有领域 [NASA SVS #4720 CGI Moon Kit（LROC WAC / LOLA）](data/atmosphere/NOTICE.txt)。

本项目为实验性飞行模拟软件。材料、故障、传感器和性能数据均包含拟合或简化，不用于真实飞行训练、导航或事故鉴定。
