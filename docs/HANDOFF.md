# 接手 PhysicalAirCombat

## 2026.12.29.4

当前试玩包见[飞控、540 Hz 与座椅复测](2026.12.29.4.md)。本轮文档整理到 [U924](requirements/inputs.md)。后续补充先登记，原图只留本机。试玩目录和旧回放频率保持不变。

### 下一轮待办

| 主题 | 输入编号 | 核对内容 |
| --- | --- | --- |
| 弹射与乘员 | U754、U799、U906、U907、U910、U922 | 按[全机队弹射座椅核对](requirements/aircraft.md#全机队弹射座椅核对)逐型查证，区分已测、共用拟合和缺测。另核对飞行员制服和装具。 |
| 受损结构 | U885–U891、U894、U905、U919、U920 | 复查轮舱归属、单翼脱落后惯性、尾翼残余连接和悬空挂载。保留不同频率下的首处分歧。 |
| 地图与地点 | U895、U908–U911、U915 | 三明沙县目前只有上空参考点。核对交通远景与拖动闪烁，扩展双机等任务选点，复查旧仓山与其他城市地标。 |
| 外观与灯光 | U897、U899、U912、U913 | 检查上下防撞灯、远灯穿云、歼‑10A 鸭翼轴承和尾部。 |
| 智能体与控制台 | U917、U918 | 检查固定步数、取消和暂停状态下的实际取景与告警读数。 |
| 游戏回放 | U921 | 核对满加力时段与截图时刻的差异，按年代分别记录模拟表现。 |

### 交付与已知限制

Windows 包对应 main 上的 `80865644`，版本目录与此前各包独立。已逐项核对 5,648 份运行数据，独立启动走通驾驶席、暂停、子系统、摄影和返回。原生回归 33 项、起始状态 24 例、联机 15 项和 DSH 离线检查 371 项通过。碰撞回归保留 480 和 720 Hz 的原验证条件，540 Hz 补测三条轨迹。偏置 8 m 时的跨频率分歧仍在，详见版本说明。

导出后新增的 U920、U921 留待下轮。先将 U919 的部件图悬空与 U920 的挂载悬空分开复现，核对结构归属和回放帧。U921 的单帧没有展示此前的油门变化，需以模拟记录为准。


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
