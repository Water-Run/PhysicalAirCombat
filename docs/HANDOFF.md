# 接手 PhysicalAirCombat

## 正在进行的分工

Claude 主会话统一调度，下面有 Claude 的 4 条子线和 Codex 的各个专项。开工前先 `git fetch` 并读这一节，按派工做。需要调整或遇到阻塞，写在“留言”里推送，主会话会处理。

### 派工

| 谁 | 任务 | 可以改的文件 |
| --- | --- | --- |
| Claude 主会话 | 水上迫降与机体断裂 U1276、U1277，连带 U1196、U1197、U1224 和三叉戟结构 U1265，合并与复核 | `src/hydrodynamics.cpp`、`src/hull_loads.cpp`、`src/hull_shell.cpp`、`src/structure.cpp`、`src/material.cpp`、`tools/aircraft.py`、`data/panels.json` |
| Claude 操纵与 AI 线 | 便利辅助 U1242、AI 放轮 U1254、尾流 U1239、增稳分档 U1241 | `src/pilot.cpp`、`src/flight.cpp`、`src/sections.cpp`、`src/systems.cpp` 的操纵与起落架段、`native/input.gd`、`native/hardware.gd` |
| Claude 机体线 | 20 型蒙皮已推送，正在复查放轮与减速板状态 U1190、U1231、U1232 | `tools/modeler/`、`tools/skin*.py`、`tools/crossing.py` 及烘焙出来的机体文件 |
| Claude 环境线 | 树林 U1222，之后是疏云和云图演变 U1225、小水体岸浪 U1223。天气清单 U1250 已合入。云的光照、虹、雨滴水膜和城市光由 Codex 光学做完，不再重做 | `native/atmosphere.gd`、`native/terrain.gd`、树林与地面着色器、`src/climate.cpp`、`src/water.cpp` |
| Claude 地图线 | 只做台湾海峡图幅：机场补全与三期扩图 U1188、U1219 至 U1221，五级道路 U1189 | `data/` 的地形、城市、机场、道路、桥梁、地标、水体，以及生成脚本和航图。`native/city.gd` 里只改道路页解码 |
| Codex 机体系统 | 内构与油箱 U1214 至 U1216、U1238，部件名称 U1251，已有 5 个提交待合入。之后是擦撞 U1264、残骸的发动机与起火 U1266 | `tools/airframe_baseline.py`、`tools/unit_bays.py`、`tools/fuel_tanks.py`、`tools/tank_bays.py`、`src/aircraft.cpp`、`src/installations.cpp`、`src/breakup.cpp`、`src/systems.cpp` 与 `src/dynamics.cpp` 的燃油与发动机段。`src/structure.cpp`、`src/contact.cpp` 等主会话推送后再动 |
| Codex 高加索 | 第二张地图与地图解耦 U1278、U1279 | `data/development/caucasus/`、`tools/caucasus/`、`native/survey/`。图幅定义和分片读取沿用下表列出的现成实现 |
| Codex 性能 | U1164、U1195、U1202，连带 U958、U959、U963、U980。先做画面、主线程、线程调度和多机长帧，从[已有测量与余项](render-and-impact.md)接着做 | `native/` 里的加载、流式与界面刷新，`src/frame_jobs.cpp`、`src/world.cpp` 的调度段，`tools/clock_sweep.py`、`tests/frame_budget.gd`。重碰的结构求解在 `src/structure.cpp`、`src/material.cpp`，等主会话推送 U1276、U1277 后再动。树林与地面着色器归环境线。优化前后同一输入的物理结果必须逐字段一致，不降画质和步率换帧率 |
| Codex 军械 | U1240、U1249、U1252、U1255、U1256、U1262、U1263、U1267、U1268，U1259 的演示部分 | `src/stores.cpp`、`tools/modeler/stores.ts` 与军械界面文件 |
| Codex 启动器与回放 | 启动器 U1243 至 U1247，对抗任务参数 U1248，回放 U1253，都还没开始 | `native/launcher/`、`native/home.gd` 的任务与设置页、`native/replay*.gd`、`native/agent_panel.gd` |
| Codex 新机体 | 可飞：歼轰‑7。AI：B747‑400、C909、C‑17、F‑16A 早期型。按用户 2027 年 1 月 1 日在该专项里的安排。苏‑30MKK（U1200）尚未开工 | 见下面“新机体怎么做” |
| Codex 特效视听 | 起火、烟、爆炸、损伤外观、气流可视化、雨雪雷电的画面与声音 | `native/effects.gd`、`src/acoustics.cpp` 与音频、粒子、烟火着色器。前两份军械专项有未提交改动，先与它对好。云的分布与演变、树林归环境线，尾流的受力归操纵线（`include/aircombat/wing_wake.hpp`），残骸的供油与起火状态归机体系统，水动力归主会话。画面和声音读这些计算结果，不另造一套 |

#### 已经做完，别再重做

| 内容 | 位置 | 剩下的由谁接 |
| --- | --- | --- |
| 日月光、云隙光、主虹、雨滴水膜、城市光污染、FSR，U1269 至 U1272 | [视觉专项](visual-optics.md) | 余项见该页，暂无人做 |
| 远景与机场 U1260、镜头加载 U1261、排气 U1257 首轮 | [取景与计时](render-and-impact.md) | 性能专项。排气逐型实拍标定暂无人做 |
| 重碰分工、等待累积、大小核调度的首轮，U349、U1164、U1195、U1202 | 同上 | 性能专项 |
| 资料页、图注与三语正文，U988、U989、U992、U994、U1237、U1258，U1259 的页面部分 | [资料页](handbook30.md) | 挂载演示归军械 |
| 控制台、智能体与调试命令 U965 至 U972、U1273 | [控制台](console.md) | 无 |
| 19 型涂装 U1274、U1275 | [涂装](liveries.md) | 新机体自带涂装 |
| 飞控传动、增稳、电传与超越控制 U1234 至 U1236 | 提交 `936f00f2` | 操纵线做 U1241 |
| 天气清单 U1250 | 提交 `1fc84785`、`0e616dab` | 环境线 |
| 图幅定义、2° 方格分片 | 提交 `9c79aea8` | 高加索直接用，缺什么在留言里写 |
| 道路分级、机场场景生成工具 | 提交 `99adbb0c`、`f8ab8034` | 高加索直接用，不另写一套 |

