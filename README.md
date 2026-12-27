# PhysicalAirCombat

**基于物理的飞行战斗模拟器**　·　[Windows 试玩版说明](docs/2026.12.28.3.md)　·　[历次更新](docs/releases.md)　·　[飞行速查](docs/quick-flight.md)　·　[飞行百科](docs/handbook.md)　·　[控制台与 MCP](docs/console.md)　·　[从源码构建](#从源码构建)

![米格-29A 在海峡沿岸编队飞行，机外视角显示操纵输入与舵面位置](docs/media/orbit.webp)

在福州义序起飞，沿闽江飞向海岸。你可以在座舱里观察仪表，也可以切到机外看机翼和舵面。想知道一次机动为什么失控，按 Esc 暂停，查部件受力、供油和机组状态，再退回第一个异常时刻。

PhysicalAirCombat 使用 Godot 和 C++。FlightGear 源码中的 JSBSim 推进刚体、动力装置、油箱和起落架接地。模拟器在这个基础上计算局部气流、作动器、结构连接、材料损伤和残件运动。项目的目标是让操纵反馈、仪表、声音、画面和回放都能追溯到同一组物理状态。

## 从一次触地看结构如何失效

在**损伤沙盒**选择歼-7G，清空外挂，以 46° 坡度、−13° 俯仰、142 m/s 真空速和 23 m/s 下沉速度，从跑道上方 26 m 开始。下面两次试验来自 .6 的历史基线，只改变内油设置。后续版本更换了接触求解，分离时刻也会变化。两幅动图都由 Windows 原生客户端在 360 Hz 记录后从固定机位逐步回放，以每秒 24 帧展示。

| 内油 0% | 内油 75% |
| --- | --- |
| ![空油歼-7G 翼尖触地，蒙皮剥落和碎片滑散](docs/media/contact-360-dry.gif) | ![相同初始姿态和速度，带油歼-7G 擦地后产生燃油泄漏、起火和残片](docs/media/contact-360-fuel.gif) |
| 第 277 步擦地，第 299 步右外翼失去连接，第 317 步右翼根分离。 | 第 276 步擦地，第 296 步右外翼失去连接，第 305 步右翼根分离。 |

两次都先碰到右外翼。内油也改变了质量、惯量和动力状态，因此不能把相差的几步单独归因于燃烧。这里最值得回看的是翼尖刚触地到机鼻撞地的那一小段。局部碰撞先改变速度和角速度，载荷通过支点传递，破口又会影响后续接触面积。

在 .11 里，同一片翼面失去机身支撑后，彼此还连接的材料继续一起运动。下面两图取自歼-12 的同一段新回放。中性背景相机随残件旋转，便于看清第二次接触磨去的边缘。

| 第 331 步，135.8 kg | 第 480 步，120.4 kg |
| --- | --- |
| ![歼十二翼面离体](docs/media/sheet-J-12-46-first.webp) | ![同一片翼面继续受力](docs/media/sheet-J-12-46-last.webp) |

[机型和条件对照](docs/model-verification.md)记录了机身穿入地面的深度、回弹、残件质量与逐帧复查。油箱出流取决于箱壁破口、液面和视加速度。局部破损、剩余承载和失控分别显示。原机体解体后看被跟踪残件的实际速率。

机身在材料坐标系里保存 12 × 4 × 4 个损伤格，机翼按翼展和弦向进一步细分。脱离的部件有自己的速度和旋转，接地时继续消耗材料。现有网格和连接仍是近似，部分断面会带有规则边缘，薄壁卷曲、二次破碎和高载荷下的强度还在校准。[物理模型和对照方法](docs/physical-world.md)记录了简化项。

| 试验初值 | 命中前的相对位置 |
| --- | --- |
| ![沙盒中的机型、姿态、下沉率和初始速度](docs/media/sandbox.webp) | ![在沙盒中用 AI 客机观察局部冲击](docs/media/sandbox-airliner.webp) |

## 试飞与复盘

1. 在完整 Windows 目录中打开 `PhysicalAirCombat.exe`。请保留同目录下的 `PhysicalAirCombat.pck`、`aircombat.dll` 和 `data`。使用 `-- --offline` 可跳过启动时的天气查询。
2. 初次飞行可选自由飞行。Q 和 E 滚转，W 和 S 俯仰，A 和 D 控制方向舵。Page Up 和 Page Down 调节油门，方向键调配平。冷舱启动用 Home，H 释放驻车。
3. 想复现损伤，打开顶部的**测试**。从 8 类 46 项试验中选择一种，修改机体、内油、速度、姿态或偏移。按 Esc 后可以重开试验或查看回放。
4. 曲线可以显示过载、完整度、高度和真空速。左右键逐帧，点击曲线跳转。输入时间或物理步号可直接定位。选择「固定机位」后，逐帧移动仍保持观察点。

![回放的曲线、时间和物理步定位、事件跳转及固定机位](docs/media/instant-replay.webp)

新架次固定按 480 Hz 推进，主运动、结构载荷与接触都逐步求解。一次高速交会可能落在两个物理步之间。求解器用相对运动扫过仍然存在的表面，同时比较最早接触和近距事件。事件记录有步内分数，回放中的完整姿态由实际保存的物理步提供。旧版录制结果保持只读，重新输入同一组操纵可能得到不同轨迹。

### 怎样判断一次近炸有没有伤到机体

在沙盒选择 B737-800 和近距冲击。打开暂停菜单，模拟日志记录接收方与接触功，左下角可见受损部位。只撕开一小块蒙皮时，整机百分比可能仍被舍入到 100%。查看局部状态能分清外层轻损和承力失效。整机状态还检查垂尾、机翼、平尾与主要部件是否重损或离机。模拟方法与检查范围见[飞行与碰撞验收](docs/flight-regressions.md)。

| 近距事件与左翼根蒙皮剥落 | 可拖动的性能面板与标签 |
| --- | --- |
| ![737 的局部轻损与日志](docs/media/airframe-report.webp) | ![性能趋势和引线标签](docs/media/monitor-labels.webp) |

回放里按 F 固定世界机位，Shift + F 锁定相对机体的观察角度，Tab 折叠，H 隐藏面板。飞行时 Ctrl + L 切换标签，Alt + Shift + F 开关性能面板。截图中的帧率来自采集时的运行环境。

## 看一条雨带如何影响飞行

飞行计划里选择强对流或台风。Esc 打开天气页，右上角可切换云量、云顶和地面降水。移动指针查看某点数据，右边保留当前位置的读数。这些图来自模拟器里的天气场。新开架次会改变种子，重开同一架次或回放时可以复看相同的云场。

| 台风云顶高度 | 同一时刻的地面降水 |
| --- | --- |
| ![台风风眼和外围云带](docs/media/cyclone-top.webp) | ![同一气象场内雨带并不覆盖全部高云](docs/media/cyclone-precip.webp) |
| ![强对流云体附近的米格](docs/media/storm-orbit.webp) | ![另一次强对流飞行，在座舱观察降水](docs/media/storm-nose.webp) |

回放里点「问这一帧」。智能体读取光标处的遥测与此前的事件，回答里的模拟器链接可定位到物理步。回放工具只提供查询，附图随提问发送至配置的模型服务。下图来自本地模拟服务的界面测试。

![只读回放问答和站内时间链接](docs/media/agent-review.webp)

## 机体与设备

当前 Windows 试玩版可以驾驶 **F-20、MiG-29A（9.12）、歼-7G 和 F-15C**。**F-5A、B737-800 和歼-12** 有独立外形并由 AI 驾驶。F-5E 资源保留作兼容。其余机型按[机队清单](docs/requirements/aircraft.md)分别登记参数、外形与驾驶席的实际进度。

| 座舱 | 配置与性能估算 |
| --- | --- |
| ![MiG-29A 仪表、平视显示与复示器](docs/media/flying.webp) | ![歼-7G 逐挂点配置、内油、推重比和性能曲线](docs/media/j7-loadout.webp) |
| **暂停时查结构和连接** | **查看发动机状态** |
| ![整机结构检查](docs/media/pause-airframe.webp) | ![发动机检查](docs/media/pause-engine.webp) |

在配置页改变内油和挂载，观察质量、翼载荷和静推重比的变化。详细卡片读取安装的发动机推力表，在选定的高度与速度下估算动压、阻力和比剩余功率。海平面平飞速度和爬升率按标准大气估算，未计瞬态转速、配平阻力和局部破损。

### 模型为什么需要近看

单看全机轮廓，很容易错过舱框的开口、侵入进气道的前缘，或反向收起的前轮。[建模验证流程](docs/model-verification.md)记录了如何在原生程序里扫过机构行程、保存变换矩阵，再用射线和几何检查复核。

| 歼-7G 舱框、导轨和座椅 | B737-800 风挡、窗框及驾驶舱 |
| --- | --- |
| ![歼-7G 侧面座舱](docs/media/J-7G-clean-canopy.webp) | ![737-800 驾驶舱透过玻璃可见两位机组成员](docs/media/738-flight-deck.webp) |
| **F-15C 单座座舱** | **南昌歼-12 混编观察** |
| ![F-15C 座舱](docs/media/eagle-flight.webp) | ![歼-12 僚机](docs/media/nanchang-flight.webp) |
| **MiG-29A 喷管与尾部连接** | **F-5A 进气道与风扇** |
| ![米格后上方检查](docs/media/mig-aft.webp) | ![F-5A 入口轴向检查](docs/media/F-5A-clean-duct1.webp) |
| **客机短舱与挂架** | **F-20 主轮舱与挂架** |
| ![737 风扇及进气口](docs/media/738-fan.webp) | ![F-20 收轮后的主轮舱](docs/media/f20-bay.webp) |

## 地景与任务

| 鼓浪屿与厦门岛 | 厦门湾夜间低空 |
| --- | --- |
| ![飞越鼓浪屿](docs/media/bay-island.webp) | ![海湾夜间灯光](docs/media/bay-harbor-night.webp) |

在航图上开启[福建铁路网](docs/railways.md)，沿高架找到车站。近处可以看到道床、轨面、接触网和部分站台。桥面与桥墩接入碰撞。隧道只在航图标记。

| 航图中的车站与线路 | 福州高架区间 |
| --- | --- |
| ![航图铁路图层](docs/media/pause-railway.webp) | ![低空观察轨道和接触网](docs/media/rail-viaduct.webp) |


地图覆盖福建、台湾和台湾海峡。福州、宁德、莆田、霞浦、泉州、厦门、金门与近岸岛屿使用 151 个城市分区和 32 个城镇图页。建筑物分别来自有记录的轮廓和按邻域估算的补建。地表水域图与碰撞水域共用一套坐标，远景按距离滤波。[地景说明](docs/terrain.md)列出统计和数据来源。

飞行计划提供自由飞行、冷舱、起飞、进近、编队、拦截、对地训练、受损返航和双机对抗。默认可从 [Open-Meteo](https://open-meteo.com/) 读取出发地天气，也能使用手动环境。当前云图和能见度仍有简化，强对流及其对各设备的影响尚未完整实现。

## 任务库与气动云

| 多机型筛选 | 任务简报和出场席位 |
| --- | --- |
| ![勾选机型](docs/media/missions-fleet.webp) | ![两组不同机型的四个席位](docs/media/missions-mixed.webp) |
| **翼面凝结** | **F4 飞越** |
| ![潮湿空气中局地凝结](docs/media/air-wet.webp) | ![固定机位观察 F-20](docs/media/air-fast.webp) |

打开场景页，任选多个起点和机型，按简报核对每架飞机。用 F4 观察飞机接近和飞离。空气的温度、湿度、风与翼段受力影响画面和声音，试验条件详见[物理设计](docs/physical-world.md)。

## 机场手册

手册中可按机场、地名、代号或跑道号查找。实拍图片有完整的[作者与许可记录](data/airfield-guide/NOTICE.md)。场景跑道的尺寸、位置和走向以模拟器数据为准。切换同场跑道、放大图片或对照地形时不会更改飞行计划。参阅[机场与照片](docs/airfields.md)。

| 挂载图鉴与传感器演示 | 机位和回放 |
| --- | --- |
| ![内构与红外展台](docs/media/lab-9l.webp) | ![按步查看挂点的测量读数](docs/media/replay-instrument.webp) |
| ![外部照射演示](docs/media/lab-radio.webp) | ![暂停时移动自由机位](docs/media/replay-photography.webp) |

## 控制、手册和飞行智能体

| 按键分组与搜索 | 机体图鉴与检查视图 |
| --- | --- |
| ![外设与按键](docs/media/bindings.webp) | ![左侧目录与七种机体检查模式](docs/media/manual-air.webp) |
| **标记与提示** | **可选的模型服务** |
| ![机内外独立标记和信息配置](docs/media/aids.webp) | ![模型服务配置，未填写密钥](docs/media/llm-settings.webp) |

设置与手册的左侧目录可折叠。通过名称、缩写或按键检索，选择条目时列表保留原位。飞行中可按 Ctrl + Shift + A 暂停并打开智能体。配置模型后，可询问机体状态、查看遥测和分析你选择的截图。启用图片发送会把所选内容交给配置的服务商。密钥由本机配置管理，请勿把配置文件放入仓库。

单人飞行不依赖模型服务。联机房间和外部控制接口见 [server](server)。开发记录、复现条件和下一阶段计划见[开发小本](docs/development-log.md)。

## 开源基础与设计

| 领域 | 实际使用方式 |
| --- | --- |
| 飞行、发动机与接地 | 直接编译 [FlightGear 2024.1 的 JSBSim](https://gitlab.com/flightgear/flightgear/-/tree/f23dba62df7abce3355ea96d5713ad87cffeb907/src/FDM/JSBSim)，复用其六自由度、质量惯量、动力装置、油箱和起落架接触模型。[SimGear 与 Expat](third_party/README.md) 提供属性树和 XML 读写。 |
| 画面与平台 | 使用 [Godot](https://godotengine.org/) 和 [godot-cpp](https://github.com/godotengine/godot-cpp) 承载原生客户端。[nlohmann/json](https://github.com/nlohmann/json) 用于仿真接口。 |
| 界面 | 参照 [IBM Carbon Design System](https://carbondesignsystem.com/) 设计布局、色阶和交互，使用 [Carbon 图标](native/icons/Carbon-LICENSE.txt)、[IBM Plex](native/fonts/OFL-IBM-Plex.txt) 及 [Noto Sans SC](native/fonts/OFL-NotoSC.txt)。控件在 Godot 中实现。 |
| 几何与烘焙 | 用 [Three.js](https://threejs.org/) 构造几何，通过 [Embree](https://www.embree.org/) 的 embreex 绑定烘焙遮蔽和部件剖面，由 [meshoptimizer](https://github.com/zeux/meshoptimizer) 优化三角网格。 |
| 结构与系统 | 本项目实现材料连接网络、翼段气动、接触耗能、碎片、水面作用和机载系统耦合。详细分工、近似与待验证的开源求解器见[物理世界设计](docs/physical-world.md)。 |
| 智能体内核 | 内置参照 [DeepSeek Harness (`@deepseek-ai/dsh` / `@deepseek-ai/cordis`, MIT)](https://github.com/deepseek-ai/deepseek-harness) 设计的插件微内核与 JSONL v4 会话轨迹（`native/dsh/`）。玩家、内置 DSH 与本机 MCP 共用[飞行控制台](docs/console.md)。 |

依赖来源、固定版本及构建时改动见[第三方清单](third_party/README.md)。开发新物理功能先检查现有依赖和可复用的开源项目，使用相同工况对比精度、运行开销和平台覆盖。

## 从源码构建

仓库包含源代码、离线地景和资源生成程序。运行时生成的模型、平台二进制和本地缓存不入库。核心测试需要 CMake 3.20+、C++20 和 Python。仓库内的 `third_party/flightgear-fdm.zip` 提供固定版本的可编辑源文件。只运行物理测试时可跳过客户端、Node.js 和 Godot。

```sh
cmake -S . -B build-sim -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build-sim --parallel
ctest --test-dir build-sim --output-on-failure
```

原生客户端还需要 Godot 4.8、godot-cpp 4.5 的 `e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77`、Node.js 24 及 Python 的 NumPy、embreex 和 meshoptimizer。将 godot-cpp 源码放在 `local/toolchains/godot-cpp`，或设置 `AIRCOMBAT_GODOT_CPP`。提交的卫星数据、声音和高程可直接使用。

```sh
git clone https://github.com/godotengine/godot-cpp.git local/toolchains/godot-cpp
git -C local/toolchains/godot-cpp checkout e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77
cmake -S . -B build-sim -DAIRCOMBAT_NATIVE=ON
cmake --build build-sim --target aircombat_native aircombat_host pac_mcp --parallel
npm ci
npm run check
python -m pip install numpy embreex meshoptimizer
node tools/bake.mjs
python tools/skin.py --rays 96
```

将本机共享库放入 `native/bin`，名称见 [扩展描述](native/aircombat.gdextension)。Windows MinGW 构建输出 `build-sim/libaircombat_native.dll`，复制为 `native/bin/aircombat.dll`。随后在根目录运行以下命令。JavaScript 和 Python 只在离线建模环节使用，客户端没有浏览器依赖。

```sh
godot --headless --path native --import
godot --headless --path native -s res://bake.gd
godot --path native
```

使用 `godot --path native -- --qa --offline` 验证原生工作流。在编辑器构建下，截图位于 `build/qa-native`。在导出的程序中，测试结果写入应用私有目录。运行模拟器无需单独启动 FlightGear 桌面程序。

更改飞行模型时，运行 `python tools/performance.py --check` 和 `python tools/gear.py --check` 校验预览和运动学数据。使用 `godot --path native -- --qa --offline --trial-qa=1` 录制大坡度触地对照，追加 `--dry-trial` 可将初始内油设为零。请在隔离的应用数据目录中执行测试。

## 许可和数据

项目软件采用 [GPL v3 或更高版本](LICENSE)。第三方代码及资产保留各自许可，见 [third_party](third_party/README.md)。地图含 [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)的数据，福建沿海衍生城市数据库遵循 [ODbL](data/city/NOTICE.txt)。卫星产品为 [ESA WorldCover 和修改后的 Copernicus Sentinel 数据](data/surface/NOTICE.txt)。高程来源见[地形署名](data/terrain/NOTICE.txt)。机场照片各自保留 [CC BY、CC BY-SA 或 CC0 标记](data/airfield-guide/NOTICE.md)。月球反照率与法线贴图源自公有领域 [NASA SVS #4720 CGI Moon Kit（LROC WAC / LOLA）](data/atmosphere/NOTICE.txt)。

本项目为实验性飞行模拟软件。材料、故障、传感器和性能数据均包含拟合或简化，不用于真实飞行训练、导航或事故鉴定。
