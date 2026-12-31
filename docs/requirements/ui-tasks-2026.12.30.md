# 交付后补充需求与 UI 派工单

[需求原表](inputs.md#12-月-30-日交付后补充)　·　[全部状态](audit-inputs.csv)　·　[已交付版核对](audit-2026.12.30.md)

**给接手 Agent**　从第一组勾选一项做完并回传验证结果。先做 01、02、03、04，随后处理共用页面。涉及 `native/home.gd` 的任务建议串行，避免互相覆盖。图号沿用本次九张截图的顺序，图 10 是随后补充的制造商 Logo。表内有可独立理解的界面描述。

## 第一组　可直接分派

| 选择 | 编号与位置 | 修改范围与代码入口 | 做完怎样检查 |
| --- | --- | --- | --- |
| [x] 01 | U991、U1091　手册 → 发动机 → 试听 | `native/equipment_manual.gd` 的 `_more_audio`、`_play_audio` 和恢复按钮逻辑。试听、停止两态共用一套图标和文字间距，宽度按实际译文测量。窄时只留居中图标和完整提示。 | 试听 → 停止 → 再试听 → 切词条。喇叭、暂停图标均不压字，工况说明不盖住按钮，离开无残音。独立调参另见 09。 |
| [x] 02 | U1127　智能体 → 附件卡 | `native/agent_panel.gd` 的 `_build_attachment_strip` 和 `_compact_btn_pad`。主线已改用关闭图标和窄内边距，先复验，仍看不清再修改。 | 放两张本地测试图，检查常态、悬浮、按下、禁用及深浅主题。× 可见，移除一张后另一张和输入草稿还在。不要发送消息。 |
| [x] 03 | U1142　图 1，Wiki 机型页 | `native/aircraft_guide.gd`、`native/wiki_model.gd`。仅 Wiki 四个快捷项改成 **标准、透明结构、白模、几何面**，按当前模式 ID 对应 `0,5,1,2`。按钮、提示、选中与恢复用同一映射。 | 逐个切换看实际模型，进关联词条再返回。开始页原四项和飞行中 / 键菜单保持原有行为。 |
| [x] 04 | U1144　图 3，配置 → 挂载与燃油 | `native/home.gd::_configure`、`native/liveries.gd::choices`。左边机型、右边涂装。取消单涂装时隐藏下拉框的分支，保留 `AirframeLivery` 和按机型保存的选择。 | 单涂装也能点开且只有一项。用多涂装机切换、换机再返回、读模板，核对实际涂装。保留 AI 驾驶限制。 |
| [x] 05 | U1147　图 6，开始页左上摘要 | `native/home.gd` 中 `FlightCover` 旁的地点摘要，核对 `native/main.gd::_station_view`。显示当前计划起点的纬度、经度与方向，保留机场、跑道、天气和时间。 | 切机场、跑道、地图选点，再取消一次选点。对照航图读数，不能显示上一个点或观察相机的位置。 |
| [x] 06 | U1152　图 10，左上厂商标识 | `native/module_card.gd` 的 `NAMES.maker(choice)`、`native/designations.gd`。用制造商 Logo 替换厂商名前的短线，按飞机制造商匹配，保持比例。缺少可用素材时保留厂商名并列出缺图项。 | 波音机型、另一制造商、无图机型连续切换，不串图、不挤压工具栏。核对深浅背景。仅接入来源与使用权限明确的素材。 |
| [x] 07 | U1148　图 7，组件 → 查看视角下方 | `native/home.gd::_hangar` 与 `_inspection`。把四项下拉改成单行七个图标，覆盖标准、白模、几何面、热分布、气动载荷、透明结构、材料应力。保留上方外观、座舱、仪表与视角控制。 | 逐个点按，检查图标提示、选中态、键盘焦点和渲染结果。窄屏仍为单行，不盖住返回按钮。 |
| [ ] 08 | U977　共用布局回归 | 对上述页面检查长译文、图标留白、点击区域、焦点、缩放和返回状态，复用 `native/carbon.gd` 与现有翻译表。 | 建议 1280 × 720、常用桌面宽度和高 DPI 各测一次，至少覆盖中文、英文和一种长译文。每项附改前、改后同尺寸截图。 |

**特别注意**　`native/rig.gd` 的 `STATIC_MODES` 目前被 Wiki、开始页和组件共同使用。03 与 07 要分开定义允许的模式。07 还要核对 `_inspection` 里的四项限制。不能只替换标签，或全局更改数组导致其他页面错位。

## 第二组　界面可拆，功能需要配合

| 选择 | 对应需求 | 可以单做的界面 | 完整验收还需要 |
| --- | --- | --- | --- |
| [ ] 09 | U1091　独立发动机试听 | 独立弹窗，转速、进气等因子可拖动，有当前值、重置、播放、停止和关闭。 | 对接真实试听音源，单独改变每个因子验证声音变化。01 修好不等于本项完成。U1092 的 D‑30KU‑154‑II 模型仍另列。 |
| [x] 10 | U1143　图 2，当地时间 | 复查 `native/home.gd::_local_time` 的输入框、滑块与摘要同步。 | `native/main.gd::_local_clock` 已有取时逻辑。检查手动环境启动也默认取所选地点当前时间，跨日正确，保留用户改时、指定开场和回放。不能写死图中时间。 |
| [x] 11 | U1145　图 4，停机位 | 给停机位接入太阳角度入口，沿用已有天空光照控件与当前值显示。 | `native/bay.gd::set_sky_hour` 现有限制背景的判断。核对早中晚同机位照明、太阳方位和阴影，机库灯光不受影响。 |
| [x] 12 | U1149　图 8，组件分类 | 在组件入口切换机型和地图，各自列出已加载项、数量、选中项和空状态。 | 地图清单取自实际数据。区分可用地图与普通地点，切页还原原选择，地图不显示驾驶或舱内操作。先核实数据来源，不填假列表。 |

## 专项保留

- **U1146 · 图 5（挂载构成已被 U1153 替代）**　原要求 F‑15C 标准制空以 AIM‑120 为主、保留两枚 AIM‑7。后续更正（U1153）改为 **AIM‑120 ×6 + AIM‑9 ×2**，并要求列出 AIM‑120 具体型号而非统称。现按 U1153 执行：AIM‑9 用已有具体型号 **AIM‑9M**（编码 3），AIM‑120 标为 **AIM‑120A 参照展品**（编码 16 不变），并公开模型拟合差异。
- **U1150 · 图 9**　联机强制绑定和验证 2FA。由联机负责人处理客户端与服务端。覆盖首次绑定、已绑定验证、失败、取消及重连。只做弹窗不能关闭此项。
- **旧项**　U1093 义序的影像、类别和时间需要先核实资料，U1095 米卡分型需要独立数据。可先查页面呈现问题，不能用改名代替数据补齐。

## 每项交接格式

复制一行给执行者即可。回填需求编号、改动文件、复现路径、实测尺寸和语言、截图、通过项与剩余问题。入口可参考 `native/tests/home_display.gd`、`native/tests/workflow.gd` 的 `--livery-plan-qa` 和 `native/tests/agent_paste.gd`。既有测试没有覆盖的新交互要单独演示。未核验的任务保持未勾选。

## 本轮执行回填（主线开发，未打包发布）

以下勾选均为开发主线验收结果，**尚未进入已发试玩包**。测试使用隔离 `APPDATA` 与 `--offline`，未改动用户个人配置。多涂装截图所需 `.livery-*.res` 在本机经 `node tools/bake.mjs` → `tools/skin.py` → `res://bake.gd` 生成到本地被忽略目录后实测；`carried_stores.gd` 所需本地缺失机体与 store 模型同样仅本地补烘。

- **01（U991 试听重叠，U1091 部分）**：改动 `native/equipment_manual.gd`（先设文本再 `C.skin` 以使用非 Icon 样式，两态译文实测同宽与同 `h_separation`，窄宽回退居中纯图标并把完整动作与工况放进提示；工况标签省略号截断且不碰按钮），新增 `native/tests/engine_audition_ui.gd`。命令：`godot --headless --path native --audio-driver Dummy -s res://tests/engine_audition_ui.gd`（隔离 `APPDATA`，下同）。尺寸与语言：1600×900、1280×720、1024×720 及 480/420/360 窄页宽，`zh_CN`、`zh_TW`、`en`、`fr`、`ru`；播放→停止→再播放→阅读视图/切词条/离开树均无残音，图标与文字矩形不重叠。退出码 0、Errors 0（渲染模式亦 0 错并保存宽屏、窄宽、英/法截图，存于本机 `local/ui-work/audio/`）。`--equipment-qa` 亦通过（18 外形、0 错误）。**剩余**：独立试听调参弹窗和转速/进气对声源的调节属于 09 / U1091，未完成，故 CSV 中 U1091 保持 `进行中`。
- **02（U1127）**：仅复验，主线 `fa492861` 已满足要求，未改 `native/agent_panel.gd`。新增 `native/tests/attachment_strip_ui.gd`（离线假会话与本地生成 PNG，禁止发送）。离线 726 项与渲染模式 1062 项全部 0 错，`agent_paste.gd` 通过。实测 `content_scale_factor` 1.0/1.5/2.0（按钮 29×26 逻辑像素，屏幕 29×26 / 43.5×39 / 58×52 px）；深浅主题常态/悬浮/按下/禁用最小对比度 4.31（渲染像素）与 4.44（主题），× 图标居中清晰；真实鼠标点击移除一张后另一张和输入草稿保留，发送计数为 0。截图在本机 `local/ui-work/attachment/`。**限制**：缩放用窗口 `content_scale_factor` 模拟，未改物理显示器系统 DPI；发送过程中产品本身不禁用移除按钮（禁用态直接设置检查）。
- **03、07（U1142、U1148）与 04（U1144）和 05（U1147）**：改动 `native/rig.gd`（新增 `WIKI_MODES=[0,5,1,2]`、`HANGAR_MODES` 与按模式 ID 的 `MODE_ICONS`，`STATIC_MODES` 不变）、`native/aircraft_guide.gd`、`native/wiki_model.gd`、`native/home.gd`、`native/main.gd`（起点坐标写入 `home.origin_point`）、`native/field_loading.gd`（加载提示移到 y=192 避免遮挡摘要），并在 `native/tests/workflow.gd` 新增 `--ui-batch-qa`、修正 `--livery-plan-qa` 仍把 B737‑800 当可驾驶机的过时假设（改用可驾驶且有两套涂装的 MiG‑29A）。
  - 命令：`godot --path native --resolution <宽x高> --audio-driver Dummy -- --qa --offline --ui-batch-qa`；另跑 `--guide-qa`、`--livery-plan-qa` 与 `livery_check.gd -- B737-800 MiG-29A`。
  - 尺寸与语言：`--ui-batch-qa` 在 1280×720、1600×1000、1920×1080 全部 exit 0，覆盖 `zh_CN`、`en` 和俄语长译文；另对组件七图标在 1120×700 页面尺寸验证单行不重叠。开始页地图选点、切跑道/跑道方向、取消选点与 `preview_point`、底部航图读数一致；中英文、俄语及配置页“机型/涂装”标签按实际字宽排布，零重叠（实测中/俄标签行矩形无交集）。`--guide-qa` 13 型通过，`--livery-plan-qa` 通过，`livery_check.gd` 2090 项材质替换/恢复检查通过。
  - 截图：`build/qa-native/u-batch-*.png`（及 `mig-*.png`），本机归档副本在 `local/ui-work/evidence/<尺寸>/`。
  - **剩余与已知边界**：
    - U977（08）保持未勾选：本轮只覆盖上述页面在三种分辨率、中英俄及 `content_scale_factor` 模拟缩放下的回归，未做全页面九语、真实系统高 DPI 与全量改前改后同尺寸截图配对。已记录未修的 420px 超窄 Wiki 页眉旧控件互相重叠（面包屑与返回键、`观察角度` 与 100% 缩放值），与试听按钮无关。
    - 键盘焦点：各按钮保留 `FOCUS_ALL` 默认焦点，未做逐键 Tab 导航截图。
- **U1146 及后续更正 U1153（F‑15C 标准制空预设与 AIM‑120 型号标识，不属原八行勾选）**：U1146 原“保留两枚 AIM‑7”已被 U1153 替代（`audit-inputs.csv` 中 U1146 标为 `已替代`），此前提交 `fe2e9ccd` 的 AIM‑7 方案未发布即被取代。最终按 U1153 实现：
  - `src/stores.cpp` 非靶场 `loadout==0` 预设为 `[16,16,3,3,16,16,16,16]`：翼外轨 03/04（k=2,3）挂具体型号 **AIM‑9M**（编码 3），其余翼内轨与四个机身挂位挂 6 枚编码 16 展品，外挂总质量 **1120.0 kg**（左右各 560.0 kg）。`STORES[16]` 显示改为 `"AIM-120A"`，`store_title(16)` 为 `AIM-120A AMRAAM`；持久化枚举 `Weapon::aim120` 与编码 16 不变，旧存档/回放兼容。近距制空、对地挂载、无外挂、靶场预设和自定义 `m.fit` 模板不变。
  - **AIM‑120 模型型号核查结论**：手册主图 `store-16.jpg` 为 **AIM‑120A** 馆藏照（相关配图 `amraam-b` 为 AIM‑120B），模型弹翼为 A/B 类未截尖布局而非 AIM‑120C 截尖翼（[Designation-Systems](https://www.designation-systems.net/dusrm/m-120.html) 给 A/B：长 3.66 m、弹径 0.178 m、翼展 0.533 m、尾展 0.635 m、质量约 157 kg；C‑5 翼展/尾展 0.447 m）。但 `tools/modeler/stores.ts` 中 `id===16` 与 PL‑12/TC‑2/MICA 共用训练展品骨架，官方烘焙包络全长 **3.493 m**、弹径 0.18 m、中弹翼对角跨距 0.564 m、尾翼对角跨距 0.533 m（45° 十字斜置轴向包络宽 0.399 m），挂点弹鼻距 `nose_extent[16]=1.755 m` 与该模型弹鼻位置一致。158 kg 是共用训练质量拟合值，战斗部总质量待核，发射后使用共用 `radio_store` 抽象弹参数并依赖本机雷达锁定，并非实物主动雷达末制导。已在 `store_manual.gd`、`equipment_stories.gd`、`src/stores.cpp` payload 来源注、`docs/external-stores.md`、`docs/simulation/stores.md` 统一写明型号参照与这些差异。
  - 测试断言同步更新：`tests/carried_stores.cpp`、`tests/test_interface.py`、`workflow.gd --ui-batch-qa`（含挂点下拉具体型号文字与手册页标题/参照尺寸检查）。修改后已跑过 CTest **39/39 通过**、`carried_stores.gd` 705 项 0 失败、`--equipment-qa` 0 错误、`designations.gd` 通过、`--ui-batch-qa` 通过（截图 `build/qa-native/u-batch-eagle-standard.png`、`u-batch-amraam-manual*.png` 均为正式模型重烘后画面）。历史遗留的 `native/tests/wiki_review.gd`（引用已删 `HistoryTab`）与 `trial_selector.gd`（夹具缺 `scenario` 键在 `start_profile.gd:72` 报错）未改动。

## 12 月 31 日回填（macOS，未打包）

在 M6 Mac 上用隔离的 `HOME` 和 `--offline` 实跑，机器上没有使用 Windows 复测。

- **06（U1152）、10（U1143）、11（U1145）、12（U1149）** 完成主线开发。新增 `native/tests/plan_pages.gd`，四条路线可分开运行：`--plan-clock-qa`、`--stand-light-qa`、`--component-maps-qa`、`--maker-marks-qa`。命令为 `godot --path native --resolution 1600x900 --audio-driver Dummy -- --qa --offline <路线>`。
- 看截图时发现并修正了断言没有覆盖的四处：停机位近处雾过浓、露天地面夜间自发光、点选机场后航图没有放大、标志贴图提前释放而画成黑块。后两项已补进检查。
- 回归 `--ui-batch-qa`、`--offshore-qa`、`--livery-plan-qa`、`--guide-qa` 通过。
- **未覆盖**：Windows 与 Android、标志在深色外观下的对比、飞行信息条的日本时间显示。二十家制造商仍无可用标志。
