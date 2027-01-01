# 飞行控制台与本机 MCP

「智能体」和「控制台」共用一个全屏页面。点页顶左侧进入[飞行智能体](flight-agent.md)，点右侧进入控制台。键盘用反引号直达智能体，用 **Alt + 反引号** 直达控制台。不同页签的快捷键切换视图，再按当前页签的快捷键收起整页。也可以点右上角的关闭按钮。切换页签会保留两边的输入、光标、历史记录和阅读位置，不执行命令、不发送提问。

## 补全、历史和清屏

输入 `Set`，按 **↑ ↓** 在匹配项之间移动，按 **Page Up / Page Down** 翻页。高亮行和输入框里的灰字指向同一项。**Tab** 接受，**Shift + Tab** 反向补全。滚轮或右侧滑块只翻动候选列表，点选某一项后可接着输入。收起候选后，**↑ ↓** 翻历史，回到末尾恢复草稿。

![用向下键从 39 个匹配项中选择第 10 个](media/dec30/console-match.webp)

*图 1　输入 Set，越过首屏后，高亮与输入框里的建议仍指向同一条命令。*

按 **Enter** 或点「执行」提交。需要确认时核对请求与参数，再点「确认执行」。换页会保留请求，编辑输入或关闭整页取消确认。**Esc** 依次退出大图、待确认操作或补全列表，再关闭页面。

输入 `Clear`、`clear`、`cls`、`Clear-Host`，按 **Ctrl + L** 或点击「清屏」都可清空输出。命令历史仍可用。输出区有独立滚动条，停在最下方时会自动跟随。往上翻看旧回执时，新消息不会抢走阅读位置，可点「回到底部」。

## 看懂命令与执行结果

输入框和回显共用一套高亮。命令名跟随主题强调色，参数名用紫色，数值用橙色，带引号的文字用绿色，布尔值用粉色。输入 `Get-Help Set-FlightControl` 可以同时看到参数、取值范围和示例。可以选中示例，复制到输入框里修改。

按上下键时，当前行和行内建议立即更新，左侧色条随选择移动。Tab 接受的文字会短暂亮起。输入引号或 JSON 数组时，括号和引号闭合前不会向其中补入参数。打开系统的「减少动态效果」后，保留高亮、符号和提示，直接切换到最终状态。

输入行上方显示最近一次执行的状态和耗时。需要确认的操作会显示问号和「确认执行」。命令失败时保留原文，能定位到具体参数时会在输入行标出问题位置。试着在单机暂停时输入 `Get-Frame -Find fuel -Limit 0`，把标出的 0 改成 4 后重新提交。

## 查找、历史和复制

macOS 上可用 **⌘F** 查找输出、**⌘R** 搜索历史、**⌘L** 清屏。仍然支持 Ctrl 组合键。清屏会同时取消屏幕上待确认的操作。

**开发版**　用 **Ctrl+F** 或「查找」定位输出，Enter 和 Shift+Enter 前后移动。用 **Ctrl+R** 或「历史」按片段查找本次运行的命令。上下键切换，Enter 填入命令行，再按一次 Enter 才执行。Esc 返回原草稿，接受历史后可用 Ctrl+Z 撤销替换。命令报错会保留输入。清屏会取消待确认的请求，切换架次、目标、计划或物理步后也需重新核对。

输出保留最近一批记录，积累到 512 条时移除最早的 128 条。长结果的显示上限是 65,536 字符，顶部的复制按钮可以取出最近一次命令的完整文字 JSON。清屏一并清除该副本。图片仍从原来的回执查看。

## 查询同一帧的字段

不确定名称时，用 `-Find` 在当前帧里搜索字段路径。匹配忽略大小写，只查名称，不搜字段里的内容。结果与 `-Fields` 使用相同的来源、单位和可见性检查。智能体可通过 `get_frame_fields` 的 `find`、`limit`、`offset` 查询相同读数。

```text
Get-Frame -Find fuel
Get-Frame -Find loadG -Limit 10
Get-Frame -Find loadG -Limit 10 -Offset 10
```

每页默认显示 24 项，可设 1 至 64 项。下一页采用上次返回的 `next_offset`，空值表示已结束。联机时请核对每页的物理步，房间可能继续推进。回放可以加 `-Tick` 固定到已记录且不晚于光标的帧。搜索和精确字段列表分开使用。

例如在 F‑20 单机暂停时，可先用 `Get-Frame -Find controlPath` 查看增稳是否可切换，再用 `Set-Augmentation off` 和 `Set-Augmentation on` 核对开关。实际读数见回执的 `state_after.control_path` 与 `Get-FlightTelemetry` 返回的 `systems.control_path`。其中 `augmentation` 是开关状态，`force` 为杆力（N）。保持暂停时切换不会推进物理步。实际舵面响应须在推进后另测。旧记录没有操纵系统数据时保留空值。

`Get-Frame` 列出当前记录里的分组和字段。用 `-Fields` 一次读取多项，编号前用 #，数组下标从零开始。

