# 接手 PhysicalAirCombat

**项目核心是构建一个遵循物理规律的世界。** 发动机怎样运转、机动时能否供油、机体从哪里断裂，都应该从部件的材料、位置、连接和能量交换中自然产生。用实际状态驱动操纵反馈、仪表、图像、声音和回放。 接手先读[物理设计](physical-world.md)。

本项目的目标是基于物理的飞行战斗模拟器。原生程序名仍是 AirCombat。当前试玩基线是 [2026.12.27.0](2026.12.27.0.md)。从新对话开始时，先查 `git status -sb`、`git log -5 --oneline`、`git tag -n` 和 `VERSION`。开发分支的最新功能和已交付的包分开核对。

## 如何还原用户意图

- [逐条对照](requirements/inputs.md) 为项目内容的顺序索引。每条有 U 编号，包括只有图的消息、两次更正和反复出现的缺陷。按照后续确认更新当前实现，保留旧要求和修改原因。
- 本机 `local/handoff/comparison.md` 包含原始正文和对应意图、验收及图片链接。另有 `original.md`、`user-messages.jsonl`、`images.json` 和 `images/`。这些内容均为私有材料。公开克隆中只有经整理的项目需求。
- [完整机队](requirements/aircraft.md) 每机一行。[近期版本及地图](development-log.md) 是排期子集。F-5A 已在 U222 指定的提前批次交付。首轮仍需歼-7G、737-800 和宁德、莆田。安-22 与 C-130 已加入后续，批次和日期待定。
- 物理和组件细节优先于单纯增加数量。重点见 U058、U088、U089、U113–115、U127、U134、U144、U165、U183–189。用户要求每阶段本地 Dump、完成后整包试玩、少发碎版本，再按反馈调整。

## 当前开发分支

优先阅读[物理世界设计](physical-world.md)、[界面与设置清单](ui-checklist.md)和 U190 以后的反馈。外模新增 F-5A，已接入材料局部破裂、供油、机组逃生、按步回放与自动 Dump。游戏近似和待验证项见版本说明。重建时重新生成三维机身、挂载与座舱。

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

新克隆从 [README](../README.md) 构建。本机可复用 `local/toolchains/godot` 中的 Godot 控制台程序、`local/toolchains/godot-cpp`、`local/py/Scripts/python.exe` 与 `build-sim`。发布包在 `out/<版本>/AirCombat.exe`。这些目录均忽略。改 C++ 后先编译，再复制最新扩展至 `native/bin/aircombat.dll`，运行原生测试前核对文件散列。不要把其它目录的 CMake 缓存复制过来。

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
