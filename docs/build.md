[项目首页](../README.md)　/　[文档目录](README.md)

# 构建与复现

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

将本机共享库放入 `native/bin`，名称见 [扩展描述](../native/aircombat.gdextension)。Windows MinGW 构建输出 `build-sim/libaircombat_native.dll`，复制为 `native/bin/aircombat.dll`。随后在根目录运行以下命令。JavaScript 和 Python 只在离线建模环节使用，客户端没有浏览器依赖。

```sh
godot --headless --path native --import
godot --headless --path native -s res://bake.gd
godot --path native
```

使用 `godot --path native -- --qa --offline` 验证原生工作流。在编辑器构建下，截图位于 `build/qa-native`。在导出的程序中，测试结果写入应用私有目录。运行模拟器无需单独启动 FlightGear 桌面程序。

更改飞行模型时，运行 `python tools/performance.py --check` 和 `python tools/gear.py --check` 校验预览和运动学数据。使用 `godot --path native -- --qa --offline --trial-qa=1` 录制大坡度触地对照，追加 `--dry-trial` 可将初始内油设为零。请在隔离的应用数据目录中执行测试。

## 复现一次飞行镜头

先按上面的步骤准备客户端和模型。以下调用使用原生三维渲染，需要可用的图形设备。用 Godot 可执行文件和镜头表的绝对路径，避免项目工作目录改变后找不到文件。

```powershell
$shots = (Resolve-Path tools/flight_stills.json).Path
godot --path native -s res://tests/flight_stills.gd -- $shots fulcrum flightbook 2048 3 22
godot --path native -s res://tests/flight_stills.gd -- $shots eagle flightbook 1920 3 16
godot --path native -s res://tests/flight_stills.gd -- $shots crossing flightbook 1600 3 16
godot --path native -s res://tests/flight_stills.gd -- $shots crossing_dry flightbook 1600 3 16
```

[场景输入](../tools/flight_stills.json)记录初始条件、操纵、拍摄步号和机位。[取景脚本](../native/tests/flight_stills.gd)驱动常规的飞行场景。输出在 `build/captures/flightbook/`，文件名的前五位是物理步，末两位是机位序号。每组 `shots.jsonl` 记录拍摄条件。步率、画质、图形设备和分支版本都会影响结果。

| 场景 | 文中使用的观察位置 |
| --- | --- |
| `fulcrum` | 第 658 步 05 号，753 步 00 和 04 号。离架事件记录在 584 步，视线角取随后第一份快照，转角相对首次记录的运动方向。 |
| `eagle` | 第 540 步 03 和 04 号。画面中的三架飞机来自同一架次。 |
| `crossing` 与 `crossing_dry` | 第 396、526 步看 01 号，第 680 步看 00 号。两组起始内油不同，使用相同的观察位置定义。 |

## 复现图文试验

[手册](handbook.md)记录了阅读、接地、挂载和配置的原生检查入口。天气图在同一物理步切换图层。图中的两次接地使用独立模拟实例。将下列选项分别加入 `godot --path native -- --qa --offline`，结果写入 `build/qa-native`。

| 选项 | 检查内容 |
| --- | --- |
| `--reader-qa` | 机体、设备、展开阅读和历史位置 |
| `--landing-qa` | 收放轮、下沉率对照、曲线和终止恢复 |
| `--tank-qa` | 副油箱配置、逐箱测量、抛箱和回放 |
| `--weather-qa=5,29` | 同一片台风中的座舱、云顶和降水 |
| `--exhibits-qa` | 挂载设备、内构与展台演示 |

声音可以在不连接扬声器的情况下生成。[声场复验](physical-audio.md)列出混音器和录音导出命令，[试听整理工具](../tools/listening_tests.py)检查采样率、声道、位深和长度。由同一物理库生成测量值后再比较波形。运行 `python tools/check_docs.py` 核对本地文档和随文素材。

## 从原生帧生成动图

[连续取景表](../tools/flight_movies.json)使用实际架次的输入和采样步号。生成图片需要前面配置好的原生客户端，编码使用带 APNG 和 libwebp_anim 的 FFmpeg。录制期间没有给模型补动作，画面不插帧。先渲染帧，再统一编码。

```powershell
$shots = (Resolve-Path tools/flight_movies.json).Path
foreach ($scene in "crossing", "crossing_dry", "fulcrum-gear", "wingtip") {
    $width = if ($scene -eq "fulcrum-gear") { 1040 } else { 1088 }
    godot --path native -s res://tests/flight_stills.gd -- $shots $scene motion $width 2 5
}
$source = "build/captures/motion"
python tools/motion_clips.py "$source/wingtip" 0 312 856 8 15 892 build/wingtip.webp
python tools/motion_clips.py "$source/crossing" 1 264 584 8 15 720 build/crossing.png --indexed
python tools/motion_clips.py "$source/crossing" 0 264 688 8 15 824 build/pair.webp --crop 930:410:6:94 --pair "$source/crossing_dry"
python tools/motion_clips.py "$source/fulcrum-gear" 1 30 1920 30 16 736 build/bays.png --indexed
python tools/motion_clips.py "$source/fulcrum-gear" 0 30 1920 30 16 736 build/main.webp
python tools/motion_clips.py "$source/fulcrum-gear" 2 30 1920 30 16 736 build/nose.webp
foreach ($scene in "launch", "bend") {
    godot --path native -s res://tests/flight_stills.gd -- $shots $scene motion 1072 3 6
}
python tools/motion_clips.py "$source/launch" 0 586 730 4 15 796 build/archer.png --indexed
python tools/motion_clips.py "$source/bend" 0 689 753 4 15 812 build/archer-bank.webp
```

