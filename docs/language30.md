# 语言、地名与手册

进入「设置 → 语言与命名」。界面可跟随系统，也可以选择简体中文、繁体中文、英语、法语、德语、日语、韩语、俄语或西班牙语。系统地区不在支持范围内时使用英语。机型、厂商和代号是否保留原文单独设置。切换显示语言不改变飞机、任务存档、联机编号和回放中的原始标识。

| 英语飞行计划 | 韩语小窗口 |
| --- | --- |
| ![飞行计划](media/dec30/ui-en-start.webp) | ![韩语界面](media/dec30/m-ui-ko-start.webp) |

## 地名

「显示地区本地语言名称」默认关闭。简体中文界面会显示台北市和桃园市。开启后，航图可显示当地惯用写法。地名优先读取对应位置的译名，缺少该语种时回退到英文或原名。机场代码始终保留，旧地名、原文与代号也能用于查找。

![首次打开设置即可预览地名](media/dec30/m-ui-de-language.webp)

## 手册与飞行

| 机型手册 | 机场资料 |
| --- | --- |
| ![英文机型手册](media/dec30/ui-en-handbook.webp) | ![泉州晋江机场](media/dec30/ui-en-airport.webp) |
| **飞行仪表** | **回放** |
| ![飞行中英文仪表](media/dec30/ui-en-flight.webp) | ![德文回放工具栏](media/dec30/ui-de-playback.webp) |

飞机、发动机和主要挂载沿革提供简体、繁体与英文正文。46 处有场景的机场另有[英文资料](../data/airfield-guide/places-en.json)。其他语言下，这些长篇使用英文。部分细分系统、技术说明、历史场址和工具报错仍可能显示中文或原文。使用许可、作者名、型号、命令和参数按来源保留。目录搜索支持原始型号和已有别名。

控制台提示与候选摘要会随语言切换。输入的命令、返回的数据和参数名保持原样。

![向下越过第六个候选，选中第九条](media/dec30/ui-de-console-more.webp)

## 验证方法

- `--offline --qa --names-qa` 覆盖跟随系统、九种语言、机型别名、原文开关与地名预览。图层地名另由 [chart_tiers.gd](../native/tests/chart_tiers.gd) 检查。
- `--offline --qa --ui-language-qa --ui-language=en` 检查首页、配置、任务库、多机任务、试验、联机、组件、飞行手册、机场和各设置页等 20 处视图。开发验证分别以九种语言运行，共 180 页。小窗口采用 1300 × 740。脚本筛查控件文案并保留实际画面，不能代替对长篇历史、实时警告和自绘仪表的逐条校对。
- `--offline --qa --flight-language-qa --ui-language=de` 进入飞行、切换视角、键盘浏览长候选、打开航图与回放。再次启动并附加 `--load-locale` 验证隔离配置文件中的语言选择。
- UI 词表在 [ui_catalog.gd](../native/ui_catalog.gd)，图鉴正文另存于 [handbook_model.gd](../native/handbook_model.gd)、[wiki_history.gd](../native/wiki_history.gd) 和 [equipment_stories.gd](../native/equipment_stories.gd)。地名使用独立位置索引。新增繁简字形后在 Windows 运行 `tools/chart_scripts.py`。

GitHub 文档多语言是[独立后续计划](requirements/map-plan.md)，仓库默认入口为中文。
