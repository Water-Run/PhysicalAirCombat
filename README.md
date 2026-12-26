# PhysicalAirCombat

**基于物理的飞行战斗模拟器** · Physics-based flight combat simulation

[试玩版 2026.12.27.1](docs/2026.12.27.1.md) · [界面改版清单](docs/ui-checklist.md) · [飞行速查](docs/quick-flight.md) · [后续机型与地图](docs/development-log.md) · [结构与水上迫降](docs/structural-flight.md)

**项目核心是构建一个遵循物理规律的世界。** 发动机怎样运转、机动时能否供油、机体从哪里断裂，都应该从部件的材料、位置、连接和能量交换中自然产生。用实际状态驱动操纵反馈、仪表、图像、声音和回放。 [了解物理模型和验证方式](docs/physical-world.md)。

![MiG-29A 飞越闽江](docs/flight.png)

PhysicalAirCombat 是 GPL-3.0-or-later 原生模拟器项目。物理核心直接编入 FlightGear 2024.1 源码中的 JSBSim，客户端用 Godot 和 C++ GDExtension 绘制座舱、飞机、地景和天气。单人飞行可以离线运行。程序按固定的 120 Hz 步长计算，独立的原生音频回调以 48 kHz 混音。

默认机型为 **F-20 Tigershark**，也可驾驶 **MiG-29A**。**F-5A Freedom Fighter** 由 AI 驾驶，保留旧 F-5E 资源供兼容。地景覆盖福建、台湾和台湾海峡，默认起降机场为福州义序，含福州长乐等 15 条跑道。首个城市区域为福州。

2026.12.27.1 起使用程序名与存档目录 `PhysicalAirCombat`（首次运行会在新目录缺少对应配置时从旧 `AirCombat` 目录拷贝设置，历史录像和截图保留在原目录）。旧包 `out/2026.12.27.0/AirCombat.exe` 保留未覆盖。[开发进度](docs/HANDOFF.md) · [机体建模与破坏验收](docs/model-verification.md)。已完成巡航、碰撞和控制的基础回归。机队参数表还包括待建模机型，实际开放的机型以本版说明为准。

| 座舱 | 逐挂点配置 |
| --- | --- |
| ![9.12 座舱](docs/deck.png) | ![挂载](docs/stations.png) |
| **部件检查** | **模拟天气** |
| ![机体状态](docs/structure.png) | ![实时模拟云图](docs/cloud-chart.png) |

## 开源基础与设计

| 领域 | 实际使用方式 |
| --- | --- |
| 飞行、发动机与接地 | 直接编译 [FlightGear 2024.1 的 JSBSim](https://gitlab.com/flightgear/flightgear/-/tree/f23dba62df7abce3355ea96d5713ad87cffeb907/src/FDM/JSBSim)，复用其六自由度、质量惯量、动力装置、油箱和起落架接触模型。[SimGear 与 Expat](third_party/README.md) 提供属性树和 XML 读写。 |
| 画面与平台 | 使用 [Godot](https://godotengine.org/) 和 [godot-cpp](https://github.com/godotengine/godot-cpp) 承载原生客户端。[nlohmann/json](https://github.com/nlohmann/json) 用于仿真接口。 |
| 界面 | 参照 [IBM Carbon Design System](https://carbondesignsystem.com/) 设计布局、色阶和交互，使用 [Carbon 图标](native/icons/Carbon-LICENSE.txt)、[IBM Plex](native/fonts/OFL-IBM-Plex.txt) 及 [Noto Sans SC](native/fonts/OFL-NotoSC.txt)。控件在 Godot 中实现。 |
| 几何与烘焙 | 用 [Three.js](https://threejs.org/) 构造几何，通过 [Embree](https://www.embree.org/) 的 embreex 绑定烘焙遮蔽和部件剖面，由 [meshoptimizer](https://github.com/zeux/meshoptimizer) 优化三角网格。 |
| 结构与系统 | 本项目实现材料连接网络、翼段气动、接触耗能、碎片、水面作用和机载系统耦合。详细分工、近似与待验证的开源求解器见[物理世界设计](docs/physical-world.md)。 |

依赖来源、固定版本及构建时改动见[第三方清单](third_party/README.md)。开发新物理功能先检查现有依赖和可复用的开源项目，使用相同工况对比精度、运行开销和平台覆盖。

## 试飞

2026.12.27.0 的完整构建目录中，启动 Windows 的 `AirCombat.exe`、Linux 的 `AirCombat.x86_64` 或 macOS 的 `AirCombat.app`。新开发版按平台将主程序前缀改为 `PhysicalAirCombat`。保留同目录下的动态库、资源包和 `data`。安装 Android 本地测试包后，首次启动会将飞行模型和地景展开至应用私有目录。

[飞行速查](docs/quick-flight.md) · [动力学](docs/flight-model.md) · [机队计划](docs/fleet-plan.md) · [几何参照](docs/geometry.md) · [声场](docs/sound.md) · [地景](docs/terrain.md)

- 任务菜单提供空中自由飞行、冷舱启动、跑道待飞、进近、编队、拦截、对地训练、受损返航和对抗。
- 默认按 Home 自动启动，H 释放驻车，Page Up / Page Down 或 Z / X 调油门，Q E 滚转，W S 俯仰，A D 方向舵。F1 至 F12 选择视角，Shift + P 独立摄影，Ctrl + M 打开航图。反斜杠打开控制面板，Alt + X 显示操纵轴。双击回中，双指轻点切换触屏操纵。
- 进入「配置」选择各挂点，进入「设置 → 标记与信息」调整标记、画外提示、命中反馈及信息条。Esc 打开暂停菜单，可查看航图、三维部件、飞行日志、曲线及天气。
- 默认尝试查询所选机场的 [Open-Meteo](https://open-meteo.com/) 天气。点击环境按钮切换手动模式，或添加 `-- --offline` 跳过启动查询。数据来源与当前限制见[天气来源说明](docs/2026.12.26.1.md)。
- 可从命令行使用 `-- --fly --mig --mission=1 --field=0` 直接进入米格冷舱。任务编号从 0 开始。飞行员座位和 AI 由同一套动力学和操纵接口驱动。
- 房间服务和 Agent SDK 位于 [server](server)。远程房间应使用 WSS。各角色的访问凭据仅留在服务端本地目录。
- 机体损伤采用带断裂与塑性形变的节点和连接网络。玩家机型包含独立原生仪表、模拟的发动机起动程序、受力翼面、座舱与外视角。实机参数仍需标定，损伤、传感器与武器为娱乐模拟，不能用于实机训练、导航或性能评估。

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
cmake --build build-sim --target aircombat_native aircombat_host --parallel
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

使用 `godot --path native -- --qa` 验证原生工作流。在编辑器构建下，截图位于 `build/qa-native`。在导出的程序中，测试结果写入应用私有目录。运行游戏无需单独启动 FlightGear 桌面程序。

## 许可和数据

项目软件采用 [GPL v3 或更高版本](LICENSE)。第三方代码及资产保留各自许可，见 [third_party](third_party/README.md)。地图含 [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)的数据，福州衍生数据库遵循 [ODbL](data/city/NOTICE.txt)。卫星产品为 [ESA WorldCover 和修改后的 Copernicus Sentinel 数据](data/surface/NOTICE.txt)。高程来源见[地形署名](data/terrain/NOTICE.txt)。