```text
Get-Frame -Fields ["state.tas","state.altitude","state.engines.0","objects"]
Get-Frame -Fields ["objects#2.loadG","objects#2.trackState"]
Get-Frame -Tick 150 -Fields ["own.nz","state.fuel"]
```

返回值包含来源、物理步与步率。数组或分组过大时先返回子项名称、数量和可用的编号。读数 0、原记录空值、字段缺失与对象不可见分别显示。回放只允许当前及更早的确切记录，不会移动光标。

## 查看截图

输入 `Get-Screenshot -Label hangar` 抓取一次游戏画面。结果里点击缩略图或「查看大图」读取同一份本机附件，按 **Esc** 返回。连续截图各自跟随对应命令。此命令可离线使用，图片不作为提问发送给模型。切换场景、进入联机大厅或打开连接设置时会拒绝拍摄或丢弃失效的结果。

![两次独立截图的缩略图与尺寸](media/dec30/console-results.webp)

*图 2　两次截取分别保留预览、尺寸和回执。*

从单机飞行直接进入控制台，页面打开期间仿真停在当前物理步，返回后继续。原本已经暂停的架次保持暂停。回放冻结在当前帧，直接从控制台返回时保留进入前的播放状态。联机房间由主机继续推进。智能体查看截图时整个页面都会隐藏，控制台内容和页签不会出现在所取画面里。

```text
Get-Command
Get-Command 配平
Get-Help Set-FlightPlan
Get-SimRate
Set-SimRate 0.25
Set-PitchTrim -Value -0.12
Set-LandingLights on
Get-Aircraft -Aircraft F-15C
Get-Runway -Query 厦门
Find-Manual -Query "副翼"
Set-FlightPlan -Runway ZSAM -Hour 16.5 -Weather 晴空
Get-FlightTelemetry -IncludePeers true
Get-DamageReport -OnlyDamaged -EventLimit 6
Set-CameraView -Camera 2
```

语法采用动词和对象名，每次只接受一条模拟器命令。参数和命令名不区分大小写。可以输入带引号的文字、负数、布尔值与 JSON 数据。命令只调用本项目注册的操作，无法执行系统脚本、文件路径、管道或任意程序。内置 DSH 也通过这套命令接口工作。可继续配置模型服务与多模态输入。

所有座舱指令都有可查找的简写。比如 `Set-Gear 1` 和 `Invoke-Aircraft -Key gear -Value 1` 经过相同的检查、确认和执行流程。通过 `Get-Command` 按名称或中文说明过滤，通过 `Get-Help` 查看单条命令允许的数值。飞行计划的 `-Stations` 参数使用数组，F-15C 为 8 项，读取旧 6 项时保留前六项并让新增两项空载。

## 连接本机客户端

1. 在「设置 → LLM 与智能体」把「本机 MCP 访问」设为「仅查询」或「查询与控制」。初始状态关闭。打开后，本机当前用户权限下的程序可经游戏会话访问相应数据。
2. 在控制台点击「复制 MCP 配置」，得到适用于当前安装目录的客户端配置。桌面适配器为 `pac_mcp.exe` 或 `pac_mcp`，使用标准输入输出。配置只包含程序与会话文件路径。更换游戏目录后重新复制。
3. 在客户端调用 `pac_execute`，参数 `{"input":"Get-Command"}` 可查看命令。调用 `pac_complete` 并传入 `{"input":"Set-FlightPlan -"}` 可查看可用参数。操作结果通过文本和结构化字段返回。遇到中断先查询实际状态，再决定是否重试。

适配器实现 [MCP stdio](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports) 与[工具调用](https://modelcontextprotocol.io/specification/2025-11-25/server/tools)，并支持 [2026-07-28 的发现与逐请求版本标记](https://modelcontextprotocol.io/specification/2026-07-28/basic/lifecycle)。客户端和适配器之间使用标准输入输出，游戏进程只监听回环地址，按会话重新生成访问令牌。关闭后停止监听。请勿分享会话文件。

外部调用不开放截图、系统命令或模型密钥。查询模式禁止状态变更，回放期间也只允许查询。需要玩家确认的命令不会通过外部调用直接生效，可在游戏控制台核对并执行。单个模拟器配置文件同时开启多个游戏实例时，最后启用 MCP 的实例提供连接。

## 本地验证

使用[隔离测试设置](flight-agent.md#离线回归)，在装有当前原生扩展的工程运行下列命令。第一条核对分色、对比度、错误定位和减少动效。第二条用真实暂停帧核对动画中间位置、读数和时钟。追加 `-- --light` 检查浅色主题，`-- --frames` 在本机保存逐帧画面。

```sh
godot --headless --path native -s res://tests/console_motion.gd
godot --path native --resolution 1280x720 --fixed-fps 60 -s res://tests/console_motion.gd
```

构建 `pac_mcp` 后，运行 `python tests/test_console_mcp.py <Godot控制台程序> native <pac_mcp路径>`。测试只启动临时本机游戏命令服务，覆盖只读、控制、无效令牌、错误参数以及两代协议路径。另用 `python tools/test_dsh_agent.py` 运行模拟模型服务的多模态回归。