[编码工具](../tools/motion_clips.py)依次接收帧目录、机位、起止步、步数间隔、播放帧率、输出宽度和文件名。输出倍率等于步数间隔乘以播放帧率，再除以物理步率。循环末尾短暂停留。APNG 文件采用 PNG 扩展名和统一调色板，静态阅读器会显示首帧。需查看放轮中途的原画时，打开 `build/captures/motion/fulcrum-gear/00900-00.png` 即可。

[按飞机或地区重拍加载图](photographs.md)可以单独生成选中的照片，核对旧版和新版的实际位置。

## 开源基础与设计

| 领域 | 实际使用方式 |
| --- | --- |
| 飞行、发动机与接地 | 直接编译 [FlightGear 2024.1 的 JSBSim](https://gitlab.com/flightgear/flightgear/-/tree/f23dba62df7abce3355ea96d5713ad87cffeb907/src/FDM/JSBSim)，复用其六自由度、质量惯量、动力装置、油箱和起落架接触模型。[SimGear 与 Expat](../third_party/README.md) 提供属性树和 XML 读写。 |
| 画面与平台 | 使用 [Godot](https://godotengine.org/) 和 [godot-cpp](https://github.com/godotengine/godot-cpp) 承载原生客户端。[nlohmann/json](https://github.com/nlohmann/json) 用于仿真接口。 |
| 界面 | 参照 [IBM Carbon Design System](https://carbondesignsystem.com/) 设计布局、色阶和交互，使用 [Carbon 图标](../native/icons/Carbon-LICENSE.txt)、[IBM Plex](../native/fonts/OFL-IBM-Plex.txt) 及 [Noto Sans SC](../native/fonts/OFL-NotoSC.txt)。控件在 Godot 中实现。 |
| 几何与烘焙 | 用 [Three.js](https://threejs.org/) 构造几何，通过 [Embree](https://www.embree.org/) 的 embreex 绑定烘焙遮蔽和部件剖面，由 [meshoptimizer](https://github.com/zeux/meshoptimizer) 优化三角网格。 |
| 结构与系统 | 本项目实现材料连接网络、翼段气动、接触耗能、碎片、水面作用和机载系统耦合。详细分工、近似与待验证的开源求解器见[物理世界设计](physical-world.md)。 |
| 智能体内核 | 内置参照 [DeepSeek Harness (`@deepseek-ai/dsh` / `@deepseek-ai/cordis`, MIT)](https://github.com/deepseek-ai/deepseek-harness) 设计的插件微内核与 JSONL v4 会话轨迹（`native/dsh/`）。玩家、内置 DSH 与本机 MCP 共用[飞行控制台](console.md)。 |

依赖来源、固定版本及构建时改动见[第三方清单](../third_party/README.md)。开发新物理功能先检查现有依赖和可复用的开源项目，使用相同工况对比精度、运行开销和平台覆盖。


## 试玩包检查

在单独的用户目录里启动导出的程序，以下开关都放在命令行的 `--` 后面。它们会运行真实界面、生成截图或录像并在检查结束后退出。Windows 正常游玩不加这些参数。

| 检查目的 | 命令行参数 |
| --- | --- |
| 读取安装后的飞行数据、机库清单、驾驶席、每种挂载和加载图，并保存逐机截图 | `--offline --qa --delivery-qa --show-fleet` |
| 选择歼-8I，安装中线箱，查阅发动机、雷达和座椅，再进入飞行和回放 | `--offline --qa --finback-ui-qa` |
| 选择经国号，分别改动机腹前后位和翼下油箱，再查飞行中的实际装配 | `--offline --qa --idf-ui-qa` |
| 从驾驶机型下拉框开始，按型号复测同一条路线 | `--offline --qa --pilot-qa --pilot=F-20` |
| 检查控制台和智能体热键、确认框、历史和逐级退出，再查飞行时钟与回放 | 分别运行 `--offline --qa --overlay-qa` 和 `--offline --qa --overlay-flight-qa` |

上表的开关直接打开普通窗口，不经过启动器和透明的加载画面。Windows 包还要按玩家的方式启动一次，用 `tools/window_state.ps1 -Exe <包内程序>` 从外部核对启动器、菜单、还原、最大化和全屏往返后的窗口。每一步都要求标题栏由系统绘制、没有残留的裁剪区域，铺满屏幕时是真正的最大化。脚本在看不见的独立桌面上运行，不打扰正在用电脑的人。

`--delivery-qa` 可追加 `--release=2026.12.30.0` 对照程序内部版本。开放名单与候选参数库分开维护。机库只接受已经具备模型和飞行数据的项目，驾驶席还要核对独立座舱。发布前同时检查归档里是否混入未验收的机型。兼容旧录像的 F-5E 保留独立编号。

要复验铰接与轮组，先生成对应版本的三维资源，再按[活动件验收](model-verification.md)记录同一副网格的收放轨迹。静态外壳、活动件和带载飞行各自解决不同问题。多片滑门合拢时，边沿可能紧邻另一扇门。检查程序保留对固定机身的测量，也对相邻门板逐边发射射线。接缝处只允许 9 毫米的相对高度差，不能用整组门板一起偏离机身来通过检查。

文档改图后运行 `python tools/check_docs.py`。单图下方另起一段写斜体图注。并排对照图用 Markdown 表格，每张图在同一单元格内换行，再写各自的图号和图注。替代文本写画面，图注指出值得观察的细节。动画与静态图共用页内编号。
