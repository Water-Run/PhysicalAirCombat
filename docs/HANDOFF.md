# 接手 PhysicalAirCombat

**项目核心是构建一个遵循物理规律的世界。** 发动机怎样运转、机动时能否供油、机体从哪里断裂，都应该从部件的材料、位置、连接和能量交换中自然产生。用实际状态驱动操纵反馈、仪表、图像、声音和回放。 接手先读[物理设计](physical-world.md)。

本项目的目标是基于物理的飞行战斗模拟器。已交付包为 AirCombat，当前开发分支已改名 PhysicalAirCombat。当前试玩基线是 [2026.12.27.0](2026.12.27.0.md)。从新对话开始时，先查 `git status -sb`、`git log -5 --oneline`、`git tag -n` 和 `VERSION`。开发分支的最新功能和已交付的包分开核对。

## 如何还原用户意图

- [逐条对照](requirements/inputs.md) 为项目内容的顺序索引。每条有 U 编号，包括只有图的消息、两次更正和反复出现的缺陷。按照后续确认更新当前实现，保留旧要求和修改原因。
- 本机 `local/handoff/comparison.md` 包含原始正文和对应意图、验收及图片链接。另有 `original.md`、`user-messages.jsonl`、`images.json` 和 `images/`。这些内容均为私有材料。公开克隆中只有经整理的项目需求。
- [完整机队](requirements/aircraft.md) 每机一行。[近期版本及地图](development-log.md) 是排期子集。F-5A 已在 U222 指定的提前批次交付。首轮仍需歼-7G、737-800 和宁德、莆田。安-22 与 C-130 已加入后续，批次和日期待定。
- 物理和组件细节优先于单纯增加数量。重点见 U058、U088、U089、U113–115、U127、U134、U144、U165、U183–189。用户要求每阶段本地 Dump、完成后整包试玩、少发碎版本，再按反馈调整。

## 先确认版本与接手位置

最近交付为标记 `2026.12.27.0` 的提交 `1b071f1`，本地包在 `out/2026.12.27.0/AirCombat.exe`。不要覆盖它。开发代码在 `main`，代码阶段为 `f0248fd`、`ae473d7`、`e73a04e`。版本文件仍指最近交付包，只在完成下一次整包时更新。桌面端启动新用户目录会按缺项复制 display.ini、controls.cfg、loadouts.cfg 和 sorties.ini。保留原目录中的录像与截图，避免误判为丢失。下次完整导出检查改名后的资源包、图标、启动器、旧配置和各平台路径。

本轮 U001–U268 逐项登记，含附图与更正。本地索引 `local/handoff/comparison.md`，原始正文 `original.md`，源记录 `user-messages.jsonl` 和图片清单 `images.json`。另读 `local/handoff/dumps.md`，里面按架次关联 19 份实际回放和摘要，共 158400 帧。已验证读取全部帧，尚未人工逐帧确认每种异常。私人目录不随仓库克隆。历史会话的额度与时间条件已经结束。

## 下一轮优先顺序

1. 阅读 U233–U268，尤其是 U250–254、U263–267 的原图和[建模验收](model-verification.md)。按本机案例先查锚点大偏移、孤立格参与插值、平尾和吊挂件。材料断口仍可能同时触发整段分离。补齐碎片质量、形变、燃油和系统断路闭环。检查受损气动在真实飞行积分中的变化，保留未伤对照。
2. 用入水前快照复核高速接水，分开记录法向与切向冲量、旋转、进水、浮力、进气和残余结构。用户明确不要成功状态机。损伤的 72.18% 断尾例要保留功能失控和活人 F1 回归。
3. 模型完成重烘焙后按新流程复核，优先喷口、机轮附属机构、头盔、进气口、舵根和破损遮挡。已有交叉候选不等于已证实穿模。新建外形不得只做一组低负载截图。
4. 对照[界面清单](ui-checklist.md)继续逐项搜索和标记解释，保持设置与手册共用目录。新回放含进水和载荷字段。旧记录和历史格式保持只读，注意大文件和长时间录制开销。
5. 继续[机型交付顺序](development-log.md)。下一完整增量为歼-7G 玩家机、737-800 AI 外模、宁德和莆田及近岸岛屿。三明和台湾地区机场需求另列。保留原定后续各批次及机队总表。交付前按新名称重新导出并跑一次独立包，不将当前源码冒充试玩。

## 当前验证证据

Windows 开发分支 CTest 17/17、TypeScript 检查、三机重烘焙、动作检查、离线原生 `--qa` 已跑通。启动程序使用隔离配置。地面、极端载荷、所有动件互相之间还没有全覆盖。新增机体、地图、挂载目录已在客户端打开，挂载内构是功能示意。没有新 Windows 发行包，未在 Linux、macOS 和 Android 上复验。另见[最近物理变化](physical-world.md)和[各项计划](development-log.md)。

## 从哪里看代码

| 内容 | 入口 |
| --- | --- |
| 飞行与组件 | `src/world.cpp` 统筹 120 Hz，`src/flight.cpp` 组织单机迭代，`src/dynamics.cpp` 对接 FlightGear，`src/systems.cpp` 管启动及控制 |
| 结构与碰撞 | `src/structure.cpp`、`sections.cpp`、`motion.cpp`、`contact.cpp`、`scenery.cpp`、`breakup.cpp`、`hydrodynamics.cpp` |
| 数据与声场 | `src/interface.cpp`、`platform/godot/bridge.cpp`、`src/acoustics.cpp`、`src/instruments.cpp` |
| 飞机外形 | `tools/modeler/`、`data/planforms.json`、`tools/aircraft.py`、`tools/fleet.py`、`tools/skin.py`、`native/bake.gd` |
| 原生界面 | `native/main.gd`、`home.gd`、`bay.gd`、`overlay.gd`、`pause_sheet.gd`、`inspection.gd`、`observer.gd` |
| 画面和地景 | `native/flight_scene.gd`、`rig.gd`、`atmosphere.gd`、`shaders/`、`tools/municipal.py` 和 `tools/filter_estates.py` |

## 验证

新克隆从 [README](../README.md) 构建。本机可复用 `local/toolchains/godot` 中的 Godot 控制台程序、`local/toolchains/godot-cpp`、`local/py/Scripts/python.exe` 与 `build-sim`。最近的试玩包在 `out/2026.12.27.0/AirCombat.exe`，下一版主程序前缀改为 PhysicalAirCombat。这些目录均忽略。改 C++ 后先编译，再复制最新扩展至 `native/bin/aircombat.dll`，运行原生测试前核对文件散列。不要把其它目录的 CMake 缓存复制过来。

```powershell
cmake --build build-sim --parallel 4
ctest --test-dir build-sim --output-on-failure -j 3
local/py/Scripts/python.exe -B tests/test_room.py
local/py/Scripts/python.exe -B tests/test_settlements.py
npm run check
```

需要重新生成资产时，按 README 执行模型生成、环境遮蔽与原生场景编译。模拟流程用 `godot --path native -- --qa`。开发验证隔离应用数据。检查退出码、完整输出中的报错和截图。编辑器自动化脚本在 `native/tests`，其中 `workflow.gd` 也是导出包内的显式 QA 入口。

## 当前进度

2026.12.27.0 的交付范围、验证和限制见[版本记录](2026.12.27.0.md)。后续修复在单独开发提交中记录。新增消息必须同时看原始附件和文字，尤其是选择框答复与后续更正。