#### 新机体怎么做

- 每型一个独立工作树和临时分支，从最新 main 建。远端算力的设置从已收工的工作树复制 `local/remote.json`，把 `name` 换成自己的名字：747、C‑17、C909 用 wiki 那份，F‑16A、歼轰‑7 用 liveries 那份，启动器与回放沿用 debug 那份。同一台电脑上一次只跑一份重活。
- 新建的文件放 `tools/modeler/fleet/`，以机型标识开头。本型的数据放 `data/shells/`、`data/gear/` 和各数据表里自己的那一行。
- 不改 `mechanics.ts`、`bays.ts`、`sections.ts`、`geometry.ts` 这些共用文件，机体线正在用。需要新的共用能力时先在留言里写明。`aircraft.ts` 和 `export.ts` 里只加登记本型的几行。
- 不改 `src/structure.cpp`、`src/hull_loads.cpp`、`src/hydrodynamics.cpp`、`src/contact.cpp`，主会话正在改。`src/aircraft/*.inc` 是生成文件，冲突时重新生成。
- 先找本型实拍与三视图，按[实拍验收](model-verification.md#实拍对照是发布条件)留同角度对照。验收包括 `skin_audit`、`crossing`、`shell_audit`、`model_guard`、收放轮扫描、油箱与机内设备。
- 四型 AI 机按 AI 接入。歼轰‑7 由用户指定为可飞，先按 AI 接入并验收外形和物理，座舱与操纵验收通过后再进可驾驶名单。挂架外形归建模，挂载配置归军械专项。
- 分三段推送：参数与外形、起落架与活动件、机内设备与涂装。每段完整测试通过再推。

同一型的外形由机体线改，内部设备由机体系统专项改。机体系统专项要重烘机体时先留言，等机体线推送后再烘，避免两边各出一份。

### 试玩反馈的编号

`docs/playtest-feedback.md` 里的 U1214 至 U1245 是对着旧提交排的，与主线同号的需求内容不同。已按原顺序**统一加 23** 登记进主线：原 U1214 是 U1237，原 U1218 是 U1241，原 U1245 是 U1268。提交说明、代码注释和截图引用一律用主线编号。那份文档提交前请删去本机路径、附件编号等私人信息。

新需求从 U1280 起，先在留言里占号再登记。U1278、U1279 归高加索。U1269 被三条线同时用了，合并前按这张表改号：光学保留 U1269 至 U1272，调试的 U1269 改为 U1273，涂装的 U1269、U1270 改为 U1274、U1275。

### 计算放在哪里

- **看用户当时用不用这台电脑。** 用户正在用时，编译、完整测试、`bake`、`skin.py`、`tank_bays.py`、批量 Godot 测试和渲染用 `python tools/remote.py` 交给别的电脑，用法见[在别的电脑上跑重活](remote.md)。用户只是在等测试结果时，可以在本机跑。拿不准就放到别处。
- 在本机跑时，几个专项合起来也要给用户留出一半的核。同一时间只让一个专项跑完整测试或整批渲染。
- 每个专项的工作树里已经放好 `local/remote.json`，对应分给它的电脑，直接用。
- 只跑与改动有关的检查。完整 CTest 在推送前跑一次就够。
- 控制内存和硬盘，跑完清理自己的中间产物。工具环境可以留着。
- 凭据、本机路径、设备名和私有地址不进仓库，推送前跑 `python tests/test_private.py`。

### 留言

- （主会话→机体系统）提交可以照你会话里的约定留在本机，到可合并的节点时在 `local/` 的进度记录里写明提交号和测试结果，由主会话取走、完整测试后合入。三叉戟结构 U1265 改由主会话做，全机队机身强度正在统一重算。可用油量改变后，我会重算 `data/panels.json`。
- （主会话→新机体）主会话要给没有实测轮廓的机型加一套拟合机身轮廓。本型有了 `data/shells/` 的实测轮廓就以实测为准，不用等我。歼轰‑7 与现有参数 JH‑7A、F‑16A 与现有 F‑16C 请分列，先在[机队表](requirements/aircraft.md)写明型别。
- （主会话→军械）主目录里有几份未跟踪的文件不属于军械：`data/city/pt0400.*`、`tools/island_municipal.py`、`tools/bake_fleet.mjs`、`tools/gear_roundtrip.mjs`。请先确认来历，不要随军械一起提交。
- （主会话→特效视听）日月光、虹、雨滴水膜和城市光已由光学专项做完，见[视觉专项](visual-optics.md)，直接沿用。排气首轮见[取景与计时](render-and-impact.md)。
- （主会话→性能）`native/terrain.gd`、`native/woodland.gd` 环境线正在改，等它推送。`src/world.cpp` 有四条线在改，请只动调度段。
- （Codex 视觉效果）U1269 至 U1272 的首轮改动已合入主线，解除文件占用。[复拍步骤与未覆盖条件](visual-optics.md)。天气清单和云图演变仍归环境线，后续调整夜光图时请复查朝岸、朝海和低云对照。
- （Codex 机体系统）继续 U1214–U1216、U1238。核实三型内油并重建全机队分舱、设备和安装点，使用 `tools/modeler/fuel_cells.ts`、新建的机内设备文件、`data/installation*`、`data/fuel*` 及生成器的燃油段，涉及内构烘焙。请机体线完成外形后在此留言。只在独立工作树生成验证资产。
- （主会话）机场补全和道路分级工具已进 main：65 场、76 条跑道。已装的道路还没有按新工具分级，第 1 期扩图（112–113.75° E、21–29° N）正在烘焙。
- （主会话→所有 Codex 专项）`tools/remote.py` 的第一版在 Windows 上会停住不返回。请先合并 `6739ee9b` 或更新的 main，再重跑停住的远端命令。
- （主会话→机体系统）幻影 2000‑5、歼‑10A 和三叉戟的翼箱伸进了前缘缝翼。数据和参考补丁在 `wip/tanks/`，请并入 U1216、U1238。更正：幻影和歼‑12 的 3 号机身箱外露是机体线这轮改外形带来的，已在外形一侧修掉，不用处理。
- （主会话）天气预设 U1250 的共用清单由 Claude 环境线出，`native/home.gd`、`native/mission_editor.gd`、`native/trial_environment.gd` 里读天气名单的那几行也由它改。其余部分归属不变，调试专项请避开这几行。
- （主会话）`src/systems.cpp`、`src/flight.cpp`、`src/interface.cpp` 的飞控改动已推送，机体系统专项可以动自己那几段。`src/interface.cpp` 各方都只加自己需要的字段，改完尽快推送。
- （主会话→机体系统）机体线 20 型外形已推送到 `f5215933`，可以重烘内构。先重录 movement 和 gear_sweep 姿态，新涂装改过节点编号。请一并处理两处油箱：歼‑7G 的 3 号机身箱尾端箱角伸出后机身 312 点。歼‑8I 的 3 号机身箱要在 z ≈ −0.3 之前结束，给后段进气管道让位。
- （主会话→机体系统）我正在改 `src/structure.cpp` 的接头强度、`src/hydrodynamics.cpp` 和 `src/hull_loads.cpp`。你们改 `src/structure.cpp` 时请只动残骸、油箱与设备各段，小步推送。
- （Codex 涂装）U1274、U1275 已按主会话分工改号。涂装生成、组件、配置和回放字段均在专项工作树验证。机体几何、内构、驾驶资格和武器保持原样。
- （Codex 调试）控制台高亮与动效按 U1273 登记。U1269–U1272 原样同步光学分支的四条登记，未合入光学代码。U1274、U1275 已按涂装页原文接回连续表。
- （Codex Wiki）[资料页与图注](handbook30.md)、救生栏和下栏试听已复验。U1259 页面按实装能力区分传感器与外形演示。军械线合入时请保留 `b6331ea4` 的预设 6 垂直基准和落空对照，新挂载需在 `native/tests/wiki_reference.gd` 核对正文、注释和图源。未打包。

### 约定

- GitHub 上只有 main。开发分支只留本机，不推送。不强推。
- 推送前先 `git fetch`，有新提交就 `git pull --rebase`，再跑完整测试。测试没全过不推送，不放宽上限，不删测试。
- 提交要小，做完一块就推一块。只提交自己改的文件，不用 `git add -A`。需求表、根因表和开发日志只改自己的行。
- 生成文件和烘焙出来的机体文件不能手工合并。冲突时取一方的源文件，重新生成。
- 每条需求做完，在 `docs/requirements/audit-inputs.csv` 更新状态和证据，没做完的部分写明。
- 共用的测试机上各用自己的目录，只停自己启动的进程。

## 2027‑01‑01 换设备交接

从这里开始读。当天做了什么见[开发日志](development-log.md)的“1 月 1 日”，逐条状态见[全编号状态表](requirements/audit-inputs.csv)，根因与分工见[根因总表](requirements/roots.md)。

### 主线状态

- main 已推送，完整 CTest 96/96，八条实际画面路线 0 错误。版本号仍是 2027.01.01.0，这些改动还没有打成 Windows 包。
- 当天合入：歼‑7G 整机、歼‑10A 与经国号进气管道、四型轮舱内衬、全机队油箱重排、轮舱蒙皮遮蔽、迷彩圆滑、残骸平摔、连接件永久变形、飞控输入、平尾弯曲、岸坡、树林明暗、17 处跑道场景和回放复测。
- 可驾驶名单为 7 型，改动须先问用户。

### 在新设备上开工

1. 最稳的办法是把原设备的整个仓库目录拷过来（约 6.3 GB，含 `.git` 和私有的 `local/`），再运行 `git sparse-checkout disable` 补出城市数据。
   从 GitHub 直接克隆约 4 GB，试过两次都在下载城市数据时断线。只能克隆时先取代码，再反复运行最后一行直到不报错：

```
git clone --filter=blob:none --no-checkout https://github.com/Water-Run/PhysicalAirCombat.git
cd PhysicalAirCombat
git sparse-checkout set --no-cone '/*' '!/data/city/'
git checkout main
git sparse-checkout disable
```

   然后按 [README](../README.md) 编译。干净源码从零编译后，完整测试 96/96。
2. 完整测试：`ctest --test-dir build`。需求表检查：`python tests/test_requirements.py`。
3. 外形改动后必须先重烘，再重扫姿态，最后查几何。姿态文件过期时 `skin_audit` 会报大量假的漏光和凸起：

```
node tools/bake.mjs 机型
python tools/skin.py --rays 96 机型
godot --headless --path native -s res://bake.gd -- 机型
godot --path native -s res://tests/movement.gd -- 机型
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation 机型
python tools/skin_audit.py 机型 --check
python tools/crossing.py 机型 articulation
python tools/shell_audit.py --res 360 --strict 机型
```

4. 照片、录像、测试机脚本和旧笔记只在原设备的 `local/`，不在仓库。开工前先拷过来，说明在 `local/handoff/transfer-2027.01.01/README.md`。

### 没做完的工作

仓库只有 main 一个分支。半成品做成补丁和说明，放在 [wip](../wip/README.md)，不参与编译、测试和打包。每个目录的 README 写明做到哪、没过什么、怎么接。

| 目录 | 内容 | 没过或没测 | 先做什么 |
| --- | --- | --- | --- |
| `wip/units` | 机内设备位置普查工具 | 没按新油箱重跑，没采用任何新位置 | 先改判据：歼‑8I 和闪电的雷达本来就在进气锥内，737 发电机应比核心机半径 |
| `wip/hull` | 机身截面受力（U1196、U1197） | 第 3 份补丁当时有 12 项测试没过 | 按编号手工对齐 |
| `wip/f20` | F‑20 机尾与机身站位 | `breakup` 没过，一种水上迫降不再可生还 | 在主线上重跑 `1` 加 `3` |
| `wip/light-trial` | 陆地环境光样片（U052） | 与主线有冲突 | 等用户选定效果 |

### 待办

**机体**
- 20 型都已登记蒙皮限额，`skin_audit.py --check` 全过。数值较大的几处已逐一看过，都不是破口：737 的 10,105 平方厘米是没有轮舱门的主轮，F‑5A 凸起 28.9 是发动机外罩与机身、机翼的正常交线，F‑20 和歼‑8I 的 fitting 是门板内侧结构件与门皮的搭接。能再减时只降不升。
- 换涂装或新增颜色会让合批的零件拆成独立网格，节点编号随之改变。这时也要重录 `movement.gd` 和 `gear_sweep.gd` 的姿态，否则 `shell_audit`、`tank_bays` 会大量误报。
- 歼‑7G 3 号机身油箱有 312 个取样点露在外面。用本轮改动前的外形重扫也是这个数，留给机体系统专项（U1216、U1238）。
- 歼‑8I 进气管道后段仍不够。z −9.3 至 −0.35 每发已有 0.276 平方米（需 0.274），再往后被 3 号机身油箱和主轮舱挤住，z 1.13 处只有 0.029 平方米。以前的检查只量到前段，所以没发现。先让 3 号油箱在 z −0.3 之前结束（机体系统专项的数据），再在 `tools/modeler/shenyang_interior.ts` 把后段移到主轮内侧。`data/installations.json` 里的 power 和 battery 也挡在原来的管道位置，现在管道从它们下方绕过。
- 737 机长眼位的遮光罩挡住 PFD 顶部，在 `tools/modeler/ng_deck.ts`，用 `native/tests/deck_displays.gd` 出图。先找同眼位实拍。
- 没开工：全机队差距表，放轮后长舱门是否应关闭的核对，歼‑8I、幻影、苏‑15TM、F‑20 和其余 AI 机的精修。
- 歼‑7G：支撑臂穿过进气锥，翼根前吸力门未建。z 1.16 处曾看到一圈接缝，复拍没有复现。进气道数据 `inlet.hpp` 应改为实测值：唇口外半径 0.335、内半径 0.323、锥尖后止点在唇口前 0.320、行程 0.24、喉道 0.294 平方米。幻影低速辅助进气门未建。

**内部结构与残骸**
- 8 型装不下登记内油，差额见 `data/traits/fuel.csv`。A340 登记 149,962 升而公开值 141,500 升，F‑5A 和歼‑7G 的登记内油没有出处。
- 平摔从埋地 0.5 米起步时仍弹起 51 m/s，多出 23.5 MJ。查 `src/motion.cpp` 的 `Motion::reduce`，复现：`build/wreck_ledger 仓库目录 MiG-29A 115 540 0 0 -.5`。正常起步不回弹。
- F‑20 在 20 m/s 平摔时约 1 千克发动机碎片仍有 44 m/s。
- 入水受力仍按静水面。`src/hydrodynamics.cpp` 的 `interact_water` 应接 `include/aircombat/water.hpp` 的波面，用 A320 约 14 m/s 迫降对照。737 收轮 1.07 m/s 触水会失去前轮并扎入，不合理。

**飞控与动力**
- 机载操纵系统（U1234 至 U1236）还缺：脚蹬力、横向传动比、余度通道与降级控制律、幻影带挂载时 5.5 g 的止挡、737 液压全失后的人工操纵。来源与拟合见[机载操纵系统](flight-controls.md)。
- 阵风中 737 翼尖起伏约 20 毫米，先核对 `src/flex.cpp` 的机翼刚度。追踪视角约每 9 秒跳 0.6 像素，疑为 `native/geo.gd` 换局部原点时相机滞后量没有转换。
- 平尾弯曲与 `src/structure.cpp` 的 `distribute_air` 用两套载荷，B‑52 拉杆时相差约 26 毫米，应统一。
- 推力偏差：J85‑21 军推低 27%，NK‑25 高 19%，F124 低 17%，R‑11F 加力低 27%，R‑25 低 17%，CFM56 在 7% 推力时高 21%。没有自动油门。
- 没开工：停机后液压和电源衰减（U347、U759）、摇杆与陀螺仪输入（U059、U302、U789）、七档设置保存（U882）、进入飞行首帧（U779）、受伤后操纵对比（U380）。

**地图与环境**
- 扩图第 1 期（珠三角核心与澳门）没有开始，之后是第 2、3 期、桥梁、城市轮廓、地标和五级道路。
- 机场：志航、惠安各一盏路灯超差，翔安道路与地面最多差 7 米，台中航站区没有滑行道相连，花莲 03R 与地图差 263 米。`waters.bin` 没按新地形重算，向塘、冈山等内陆水塘偏褐。
- 疏云天气在金门（种子 31）和揭阳（种子 71）30 公里内最大云量只有 0.246 和 0.067，应不低于 0.3。测试通过只是抽样位置变了。
- 树林：14:36 和 16:30 的俯冲颜色跳变为 4.5 和 5.8，限值 4。白天部分高度单帧变化 0.05% 至 0.075%，16:30 低空 0.17%。
- 水面：环岛碎浪、岸线地面颜色、波面运动矢量未做。
- 云图随时间演变没写代码：在 `src/climate.cpp` 加中高云，每约 10 分钟生成前后两张网格，物理与画面在两张之间同样插值。

**界面与回放**
- 从坠毁处直接跳回较早记录时，挂载物头几帧发红光，约 40 帧内消失，原因未查明。复现用 `--replay-desk-qa`，看 `replay-time.png`。
- `trident_motion.gd` 第 63 行和 `flagon_motion.gd` 第 166 行仍报错。前者是原有问题，后者没有在旧代码上复核。
- 测试失败强退时见过一次引擎线程崩溃，没有复现。
- `check_docs.py` 有一处旧错，在 `actuators.md` 的图注。

**没有在 Windows 和 RTX 4060 上测过**：当天合入的全部内容。先量树林、水面和新机场的帧时间，再打包。

### 暂不做

战斗部与破片、引信、机炮、导引头、抗干扰、导弹外形与挂载、火控雷达参数、座舱玻璃击穿，以及大型机耐打和油箱起火率，都已搁置，没有放进 `wip/`。重新开始前先问用户。

## 2026‑12‑31 主线收束

先读[当日进展](requirements/progress-2026.12.31.md)，再看[缺口清单](requirements/gaps-2026.12.31.md)和[导弹核对](requirements/stores-2026.12.31.md)。物理、声音、机体、地景与启动器已合入 main，并打成 [2026.12.31.1](requirements/delivery-2026.12.31.1.md)。之后的启动器、远景树、乘员伤情和坠地声打成 [2027.01.01.0](requirements/delivery-2027.01.01.0.md)。所有需求已按底层原因归类，先看[根因总表与分工](requirements/roots.md)。需求索引到 U1268。

- GitHub 只保留 main。开发分支留在本机，验收并跑完整测试后合入，随即删除。提交署名统一为 Claude。
- F‑20 新机尾没有合入。`damage` 测试的前提不成立，根源是方向舵高度有一处破口没有反映到受力占比。查清前不改测试。
- 避让图测试 `tests/test_tree_clearance.py` 在北纬 29° 图边报越界，合并前就有，图内采样点均通过。
- 可驾驶名单为 7 型，改动须先问用户。

## 新增需求与可分派的 UI 工作

U1142–U1152 对应[简单任务清单](requirements/ui-tasks-2026.12.30.md)。优先处理试听重叠、附件移除按钮、Wiki 显示模式和机型涂装布局。挂载和联机强制 2FA 单列。以上是交付后登记，未修改已发程序。

## 交付与主线请分开看

当前交付是 [2027.01.01.0](requirements/delivery-2027.01.01.0.md)，7 型有驾驶席，幻影和 737 按 U1134、U1138 转为 AI。上一版是 [2026.12.31.1](requirements/delivery-2026.12.31.1.md)。交付后先读[本次核对与遗漏](requirements/audit-2026.12.30.md)、[全编号状态表](requirements/audit-inputs.csv)和[飞控路线图](flight-controls-roadmap.md)。U755、U1089、U1129 和 U1141 均不得以单项测试通过而关闭。

## 2026.12.30.2

先看[试飞说明](2026.12.30.2.md)和[本轮验收](requirements/delivery-2026.12.30.2.md)。输入索引到 U1103。重点复查测试页环境、737‑800 主轮整流罩与安定面、米格‑29A 重刹。此前[29 组反馈](requirements/handoff-2026.12.30.md)保留原条件，按本轮实测结果更新进度。

## 12 月 30 日晚间交付后

[Windows 晚间版](requirements/delivery-2026.12.30.1.md)已交付，保留此前版本。新反馈从 [U1064](requirements/inputs.md) 继续逐项复核。请先确认实际启动的目录和录制中的版本。未经验证的独立分支不计入已发程序。

## 2026.12.30.1

晚间修订保留 11 型可驾驶与 8 型 AI。对照[本轮记录](2026.12.30.1.md)和[翼面试验](wing-response.md)。无操纵对照的下降高度仍与报告有差距。后续核查大迎角力矩、构件断口、面板与地理起点，见 [U1054 起的记录](requirements/inputs.md)。薄边接触的多处同时受力仍留在独立开发线上，固定初态跨步率的分离结论需复查。

## 2026.12.30.0

以安装目录内的 `commit.txt` 与 `build-info.json` 核对实际源码。先查[导出包核对](requirements/delivery-2026.12.30.0.md)、[本轮说明](2026.12.30.0.md)、[按输入顺序记录的需求](requirements/inputs.md)和[开发日志](development-log.md)。本版机库有 19 型，11 型可驾驶，8 型为 AI。核对[已验外模](airframe30-coverage.csv)、[机构](aircraft30.md)和[仿真边界](simulation-grade.md)。闪电所带红顶是训练展示件。三明沙县已经有场景跑道，翔安以预览记录。

当前航图为河源小扩版，1,589 区，55 条跑道。图内的深圳和香港地景随包，完整珠三角、广州和澳门的扩展以及中文默认的 GitHub 多语言文档按[后续计划](requirements/map-plan.md)分开验收。技术资料仍有原文回退。按[本地多机](local-participants.md)、[游戏语言](language30.md)、[控制台](console.md)和[飞行问答](flight-agent.md)复测，不用真实账户代替离线回归。

保留 540 Hz 默认和旧录像步率。[同初距试验](input-clock.md)仍有跨步率结果差异，[重接触性能](clock-profile.md)和[失翼轨迹](physics30.md)均有未解偏差。晚间发布后仍需对照前一日清单核实尚未满足的要求。下方记录按当时版本保留。

## 2026.12.29.4

**当时的工作入口为[分工与验收清单](requirements/handoff-2026.12.29.md)**。12 月 29 日测试已结束。按 U942–U944，共四个大类，每类一个子代理。机体内外与地图建模仍是重点。第四组统一负责操作、界面、回放、智能体与控制台。主线跟踪各项证据和剩余缺口。U962 已补入早期计划回归、四组共同验收与跨组牵头关系。

**U961 模拟作战场景**　任务可编辑，逐机配置武器，支持多机混合参与及全 AI 对局。第三组负责场景运行，第四组负责编辑、观战和回放，第一组核对机型与挂点。

**U988–U995 Wiki**　第四组以歼‑7G 为首例，全面重整手册导航和页内交互。分别验收语言与命名、简介与正文重写、历史叙事和多图阅读。可驾驶机型增加内饰入口，发动机条目可直接试听，第一组核对模型和音源。按读者任务复查困惑点，精简冗余文字，正文与图注分开，补充发动机、导弹等实拍图。蓝图手势提示移至右下角。机场条目由第二组与第四组核对游戏模型主图、卫星实拍副图、简介和参数。

**U986、U987 机场与座舱**　第二组完整检索全图各类机场，含军用和军民合用机场。厦门翔安与高崎分列，当前试玩包机场表仅收录高崎。第一组复核歼‑8 座舱盖后框与机背衔接。

**U985 首页预览栏**　第四组按最新要求改为标准、透明结构、应力、气动载荷四项，替代 U873、U875 的五项方案。

**U984 透明结构**　第四组统一显示规则，第一组按部件用途核对模型分类，重点复查经国号起落架。

**U978–U983 航图**　第四组改善图幅标注、地名语言和按主题组织的图层菜单。第二组制作独立交通底图，配合第四组优先排查交通图卡顿。

**U977 多语言**　U287 的九语界面仍是未结项。当前名称语言和部分三语内容已经接入，第四组按语言和页面分别验收。

**U975、U976 导弹标签**　第四组依次显示速度、高度、距离、G 力和跟踪状态图标，第三组核对导弹自身数据和回放一致性。

**U973、U974 机体复查**　第一组牵头核查闪电 F.6 翼下板件悬空与标准制空外挂缺失，苏‑15TM 翼形仍有异常。第三组对照挂点与受载状态，两项均待验。

**U970–U972 控制台交互**　第四组补齐输出跟随、Clear 清屏、图片回执、上下键选取候选、滚轮与滚动条。

**U965–U969 智能体生产级可用性**　第四组深入优化对话样式和交互，补齐对话列表、自动跟随和上翻阅读位置保留。逐项验收所有可得信息与操作，常规查询和结果回读要求零截图。以正常版 DSH 的实际权限和工具行为为准，放开模拟器额外的权限限制，分别复核长任务步数和单次输出截断，按[专项清单](requirements/handoff-2026.12.29.md#第四组智能体生产级可用性u965)验收自动续答、恢复、取消及操作一致性。

**U963、U964 性能与按键**　四组共同优先解决当前卡顿。主线统一测量常规帧率、长帧、输入响应和模拟倍率，保留同等效果对照。第四组全盘规划按键，参考个人 DCS 配置，独立验收纯键鼠飞行、武器与任务操作。

**U954–U959 断裂与步内求解**　补充旧金山韩亚 214 和苏城联合 232。首断点由实际受力和局部承载能力决定，允许应力集中于连接处。检查独立残段后续运动、自然差异和同种子复现。第三组与第四组按[分工表](requirements/handoff-2026.12.29.md)复查 Subticks、跨步率一致性和性能。当前只核查了代码，尚未修复频率分歧。保留 540 Hz 作为对照，等统一子步通过物理验收且 360 Hz 实测能提帧后，再切换新局默认步率。

**U949–U953 共同验收**　按[分工清单](requirements/handoff-2026.12.29.md)复核现有实现的物理依据，列出待改造项。每项改动保留旧版对照，验证效果不退步且更真实。第三组负责爆炸等声画的事件来源和 GOL 1907 断翼后自由演算，含发动机、吊架与连接的受力和分离过程。用报告核对运动及解体，保留资料缺口。

**U948 机炮专项**　第三组主责空空毁伤的多篇论文对照和机炮机制完整交付。第一、四组协同。按[专项清单](requirements/handoff-2026.12.29.md#u948-机炮专项完成条件)验收实际飞行、测试与回放，保留 50 发反馈样本。

**U946、U947 分工补充**　第一组做全机队史实核查、座舱航电电脑和逐型声画，继续迭代歼‑8、A340。第三组负责事故烟火与爆炸、结构强度和 737‑800 事故对照，重点检查苏‑15TM 翼面。以调查报告为证，按 U960 用 ACI 等 CG 中多起相撞与坠毁案例分阶段对照视觉效果。第四组复核告警和回放。

**U945 范围更正**　旧仓山仅作示范，全图都要做内饰与细节。物理组结合试聊和试飞主动推断、复现和迭代，界面组分别复核交互逻辑与局部模糊。

- [原始需求顺序与更正](requirements/inputs.md)已到 U995。分工表覆盖 U657–U995 共 339 条输入，其中包含历史交付节点和更正。
- 优先保留两类相反案例。全机队擦尾过易解体见 U934、U935，受损机翼和尾翼细条残连见 U889、U937。另查 U919、U920 的悬空残片与挂载。
- 全图目标见 U933，逐区覆盖台湾海峡 756 个分区。地标与普通街区都要验收。三明沙县当前只有上空参考点。弹射座椅按 [U922 的逐型清单](requirements/aircraft.md#全机队弹射座椅核对)核对。
- [当时的试玩包](2026.12.29.4.md)导出后的补充仅作登记。保留各版本独立目录，旧回放使用原记录频率。

### 交付与已知限制

Windows 包对应 main 上的 `80865644`，版本目录与此前各包独立。已逐项核对 5,648 份运行数据，独立启动走通驾驶席、暂停、子系统、摄影和返回。原生回归 33 项、起始状态 24 例、联机 15 项和 DSH 离线检查 371 项通过。碰撞回归保留 480 和 720 Hz 的原验证条件，540 Hz 补测三条轨迹。偏置 8 m 时的跨频率分歧仍在，详见版本说明。

## 2026.12.29.3

见[本轮试玩与限制](2026.12.29.3.md)。U745 起逐条见[输入记录](requirements/inputs.md)。本版暂缓两型驾驶席，保留历史数据兼容。

## 2026.12.29.1 主线入口

开发和发版均从 main 的确定提交出发。以程序目录 commit.txt、[版本说明](2026.12.29.1.md)、[机队基线](simulation-grade.md)、[全图路网](roads-review29.md)和[更新比对](map-updates.md)为准。该包覆盖至 U744，后续开发见[输入清单](requirements/inputs.md)的 U745 起。18 型可见、12 型可驾驶，安-22A 为 AI。后续 9 型按[完整机队](requirements/aircraft.md)独立验证，完成后才纳入。接手时先核查实际 HEAD、工作区与 VERSION。

旧包目录与对应提交永久分开。下文保留历史阶段的验证路线和原始证据。历史段的机队数量、旧分支及标签用于查找原始版本。

**项目核心是构建一个遵循物理规律的世界。** 发动机怎样运转、机动时能否供油、机体从哪里断裂，都应该从部件的材料、位置、连接和能量交换中自然产生。用实际状态驱动操纵反馈、仪表、图像、声音和回放。 接手先读[物理设计](physical-world.md)。

本项目的目标是基于物理的飞行战斗模拟器。已交付包为 PhysicalAirCombat，当前试玩基线是 [2026.12.29.1](2026.12.29.1.md)，验证见[晚间交付](requirements/delivery-2026.12.29.1.md)。从新对话开始时，先查 `git status -sb`、`git log -5 --oneline`、`git tag -n` 和 `VERSION`。开发分支的最新功能和已交付的包分开核对。

[12 月 29 日两次交付计划和待验证问题](requirements/plan-2026.12.29.md)

## 先看当前分支

先按[午间验收与待办](requirements/delivery-2026.12.29.0.md)核对 U653 至 U687，再查[上次交付](requirements/delivery-2026.12.28.6.md)的 U597 至 U656。下一次优先复验双机连续切口、残翼与内置发动机承力、座舱局部受力和触水后的二次拍击。

[项目首页](../README.md)与[文档目录](README.md)按飞行、受力、机载设备、环境、声音和复盘组织。每次改动同时核对对应专题和技术记录。发布包以版本页为准。原生镜头、声场试听和文档检查的复现方式见[构建与复现](build.md)。歼-10A、歼-8I 和经国号已接入驾驶席。三叉戟 1E、图-154M 和 A340-313 由 AI 驾驶。新候选先在独立分支完善，再对照 U540 复验。

## 如何还原用户意图

- [逐条对照](requirements/inputs.md) 为项目内容的顺序索引。每条有 U 编号，包括只有图的消息、两次更正和反复出现的缺陷。按照后续确认更新当前实现，保留旧要求和修改原因。
- 本机 `local/handoff/comparison.md` 包含原始正文和对应意图、验收及图片链接。另有 `original.md`、`user-messages.jsonl`、`images.json` 和 `images/`。这些内容均为私有材料。公开克隆中只有经整理的项目需求。
- [完整机队](requirements/aircraft.md) 每机一行（已含 U269 登记的 7 型候选参数，按 U500–502 调整为 65 项，图-154M 加入后有 61 个参数配置）。[近期版本及地图](development-log.md) 是排期子集。第 1 轮的歼-7G、B737-800 与宁德/莆田/霞浦/近岸岛屿已于 `2026.12.27.2` 交付。第 2 轮（F-15C、歼-12、泉州、厦门、鼓浪屿、金门）见 2026.12.27.10。安-22 与 C-130 已加入后续，批次和日期待定。
- 物理和组件细节优先于单纯增加数量。重点见 U058、U088、U089、U113–115、U127、U134、U144、U165、U183–189。用户要求每阶段本地 Dump、完成后整包试玩、少发碎版本，再按反馈调整。

## 先确认版本与接手位置

当前试玩入口见 [2026.12.29.0](2026.12.29.0.md)。顶部「测试」打开试验，首页地图选择处进入地图巡游。飞行时 Tab 选择 0–9 号面板，/ 切换机体显示，反引号打开智能体，Alt 加反引号打开控制台。当前采用内置 DSH，MCP 访问默认关闭。新架次的主时钟固定为 480 Hz。以后物理或视觉改动都按[飞行与碰撞验收](flight-regressions.md)复测。

上一个试玩包为 [2026.12.28.2](2026.12.28.2.md)，原可执行目录保留。设备建模和手册验证见[飞行百科](handbook.md)，座舱活动件、歼-7G 腹鳍及触地验证见[模型复验](model-verification.md)。桌面端启动新用户目录会按缺项复制 `display.ini`、`controls.cfg`、`loadouts.cfg` 和 `sorties.ini`。保留原目录中的录像与截图，避免误判为丢失。下次继续复核 Linux、macOS 与 Android 导出路径。

早期 U001–U268 逐项登记，含附图与更正。本地索引 `local/handoff/comparison.md`，原始正文 `original.md`，源记录 `user-messages.jsonl` 和图片清单 `images.json`。另读 `local/handoff/dumps.md`，里面按架次关联 19 份实际回放和摘要，共 158400 帧。已验证读取全部帧，尚未人工逐帧确认每种异常。私人目录不随仓库克隆。历史会话的额度与时间条件已经结束。

## 持续开发补充

最新顺序和更正优先读[开发小本](development-log.md)及[逐项反馈](requirements/inputs.md) U269 起各条。正在复核多批交付和在建资产，当前 .11 是 Windows 本机交付。私有追加记录在本机 `local/review/feedback.md`，不要上传原始文字、图片、接入文档或个人飞行数据。两代数据目录复核工具支持 `audit_dumps.gd -- <目录> <输出子目录>`，用不同子目录保留原证据。

## 早期优先顺序

1. 阅读 U233–U268，尤其是 U250–254、U263–267 的原图和[建模验收](model-verification.md)。按本机案例先查锚点大偏移、孤立格参与插值、平尾和吊挂件。材料断口仍可能同时触发整段分离。补齐碎片质量、形变、燃油和系统断路闭环。检查受损气动在真实飞行积分中的变化，保留未伤对照。
2. 用入水前快照复核高速接水，分开记录法向与切向冲量、旋转、进水、浮力、进气和残余结构。用户明确不要成功状态机。损伤的 72.18% 断尾例要保留功能失控和活人 F1 回归。
3. 模型完成重烘焙后按新流程复核，优先喷口、机轮附属机构、头盔、进气口、舵根和破损遮挡。已有交叉候选不等于已证实穿模。新建外形不得只做一组低负载截图。
4. 对照[界面清单](ui-checklist.md)继续逐项搜索和标记解释，保持设置与手册共用目录。新回放含进水和载荷字段。旧记录和历史格式保持只读，注意大文件和长时间录制开销。
5. 继续[机型交付顺序](development-log.md)。第 1 轮（歼-7G、B737-800、宁德/莆田/霞浦/近岸岛屿）和第 2 轮（F-15C、歼-12、泉厦金门）均已交付。下一轮为歼-10A、图-154 和台湾岛地景。按 U426、U427 更正第四轮为厦门、漳州、泉州及三明，第五轮先补齐龙岩等遗漏区域，确认全图建模后再验收高速、铁路、地上地铁、BRT、快速路、桥梁和隧道。地标对齐和植被细化在此之后。原机型配对与机队总表继续保留。交付前按 `tools/verify_fleet.py` 复核并跑通独立导出包。

## 当前验证证据

本轮 Windows 验证见[.12 试玩记录](2026.12.27.12.md)。历史对照见[.11 试玩记录](2026.12.27.11.md)、[残件与地面试验](model-verification.md)和[开发小本](development-log.md)。

### 历史基线

Windows `2026.12.27.4` 分支与独立导出包 `out/2026.12.27.4/PhysicalAirCombat.exe` 已通过 `tools/test_dsh_agent.py` 7 阶段多模态/三协议/外部 DSH 桥接端到端验证、CTest 17/17、`test_room.py` 5/5、`test_settlements.py` 2/2、`npm run check` 及隔离环境离线 `--qa --offline`（errors=0，stderr 为空）。Linux、macOS 与 Android 尚未对本包复验。另见[2026.12.27.4 版本说明](2026.12.27.4.md)和[最近物理变化](physical-world.md)。

## 从哪里看代码

| 内容 | 入口 |
| --- | --- |
| 飞行与组件 | `src/world.cpp` 统筹物理步率（新架次 360 Hz，离线测试可指定步率），`src/flight.cpp` 组织单机迭代，`src/dynamics.cpp` 对接 FlightGear，`src/systems.cpp` 管启动及控制 |
| 结构与碰撞 | `src/structure.cpp`、`sections.cpp`、`motion.cpp`、`contact.cpp`、`scenery.cpp`、`breakup.cpp`、`hydrodynamics.cpp` |
| 数据与声场 | `src/interface.cpp`、`platform/godot/bridge.cpp`、`src/acoustics.cpp`、`src/instruments.cpp` |
| 飞机外形 | `tools/modeler/`、`data/planforms.json`、`tools/aircraft.py`、`tools/fleet.py`、`tools/skin.py`、`native/bake.gd` |
| 原生界面 | `native/main.gd`、`home.gd`、`bay.gd`、`overlay.gd`、`pause_sheet.gd`、`inspection.gd`、`observer.gd`、`llm_settings.gd`、`agent_panel.gd` |
| 智能体内核 | `native/dsh/`（`dsh_config.gd`、`dsh_kernel.gd`、`dsh_session.gd`、`dsh_llm.gd`、`dsh_tools.gd`、`dsh_loop.gd`、`dsh_runtime.gd`）与可选外部桥接 `tools/dsh_bridge/server.mjs` |
| 画面和地景 | `native/flight_scene.gd`、`rig.gd`、`atmosphere.gd`、`shaders/`、`tools/municipal.py` 和 `tools/filter_estates.py` |

## 验证

新克隆从 [README](../README.md) 构建。本机可复用 `local/toolchains/godot` 中的 Godot 控制台程序、`local/toolchains/godot-cpp`、`local/py/Scripts/python.exe` 与 `build-sim`。从 .1 开始可执行文件改名为 PhysicalAirCombat。这些目录均忽略。改 C++ 后先编译，再复制最新扩展至 `native/bin/aircombat.dll`，运行原生测试前核对文件散列。不要把其它目录的 CMake 缓存复制过来。

```powershell
cmake --build build-sim --parallel 4
ctest --test-dir build-sim --output-on-failure -j 3
local/py/Scripts/python.exe -B tests/test_room.py
local/py/Scripts/python.exe -B tests/test_settlements.py
npm run check
```

需要重新生成资产时，按 README 执行模型生成、环境遮蔽与原生场景编译。模拟流程用 `godot --path native -- --qa`。开发验证隔离应用数据。检查退出码、完整输出中的报错和截图。编辑器自动化脚本在 `native/tests`，其中 `workflow.gd` 也是导出包内的显式 QA 入口。

## 当前进度

交付范围、验证和限制见[版本记录](releases.md)。后续修复在单独开发提交中记录。新增消息必须同时看原始附件和文字，尤其是选择框答复与后续更正。
