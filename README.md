# PhysicalAirCombat

**基于物理的飞行战斗模拟器**　·　[第一次飞行](docs/simulation/flight.md)　·　[按键速查](docs/quick-flight.md)　·　[图文手册](docs/README.md)　·　[五轮进度](docs/status.md)　·　[Windows 试玩版](docs/2026.12.29.0.md)　·　[构建](#从源码构建)

![米格-29 9.12 在闽江上空滚转，R-73 在近景转向，云层下露出山谷](docs/media/flight/fulcrum-turn.webp)

*图 1　米格-29 9.12「支点-A」与 R-73，离架后 0.70 秒。换到[沿航迹的机位](docs/simulation/sensors.md)可以看[离架后转向的连续慢放](docs/simulation/sensors.md#从机翼下方到云层上方)。*

从福州义序出发，沿闽江飞向海峡。压杆进入转弯时，你可以从座舱看地平线倾斜，也可以换到机外，看副翼、平尾和翼尖怎样响应。要是飞机比预想中多滚了一圈，暂停，回到第一次偏离航向的那一刻。那时你给了多少杆量，舵面实际偏了多少，两边机翼遇到的风一样吗？

PhysicalAirCombat 让这些问题可以在同一段飞行里逐一核对。每架飞机都有自己的质量、动力装置、供油和承力结构。它们决定飞机怎样飞，也留下座舱里的读数、耳机里的声音和回放里一帧帧能查的痕迹。

[安-22A 的四组对转桨](docs/antei.md)记录了一次运输机试飞。放慢画面能看到短舱前的两排桨叶反向转动。再对照擦地试验，观察哪一片先失去桨尖、掉下多少质量、转速怎样变化。文中也列出开发机库和试玩包的区别。

## 这一版可以怎样试飞

打开「手册」选择一架飞机，首页并列展示实拍和沿革。可以放大照片、查看署名或切换至三维检视。纯知识条目按章节阅读，附有插图和相关条目。见[手册实机照片与授权](docs/aircraft-photographs.md)和[机体复查流程](docs/model-verification.md)。

在「开始」选择「编队 BVR」，从两架飞机协同飞行开始。换到「测试」，选择一架进近中的客机，拖动对象机调整交会位置，再切到侧视拉开高度差。暂停时检查断口、液压余量和操纵面，慢放时对照发动机的音调与烟迹。初次操作可看[这一版的试飞说明](docs/2026.12.29.0.md)，试验分组和选用依据见[来弹资料](docs/simulation/stores.md)。

| 四发客机进近 | 海湾上空转弯 |
| --- | --- |
| ![汉莎 A340-313 放轮接近跑道](native/gallery/rhine-gear.webp)<br>*图 2　汉莎 A340-313 进近。可对照翼下主轮、中央支柱和前轮的位置。* | ![福州航空 737-800 在海湾上空转弯](native/gallery/boeing-turn.webp)<br>*图 3　福州航空 737-800 转弯。沿窗带可见重新排布的机身字标。* |

## 先飞一段

完整的 Windows 目录中，启动 `PhysicalAirCombat.exe`，保留同目录的 `PhysicalAirCombat.pck`、`aircombat.dll` 和 `data`。不想查询联网天气时，可加启动参数 `-- --offline`。第一次选「自由飞行」、晴空和无外挂，起点就在空中。

| `F1` 进座舱 | `F2` 从机外观察 |
| --- | --- |
| ![米格座舱的平显、仪表和前方僚机](docs/media/flight/flying.webp)<br>*图 4　米格座舱内，平显和仪表随飞行状态更新。* | ![闽江上空的米格，左下角显示操纵输入和舵面](docs/media/flight/orbit.webp)<br>*图 5　机外跟随视角，左下角对照杆量与实际舵偏。* |

`Q` / `E` 左右滚转，`W` / `S` 推拉杆，`A` / `D` 控制方向舵，`Page Up` / `Page Down` 调整油门。按 `Esc` 打开飞行菜单，点「模拟 → 回放」重看刚才的动作。完整流程见[第一次飞行](docs/simulation/flight.md)。

**本版有 7 型可驾驶飞机。** 在 F-20、米格-29 9.12、F-15C 和歼-7G 之外，这次还可以坐进[歼-10A「猛龙」](docs/firebird.md)、[歼-8I](docs/shenyang.md)和 [F-CK-1A 经国号](docs/chingkuo.md)的座舱。机库中另有 6 型 AI 飞机，包括 737-800、F-5A、歼-12 改进原型机、[三叉戟 1E 256 号机](docs/trident.md)、[图-154M](docs/tupolev.md)和 [A340-313](docs/a340-gear.md)。各版本的机队见[更新记录](docs/releases.md)。

## 云层上方与机翼下面

![清晨的三架 F-15C 在阳光照亮的云层上方高速编队](docs/media/flight/eagle-00540-03.webp)

*图 6　三架 F-15C 从 8,620 米高度进入编队。拍摄这一帧时，本机达到马赫 1.03。*

远看时，三架飞机沿着相近的方向飞行。近看时，每架飞机又在单独响应气流。翼尖和翼根距重心不同，滚转时迎到的风也不同。机翼受载会弯曲，挂在翼下的油箱跟着它移动。燃油不断转入机内，箱体留在原处，继续贡献重量和阻力。

在「手册」里选一架飞机，看看油箱装在哪里，再沿设备名称进入发动机、雷达和座椅。可以把飞机翻过来检查轮舱，也可以切到内构，找出蒙皮下面的进气道和机匣。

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

「测试」提供 8 类 46 项预设。单机新架次每秒推进 480 个物理步，接触事件还能记录在一步中的什么位置。换一个起始高度、油量或接触角度，查看[材料与断裂](docs/simulation/damage.md)和[回放](docs/simulation/replay.md)，可以查出两次结果最早从哪里分开。

## 沿海峡找一条航线

![从鼓浪屿上空望向厦门湾，水道、桥和沿岸城区延伸到远处山脊](docs/media/flight/tour-island.webp)

*图 13　厦门湾的低空视角。近处是鼓浪屿，隔水是厦门岛城区。*

从闽江口向南，沿海湾、岛屿和城市飞行。地景覆盖福建、台湾本岛和海峡诸岛。地形高程、卫星地表、建筑轮廓和交通网来自不同资料。缺少实测楼高和岛礁高度的区域使用估算，详见[海峡与地景](docs/simulation/terrain.md)。

天气可以手动设定，也可以从 [Open-Meteo](https://open-meteo.com/) 读取出发地条件。打开暂停菜单的天气页，对照同一时刻的[云顶与降水](docs/simulation/weather.md)。沿着雨带飞行时，座舱能见度、左右翼尖的风差和气流声都值得留意。

## 继续读

[图文手册](docs/README.md)把一次飞行分成 17 篇，可以顺着读，也可以从一个具体问题开始。

- **飞行**　[第一次飞行](docs/simulation/flight.md)　·　[机队与手册](docs/simulation/fleet.md)
- **受力**　[物理世界](docs/simulation/physics.md)　·　[机翼与气流](docs/simulation/aerodynamics.md)　·　[发动机、电力与液压](docs/simulation/power.md)
- **机体**　[燃油与外挂](docs/simulation/fuel.md)　·　[起落架与接地](docs/simulation/gear.md)　·　[材料与断裂](docs/simulation/damage.md)
- **环境**　[声音与传播](docs/simulation/sound.md)　·　[天气与光照](docs/simulation/weather.md)　·　[海峡与地景](docs/simulation/terrain.md)
- **设备**　[建模与验证](docs/simulation/models.md)　·　[传感器与挂载展台](docs/simulation/sensors.md)　·　[机组与救生](docs/simulation/crew.md)
- **复盘与协作**　[试验与回放](docs/simulation/replay.md)　·　[联机与接管](docs/simulation/network.md)　·　[控制台与飞行智能体](docs/simulation/agent.md)

单机与回放可以离线使用。反引号打开飞行智能体，`Alt` + 反引号直达控制台。两者在同一个全屏页面顶部切换。配置外部模型服务后，所选对话、遥测和允许发送的图片可能交给该服务。详见[问答与隐私](docs/flight-agent.md)。

## 从源码构建

原生客户端使用 Godot 与 C++。物理核心直接编译 FlightGear 的 JSBSim，并扩展翼段气动、机载系统、结构连接、材料破坏和声场。TypeScript 与 Python 负责离线资产和测试。核心回归可独立运行。

```sh
cmake -S . -B build-sim -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build-sim --parallel
ctest --test-dir build-sim --output-on-failure
```

[完整构建与画面复现](docs/build.md)　·　[加载图与重拍](docs/photographs.md)　·　[架构](docs/architecture.md)　·　[房间服务](server/README.md)　·　[第三方清单](third_party/README.md)　·　[开发记录](docs/development-log.md)

## 许可和数据

项目软件采用 [GPL v3 或更高版本](LICENSE)。第三方代码及资产保留各自许可，见 [third_party](third_party/README.md)。地图含 [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)的数据，福建沿海衍生城市数据库遵循 [ODbL](data/city/NOTICE.txt)。卫星产品为 [ESA WorldCover 和修改后的 Copernicus Sentinel 数据](data/surface/NOTICE.txt)。高程来源见[地形署名](data/terrain/NOTICE.txt)。机场照片各自保留 [CC BY、CC BY-SA 或 CC0 标记](data/airfield-guide/NOTICE.md)。月球反照率与法线贴图源自公有领域 [NASA SVS #4720 CGI Moon Kit（LROC WAC / LOLA）](data/atmosphere/NOTICE.txt)。

本项目为实验性飞行模拟软件。材料、故障、传感器和性能数据均包含拟合或简化，不用于真实飞行训练、导航或事故鉴定。
