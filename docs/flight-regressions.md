# 飞行与碰撞验收

本页记录 2026.12.28.1 开始保留的回归条件。时间、能量和质量为模拟量。不同机型不能直接套用另一架飞机的材料或载荷极限。

## 每次修改后怎样复查

先在干净的测试数据目录运行原问题和对照组，检查第一处偏离。再跑涉及的完整测试组。提交可玩的里程碑前，运行全部 CTest，核验实际导出的程序。留存输入、工具版本、日志和同角度渲染。个人录制文件仅用于本机排查。

| 改动 | 自动检查 | 实机观察 |
| --- | --- | --- |
| 双机相撞、分离、残片 | `encounters`、`breakup`、`contact_mechanics`、`motion` | 在原速、慢放、回放暂停三种状态观察首次接触，检查断面、飞离方向与虚线。 |
| 触地、入水 | `ground_sweep`、`breakup`、`encounters` | 分开记录翼尖、机身、挂架的接触顺序、接触后沿地面运动和回弹。平缓入水不得照搬高速陡降的结果。 |
| 机体载荷 | `physical_systems`、`static_load`、`wing_flex`、`wing_continuity` | 控制速度与总升力，调换左右侧滑方向、垂尾损伤侧和翼内油量。区分气动力、受力与连接余量。 |
| 客舱与弹射 | `physical_systems`、`escape_profiles`、`sound`、`native/tests/escape_keys.gd` | 检查低空、密封与失压客舱，核对面罩、座椅、弹射声和 Shift+F2。 |
| 模型、仪表与菜单 | [模型复验](model-verification.md)、`--guide-qa`、`--flight-view-qa`、`--library-qa` | 每架都看手册默认角度、正侧面、顶部、腹部、进气口、座舱和轮舱。上下两面都复核收轮行程。 |
| 输入、控制台和房间 | `interface`、`command_bus.gd`、`tests/test_console_mcp.py`、`tests/test_room.py`、`--tour-qa` | 实输参数，检查负值和小数、提示与补全、改键、关闭控制台后的播放状态和权限。 |

### 交会与变速

- 用 F-15C 分别与歼-12、F-5A、737-800 垂直交会。保持同一来向和几何偏置，比较 480 Hz 与历史 720 Hz。求解器在第一次扫掠命中后细分该接触对，重新查询尚存的材料。检查点包括前向速度保留、机头与母体分离时的相对速度、角速度和断面。保留未接触与外侧擦碰两个反例。
- 对无外力自由旋转的测试梁，在端部释放材料，核对一阶质量矩、线动量、动能和分离点速度连续。机体采用拟合的主惯量，材料格用包围盒近似。在残件很轻的情况下用剩余结构限制惯量退化。离轴复杂破碎的完整惯量积和连续断口仍有近似。
- 触地时，切向摩擦与法向反力共用接触点的有效质量。位置误差独立消除，不把穿透深度转成升空速度。实际事故只作顺序对照，例如 [NTSB 对联合航空 232 航班的调查](https://www.ntsb.gov/investigations/AccidentReports/Reports/AAR-90-06.pdf#page=11)。机型、质量和接触面不同，不能移用断裂速度。
- 改变模拟倍率时保持相同拖动量和显示时间，检查视角平滑增量。表现帧率取决于硬件。480 Hz 是模拟时间内的物理步数。控制台不冻结在线房间。

### 受力和材料

飞行动力学给出整机合力与力矩。翼段用实时迎角、气流、舵面和剩余面积求解。垂尾使用当地侧向速度，包含转动引起的速度。机身与平尾对整机剩余力和力矩作面积及力臂分配，不把这部分再加回刚体。自由残体从接触表面的空气反力计算。视图中白蓝箭头表示局部相对气流，移动速度按显示比例压缩，黄箭头为力。分区显示不具有 CFD 网格的空间精度。

材料页的整机百分比按质量汇总。主要升力面、操纵面、动力和机身的严重局部损伤单独影响判级。断裂音效从连接刚度、有效质量和受力估计弹性释放及阻尼振动，缺失这些记录的旧回放使用原事件声音。火花和火球取自瞬时事件，持续起火需要可燃物与热源。爆炸源、作用范围和显示尺度是游戏参数，没有实物效能标定。

客舱采用单区等温压力模型。开口连通外界，面罩释放后由局部加速度和软管长度约束。触发逻辑参考 [ATSB 客舱失压调查](https://www.atsb.gov.au/investigations/ao-2021-005)，用于了解气压传感与面罩下落的关系。未模拟乘客后续吸氧或具体机型的全部供氧设备。

## 七架机比对记录

先查已公开的战争雷霆型号页，再查 DCS，最后用实机、博物馆或制造商资料核对。下表注明资料对应关系。近型只用来理解共有构型。美术资产由本项目参数和程序生成。涂装、曲线和舱内构件仍为游戏拟合。

| 模型 | 战争雷霆 | DCS | 实机参考与复核项 |
| --- | --- | --- | --- |
| F-20 | [F-20A](https://wiki.warthunder.com/unit/f_20a) | 未确认同型 | [F-20 实机](https://www.jetphotos.com/photo/11577278)，翼根收轮包络和单发尾段 |
| MiG-29A | [9-12A](https://wiki.warthunder.com/unit/mig_29_9_12_germany) | [MiG-29A](https://www.digitalcombatsimulator.com/en/products/planes/fulcrum/) | [实机细节](https://www.arcair.com/awa01/101-200/awa144-MiG-29-Toth/00.shtm)，进气口、轮舱与折叠机构 |
| F-15C | [MSIP II](https://wiki.warthunder.com/unit/f_15c_msip2) | [F-15C](https://www.digitalcombatsimulator.com/en/products/planes/f-15c_flaming_cliffs/?PAGEN_1=2&hl=en-US) | [美国空军机型说明](https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104501/f-15-eagle/source/f-15-eagle/)和[实拍](https://www.kadena.af.mil/News/Photos/igphoto/2002140716/)，双轨、前后机身挂点、舱盖与减速板 |
| 歼-7G | [歼-7E](https://wiki.warthunder.com/unit/j_7e)，近型 | [米格-21bis](https://www.digitalcombatsimulator.com/en/products/planes/mig21bis/)，仅参考家族布局 | [中国军网机型对比](https://photo.81.cn/bqtk/2014-10/23/content_6192760_24.htm)与[歼-7GB 风挡介绍](https://mil.news.sina.com.cn/2005-06-23/0805299830.html?from=wap)，对照环形唇口、上置空速管、整体风挡、机背、双三角翼和腹鳍 |
| 737-800 | 未确认同型 | 未确认同型 | [波音 737NG 机场规划资料](https://www.boeing.com/content/dam/boeing/v2/airports/acaps/737NG_REV_C.pdf#page=34)、[B-1348 外观](https://commons.wikimedia.org/wiki/File%3A20240420_Boeing_737-8AL%28WL%29_of_Fuzhou_Airlines_%28B-1348%29_at_CGO_01.jpg)与[清华的涂装设计介绍](https://www.tsinghua.edu.cn/info/1176/27967.htm)，外形、客窗及尾翼。公开外形尺寸不能证明各载荷下的动态翼尖挠度 |
| F-5A | [F-5A](https://wiki.warthunder.com/unit/f-5a) | [F-5E](https://www.digitalcombatsimulator.com/en/products/planes/tiger/)，近型 | [F-5A 实机](https://commons.wikimedia.org/wiki/File%3ANorthrop_F-5A_Freedom_Fighter_%28Fighter%29_%2811361469655%29.jpg)，主支柱和轮舱上下界 |
| 歼-12 | 未确认同型 | 未确认同型 | [南京航空航天博物馆](https://njhkhtg.nuaa.edu.cn/2023/0805/c18250a316764/page.htm)，单发机身与翼下机构 |

## 挂架断裂声

`sound` 测试在固定机体的试验架上连续增加法向加速度。四种机型分别比较空架和两种惯性载荷。只跟踪指定挂架，检查支承机翼仍在、发声事件只读承力连接、真实释放的频率、能量与衰减均为正。较重载荷降低固有频率。歼-7G 的两组输出通过游戏混音器分别在舱内和舱外收听，并与单独的主动离架事件比较。运行 `acoustics_test . output` 在本地保存 48 kHz 双声道浮点流。

先前从已经失效的连接计算刚度，使某些过载事件退回备用音效。现在按约束解算器使用的柔度及承载上限计算断裂时的弹性能，连接在本轮连通性结算后退出估计。混音器用衰减模态叠加短时宽带激励，舱内近场传振与舱外传播分开处理。辐射效率、滤波和噪声为音响近似，无实测声压级标定。

## 2026.12.28.6 的补充检查

- 用 `native/tests/trial_position.gd` 检查输入中间状态、单一阶段、换机与两种拖动。原生接口测试对照弹丸数、截面中心、速度正交和密度变化。默认一枚仍从中心线开始。
- 跑道热机、增稳、键鼠、大油门，分别保留显式驻车和初始默认驻车。歼-10A 在相同试验中第八秒的俯仰分别约为 −2.31° 和 −0.13°。后一组在模拟第 11.8 秒离地。歼-7G 与经国号也能抬轮。仅为模拟样例。
- F-5A 高速俯冲撞地曾因前轮反力传错舱段而产生异常回弹。轮架改回由前机身支承后按原限制通过 360 和 480 Hz 接地扫描。米格-29 与 737 的残余截面对照仍包含正反向载荷和低载条件。
- 737 的平缓入水试验记录初始下沉、首次触水、短舱入水和二次拍击。轻触水后仍可能因向前速度、俯仰和随后的水阻损伤机体。切勿用初始下沉率直接替代首次触水读数。
- 局部载荷记录占用结构纹理中各节点位移的第四通道。第 34、35 行的第 20 列以后保存局部热源和新记录标志。旧记录无该标志，按原部件标量回放。热图是单个部件内的近似插值，尚未逐网格求解热传导。
