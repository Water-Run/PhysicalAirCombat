[项目首页](../../README.md)　/　[试验中的来弹](../simulation/stores.md)　/　[上次核对](stores-2026.12.31.md)

# 武备专项与复验

开发分支另有[压力接触与机炮整流罩复验](armament-contact.md)，记录八组跨平台对照、65 型机体的单元换序检查和三型炮口的同机位复拍。

本次恢复 U1230 暂缓的武备工作，按军械分工跟进 U1240、U1249、U1252、U1255、U1256、U1259、U1262、U1263、U1267、U1268。沿用 U537、U548、U608、U619、U662、U677、U688、U764、U921、U946、U948、U1095、U1165、U1172–U1175、U1178、U1181、U1183、U1203、U1204、U1218、U1229、U1233。从 `c91aac15` 开始，已同步到 `7a3c7c03`，属于开发版本，未改动 2027.01.01.0 试玩包，驾驶名单不变。

## 在哪里看

- 在「配置 → 机炮弹种」选歼‑12，分别给两组机炮配弹。换外挂预设后检查选择是否保留，再保存模板、换机、切回原机载入。手册的战斗部页可拖动时间轴查看截至这一刻的受力点和各部件做功。

- 在飞行计划中选择 F‑15C，打开挂载页。标准制空的 03、04 是 AIM‑9M，其余六处为 AIM‑120C‑5。逐站可以换 B 型，或在翼下选择早期 AIM‑9X。手动配置和旧编号 16 仍表示 A 型。
- 在手册搜「米卡」。EM 是雷达型，IR 是成像红外型。打开「演示」改变遮挡、供电或光点位置。「动力」页可以拖动时间，比较正常点火和点火失败。手册与实际飞行都从同一批挂载模型读取外形。
- 在「测试」中打开机炮贯穿，选择来袭机炮。受试机即使是没有机炮的客机，也能进行试验。相对速度、入射方向、数量和分布仍由试验指定。弹体试验可以对照近炸、接触和未起爆。试验来弹没有动力，不受导引。
- 回放读取录制帧的质量、推力、信号、姿态和接触记录。旧录像缺失的量保持缺失。旧六挂位 F‑15C 计划中的麻雀平移至同侧机腹前位。旧模板的机腹前位被占用时，先尝试后位，再尝试同侧交换 AMRAAM。无合法组合时拒绝加载，不覆写原始数据。[翼下导轨资料](https://man.fas.org/dod-101/sys/ac/equip/lau-127.htm)和[空中混挂照片](https://commons.wikimedia.org/wiki/File:F-15C.jpg)可核对。旧预设只保存了用途、没有保存挂点清单时，重新开局会使用新预设。

## 武器选择与改绑

| 默认键 | 执行动作 |
| --- | --- |
| C 或 Shift + Space | 机炮扳机。持续按压时逐发扣弹，每个供弹组保留自己的循环进度。 |
| Space | 当前所选外挂的发射输入。与机炮可以同时按住，挂架打开期间的等待不阻止机炮。 |
| Shift + C | 在实际有弹的机炮、雷达弹、红外弹和其他可用挂载间切换。 |
| Ctrl + C | 逐个循环可选挂点和机炮。副油箱和惰性展示件跳过。 |
| Ctrl + Shift + C | 独立的「恢复默认武器」。恢复开场选择，原挂位已空则依次寻找同型、同类和其他可用武器。 |
| Ctrl + Home 或小键盘 5 | 视点回中。 |

U1256 后续确认要求单设可改绑的复位键。上述组合是本轮选择的默认值。设置、操作指南和外设配置共用动作名。布局 12 只迁移仍使用旧默认值的按键，保留已改绑和已清空的项。录制与控制台仍支持逐挂点命令 `next_weapon`，新增 `next_type` 和 `default_weapon`。恢复选择不装填弹药，不改变总保险。

同型弹优先保持当前观测。自动选择下一枚时，按剩余外挂对纵轴的质量矩绝对值从小到大排序，平局时先外侧、再按挂点编号。左右不同的油量和挂载会改变结果。尚未找到涵盖各批次的确切武器管理系统放行表，这是平衡近似。挂点在获得供电后各自准备，切换时读取对应进度。

U1262 的近距检查中，导航状态下的锁定请求会进入可用的搜索或导引模式。手动解除后不会因选中目标而自动恢复请求。用 `state.combat.requested` 和 `state.combat.inhibit` 等读数核对是否要求锁定、航迹是否过期、视场和热对比度。提示音读取和界面相同的就绪状态，主保险关闭时不发锁定音。训练提示的音高与节奏是项目拟音。

## 机炮的供弹与局部毁伤

在「手册 → 机体图鉴 → 歼‑10A → 机炮」按住试射，两个圆圈指向两个实际发射位置。每次只扣一发，两条短线交替出现。热负荷显示最热的一管，分段条分别显示每根炮管。切到「弹种对照」，保持试片不变，依次选实心对照、破片和破片燃烧。再切到空隙、单层或低速，观察能量如何分配。时间轴只重放已有受力记录。手册与飞行使用相同的供弹、材料与破片计算，手册另有独立的弹仓和虚拟试片。

在「测试 → 弹药毁伤 → 机炮贯穿」选 GSh‑23。选炮保留相对速度，按「代入」才会用参考初速。暂停后打开「战斗」看部件、穿出余能和破口受热。弹体破裂时，余能转给破片和受击体，不能再次以整弹穿出。录像保留实际弹种。旧输入未记弹种时按实心对照重跑，炮型参数表更新仍可能改变结果。

- [图拉兵器博物馆](https://museum-arms.ru/gunsmiths/sipunov-arkadii-georgievic)记载 GSh‑23 于 1965 年服役。[GSh‑23L 公开规格](https://roe.ru/pdfs/pdf_7860.pdf)列双管总射速及初速范围。游戏取总计每分钟 3,000 发、标称 715 m/s。[同族弹丸示例](https://en.wikipedia.org/wiki/23%C3%97115mm)的 175 g 只代表本次模拟。歼‑10A 按 [23‑3 型](https://www.armyrecognition.com/military-products/air/fighter/chengdu-j-10)和 [GSh‑23 系](https://en.wikipedia.org/wiki/Chengdu_J-10)两种资料标法并列，200 发为拟合，实际批次与弹带未核实。
- [美国空军博物馆](https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/579640/m61a1-vulcan-cannon/)与[日本航空自卫队](https://www.mod.go.jp/asdf/airpark/GUIDE/equipment/weapon/m61.html)的 M61 资料用于核对六管转动和整门循环率。转管在同一窗口发射。各管散热与共用的热负荷上限为游戏拟合。
- 炮口座按[各机实拍](../aircraft-photographs.md)和[歼‑10A 下方照片](https://commons.wikimedia.org/wiki/File:PLAAF_J-10A_-_1.jpg)校对方位。F‑20 机鼻双炮、米格‑29A 左侧边条、F‑15C 右侧进气道肩部、歼‑10A 进气道左下方与经国号现有左侧炮口共七处。位置、开口与整流罩尺寸按游戏表面拟合。F‑15C 斜视下的凹口、米格‑29A 罩高仍有外形误差，不能视作已完成同角度实机量测。
- 弹壳与受击截面分担机械功。热作用占用同一笔模拟储能，只有材料实际截获并能容纳的部分才加热破口。独立飞行的挂载只有发动机筒壁接收附加热量。破片在受击物的瞬时姿态内传播，未继续追踪飞出后与其他飞行器的二次接触。96 个采样方向代表有限质量的游戏破片，分布、储能、结构顺应性和传热均未用实弹试验标定。火焰与断裂由已有材料、燃油和连接状态决定。
- `103dc913`、`0c56be6d`、`987de0af`、`1863de91` 分别覆盖局部毁伤、逐管循环、模型与间隙复查。对照 30、120、540、720 Hz，包含 10 组材料、15 组空中弹体接触。13 型各 1,670 个姿态，181 个挂点与型号搭配、1,835 个跨站组合未见相交。F‑20 在一次 540 Hz 预演的材料面与涂装面相差约 0.164 m，闪光按涂装面定位，碰撞仍按材料面。后续 `168de81b` 改用外形截面确定接触点，同一试验偏差约 1.16 mm，见[蒙皮与承力框架](armament-integration.md#蒙皮与承力框架)。
- `armament_bench . --rounds` 对每种组合重复 96 次。改用按总面积分配的离散破片后，破片燃烧组的接触耗时 P95 在 F‑20 从 1.74 降至 0.94 ms、F‑15C 从 3.91 降至 1.70 ms。此处同时纠正了旧压力采样过宽的问题，受力分布会变，不代表整机帧率。

## 装机与批次

| 构型 | 本次变化 | 判据和限制 |
| --- | --- | --- |
| 美国空军 F‑15C，2003 年代表构型 | 编号 37 为 AIM‑120B，38 为 AIM‑120C‑5，41 为早期 AIM‑9X。标准挂载总质量 1,114 kg。 | [联队列明六加二](https://www.104fw.ang.af.mil/About/Fact-Sheets/Article/3409364/f-15-eagle/)，[2003 年 C 型实拍](https://commons.wikimedia.org/wiki/File:Aim-120_030515-F-7709A-003.jpg)无法分辨更细的生产批次。C‑5 取自[分型资料](https://www.designation-systems.net/dusrm/m-120.html)。[早期 X 型试装照](https://commons.wikimedia.org/wiki/File:AIM-9X_F-15C_2002.JPEG)及[2003 年 11 月服役记录](https://www.airandspaceforces.com/weapons/aim-9/)。没有将 Block II、C‑7 和 D 当作已建模型号。 |
| 幻影 2000‑5EI 2046 号 | 编号 35 明确为 MICA EM，翼下新增 40 魔术二型。标准为两枚近距弹、四枚米卡，628 kg。 | [使用方列出的机载武器](https://air.mnd.gov.tw/tw/weapon/weapon_detail.aspx?cid=55&id=7)和[2046 号的 R550 实拍](https://commons.wikimedia.org/wiki/File:Matra_R550_Loaded_on_Pylon_of_Mirage_2000-5EI_2046_20120811.jpg)支持这两类挂载。EM 依据现有使用方档案，具体批次待核。编号 39 米卡 IR 只在手册和独立试验开放。 |
| 经国号 F‑CK‑1A | 编号 29 天剑一型 90 kg，30 天剑二型 182 kg。标准为翼尖和机腹各两枚，544 kg。 | [航空教育展示馆的一型](https://www.aeeh.com.tw/tw/index.asp?au_id=3&id=73&sub_id=13)与[二型](https://www.aeeh.com.tw/tw/index.asp?au_id=3&id=72&sub_id=13)。较早资料中的二型为 184 kg、3.694 m，本次采用馆方数字。两页的「弹头」没有说明总成口径。TC‑2C 的升级构型和尺寸仍待核。 |
| 歼‑10A | 编号 26 霹雳‑12 换用单独的轮廓。 | [歼‑10B 机翼下的同型弹](https://commons.wikimedia.org/wiki/File:J-10B_with_PL-10_and_PL-12.jpg)只核对弹形。整弹质量取[二手资料](https://en.wikipedia.org/wiki/PL-12)，外形尺寸用同系列 SD‑10 拟合。没有据此更改歼‑10A 的挂点。 |
| 歼‑8I，1985 年代表构型 | 新增编号 43 霹雳二乙，四挂位总计 304 kg。 | [机型沿革](https://en.wikipedia.org/wiki/Shenyang_J-8)与[型号资料](https://mil.sina.cn/sd/2017-10-03/detail-ifymkwwk8107993.d.html)。旧计划在本机前四个挂位使用的编号 12 读作 43。录像帧和歼‑12 的早期型沿用 12。 |
| F‑15C 历史选项 | 编号 42 为 AIM‑7F。编号 6 仍为 AIM‑7M。仅四个机腹挂位可选。 | [美国空军资料](https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104575/aim-7-sparrow/)与[两型分表](https://www.designation-systems.net/dusrm/m-7.html)。F 型采用早期资料中的连续杆分类，M 型沿用环形破片。 |

[弹种](../../data/traits/armament-types.csv)、[使用方](../../data/traits/armament-service.csv)、[年代](../../data/traits/armament-era.csv)与[未提供项](../../data/traits/armament-gaps.csv)须一起读。上一轮以 ~ 标出的 AIM‑7F、PL‑2B 已各自分型。苏‑15TM 缺少已通过实拍和挂架验收的 R‑98M，继续保留空位。

装备记录包含 133 条使用方、年代与型号组合。`armament_service` 从机型和默认挂载反查型号，74 个默认项通过年代核对，未提供的 100 条仍逐项保留，包含尚未实装的机型和当前构型不适配的型号。条数不能直接换算成完成的导弹种数。

[手册索引](../../native/handbook/armament.json)由[生成器](../../tools/store_history.py)从原始记录筛出已安装机型的 61 条资料。使用方、出处和可信度来自登记表。蓝色的可用状态还要经过当前运行库的挂位校验。希腊空军的米卡 IR 记录不会让 2046 号获得这种挂载。红顶展品仍只用于展示。手册可搜索「TC-2C」，选择 F‑CK‑1A 的「挂载」并向下查阅。

**天剑二型增程型**　[中央社在 2021 年报道完成测评并准备量产](https://www.cna.com.tw/news/aipl/202108030183.aspx)，[后续报道回顾 2021 年进入量产阶段](https://news.ebc.net.tw/news/living/414045)。[2024 年照片及报道](https://def.ltn.com.tw/article/breakingnews/4632414)记录升级后的四枚构型。正式服役首日、独立模型尺寸和新版翼下挂架的受载净空仍待核实。当前代表构型取 1999 年，未将它替换为升级版。

**苏‑15TM 的两个年份**　[型号沿革](https://military.wikireading.ru/54620)将 1973 年的国家试验、投产与 1975 年 1 月 21 日正式采用分开。[俄文型号资料](https://missilery.info/missile/r98)也给出 1975 年。原表的 1973 年改按试验年份理解。[历史照片说明](https://www.16va.be/page_taran_r98.html)记录了雷达型 R‑98MR 与红外型 R‑98MT 的搭配。[莫尼诺展机](https://www.flankers-site.co.uk/Su-15.htm)是 T‑58L 试验机，挂架有非标准凸起，图注对导引方式也有矛盾，不能用来确定量产 TM 的安装位置。

## 对照网格与实拍

下表按挂架局部坐标量取。全长含尾端，展宽按轴线至最远翼尖距离的两倍取值。它和模型在横轴上的投影宽度不同。前后画面用同一正交机位。新型号无旧画面时保留空项。

| 挂载 | 改前 → 当前全长（米） | 实拍与尺寸依据 |
| --- | --- | --- |
| AIM‑9B | 2.778 → 2.830 | 依[菲律宾空军博物馆近照](https://commons.wikimedia.org/wiki/File:AIM-9B_Sidewinder_Front_Left_Side_View.jpg)改为圆弧窗口，尾端滚轮计入最大展宽。 |
| AIM‑9L、M | 2.860 → 2.850 | [L 型](https://commons.wikimedia.org/wiki/File:Aim-9l.jpg)和[M 型下层展品](https://commons.wikimedia.org/wiki/File:AIM-9L-I1_%2B_AIM-9M_Sidewinder.jpg)可见相似的折线前翼。沿用共同翼面，前部套环和窗口分开。 |
| R‑3S、霹雳‑2 | 2.802 → 2.838，2.824 → 2.840 | [R‑3S 馆藏](https://commons.wikimedia.org/wiki/File:AA_missiles_-_Air_Defense_History_Museum.jpg)、[北京馆藏](https://commons.wikimedia.org/wiki/File:Air-to-air_missiles,_Military_Museum_of_the_Chinese_People%27s_Revolution.jpg)和[霹雳‑2 资料](https://k.sina.com.cn/article_7233345911_1af24197700100i13f.html)。北京照片用于家族对照，无法单凭涂装认定批次。 |
| R‑27R、T | 4.018 → 4.080，3.759 → 3.795 | [基辅展品 R1](https://commons.wikimedia.org/wiki/File:R-27_air-to-air_missiles_01.jpg)和[同台 T1](https://commons.wikimedia.org/wiki/File:R-27_air-to-air_missiles_03.jpg)用于比较两种头部。[型号尺寸表](https://library.voenmeh.ru/cnau/cfSFeUSDSjO0vcl.pdf#page=22)分列后翼 0.772 m 和舵面 0.972 m。 |
| AIM‑7F | 新增 → 3.660 | [1975 年 F‑15 发射记录](https://commons.wikimedia.org/wiki/File:Sparrow_AIM-7F_being_launched_from_the_Air_Force_F-15.png)确认白色外观与两组翼面。照片早于 F‑15C 的服役。 |
| 霹雳二乙 | 新增 → 2.990 | [青岛馆藏](https://commons.wikimedia.org/wiki/File:PLA_naval_officer_cadets_inspect_PL-2B_missile.jpg)中近处较细的展品有倒置的型号字样。鼻端有遮挡，后翼和保护罩下方仍为拟合。 |
| AIM‑120A、B | 3.493 → 3.660，B 新增 | [A 型馆藏](https://commons.wikimedia.org/wiki/File:AIM-120A_AMRAAM_AAM.jpg)、[B 型机腹](https://commons.wikimedia.org/wiki/File:F-15C_AIM-9_AIM-120_m02006120700063.jpg)。两型中翼展 0.533 m，尾展 0.635 m，差别主要在电子设备。 |
| AIM‑120C‑5 | 新增 → 3.660 | 中翼、尾翼均截短至 0.447 m。公开尺寸取[分型表](https://www.designation-systems.net/dusrm/m-120.html)，C 型实拍只核对整体轮廓。 |
| 米卡 EM、IR | 3.493 → 3.100，IR 新增 | [MBDA 2022 年资料](https://www.mbda-systems.com/sites/mbda/files/2024-07/2022%20MICA%20datasheet.pdf)给出全长、直径和整弹质量。[EM 斜前方](https://commons.wikimedia.org/wiki/File:MICA_EM_missile.jpg)、[IR 正侧](https://commons.wikimedia.org/wiki/File:MICA_P1220881.jpg)与[斜前方](https://commons.wikimedia.org/wiki/File:MICA_P1220883.jpg)显示不同的头罩与共有的边条和阶梯尾翼。0.56 m 展宽参考[二手资料](https://weaponsystems.net/system/216-MBDA%2BMICA)。 |
| 魔术二型 | 新增 → 2.750 | 参照[双排前翼实拍](https://commons.wikimedia.org/wiki/File:Magic_II_and_Super_530D.jpg)、[公开尺寸](https://odin.t2com.army.mil/WEG/Asset/4b9d75c575e2554bf05b6e292ff43223)与[型号沿革](https://www.forecastinternational.com/archive/disp_pdf.cfm?DACH_RECNO=592)。另有 2.72 m、89 kg 记载。 |
| 天剑一型、二型 | 2.860 → 2.870，3.493 → 3.593 | 取馆方尺寸。[一型侧视](https://commons.wikimedia.org/wiki/File:Tien_Chien_I_Missile_Display_in_Chengkungling_20121006.jpg)和[二型机腹实拍](https://commons.wikimedia.org/wiki/File:空射型天劍二型飛彈.jpg)用于拟合前翼、尾翼与接缝。 |
| 霹雳‑12 | 3.613 → 3.850 | 珠海航展蓝色展示弹，翼展按同系列 0.674 m 拟合。 |
| AIM‑9P4 | 2.860 → 3.050 | [飞行照片](https://commons.wikimedia.org/wiki/File:An_F-16_Fighting_Falcon_aircraft_fires_an_AIM-9P4_Sidewinder_missile_at_an_MQM-107_target_drone_DF-SC-90-00302.jpg)能看清头部和翼面。全长与尾展借用[J/N 系列公开尺寸](https://www.designation-systems.net/dusrm/m-9.html)，P4 本型待核。 |
| AIM‑9X | 新增 → 3.020 | [美国海军规格](https://www.navy.mil/Resources/Fact-Files/Display-FactFiles/Article/2168989/aim-9-sidewinder-missile/aim-9x-sidewinder-missile/)给出展宽约 0.45 m、整弹约 84 kg。不同资料的展宽不一致。 |

各张照片作者、用途和许可见[照片清单](../component-photographs.md)。照片只约束可见轮廓。内部功能区、吊耳、涂装、翼面剖面和各段轴向位置均为示意或拟合。尺寸相比标称值的误差不能代替透视反解、全部受载变形或实装包验收。

### 逐型量取与图像对照

[全部 42 件展品的量取表](armament-geometry.csv)按挂点局部坐标记录鼻端和尾端距离。横截面取 32 个方向上最内侧正交点的中位半径，避免把翼面算作弹身。另将全长分为 32 份，求 31 个平面与三角形边的交点，记录包含翼面和吊耳的最大直径。长度与这些直径同时按毫米取整后，只有编号 16 和 37 的轮廓相同。这项筛查仍可能漏掉两采样面之间的小差异。

误差列按模型减参考值计算，空白代表未核实。AIM‑120A/B 的参考尾展为 0.635 m，中翼展为 0.533 m，不能拿后者直接核对最大外廓。其余差异仍包括霹雳‑8 的全长偏长约 15 mm、AIM‑7M 的展宽小约 14 mm、R‑60M 的全长小约 12 mm。批次和参考值本身也有误差。R‑73 的 2.90 m、0.17 m 与另一来源的 2.93 m、0.165 m 均在核对记录中保留。

| 改前 | 改后 |
| --- | --- |
| ![早期响尾蛇改前](../media/armament/01-aim9b-before.png)<br>*图 1　旧模型前端有一段细长的锥体。* | ![早期响尾蛇改后](../media/armament/02-aim9b.png)<br>*图 2　按展品近照更正窗口、前翼和滚轮轮廓。* |

| 同系列对照 | 另一改型 |
| --- | --- |
| ![AIM‑120A 正侧面](../media/armament/03-amraam-a.png)<br>*图 3　A 型有全展长的中翼和尾翼。* | ![AIM‑120C‑5 正侧面](../media/armament/04-amraam-c.png)<br>*图 4　同一比例下，C‑5 翼尖截短。* |
| ![米卡 EM](../media/armament/05-mica-em.png)<br>*图 5　雷达型的白色整流罩。* | ![米卡 IR](../media/armament/06-mica-ir.png)<br>*图 6　成像红外型的窗口及金属色前段。* |

### 挂点和活动件

![从机腹观察 F‑15C 的八处挂位](../media/armament/07-eagle.png)

*图 7　标准制空的机腹四枚与两侧翼下各两枚。机腹挂架横向距离从 1.765 m 拟合至 1.890 m，轮舱门放下过程中不再扫过前弹翼面。*

F‑5E 用于旧档与建模复验，不加入当前机队。参照[右主轮](https://commons.wikimedia.org/wiki/File:F-5E_starboard_landing_gear.JPG)、[机腹](https://commons.wikimedia.org/wiki/File:F-5E_underside_2.JPG)、[5267 号](https://commons.wikimedia.org/wiki/File:ROCAF_F-5E_5267_Display_at_Ching_Chuang_Kang_AFB_Apron_20140719.jpg)和[5272 号的挂架](https://commons.wikimedia.org/wiki/File:AGM-65_Maverick_Loaded_on_Weapon_Pylon_under_the_Right_Wing_of_ROCAF_F-5E_5272_20130601.jpg)，将内侧挂架中心从横向 2.25 m、垂向 −0.535 m 调至 2.33 m、−0.450 m。保留原机翼支承范围与舱门连杆近似。

| 第 87 步，调整前 | 同一步，调整后 |
| --- | --- |
| ![旧挂位与舱门干涉](../media/armament/08-f5e-before.png)<br>*图 8　旧挂位的训练吊舱与舱门侧面相交。* | ![修正后的舱门与吊舱](../media/armament/09-f5e-door.png)<br>*图 9　移开后投影仍很接近，需结合斜视图和实际网格边复查。* |

## 游戏内的观测、动力与毁伤

### 信号从哪里来

飞机上的雷达、红外搜索装置和目视航迹仍沿用游戏的传感器。机载挂点读数和手册的调制盘均为教学演示。离架后用[观测与动力代码](../../src/store_flight.cpp)计算新的样本。没有有效信号时，样本不含新的目标位置。

| 观测 | 游戏中的输入 | 仍有的简化 |
| --- | --- | --- |
| 红外 | 各台发动机的排气温度、加力、朝向及各处火源，扣除天空或地面背景。 | 亮度为相对值。成像红外展台可拖动光点，飞行端和展台共用 13 × 13 采样面和亮度中心，尚无多波段辐射传输。 |
| 半主动雷达 | 同一架载机的供电、雷达支承、第一手航迹和锁定，照射路径和回波路径分别取天气衰减。 | 按各部件的投影与缺损估计相对回波，没有逐频散射和实测接收机曲线。 |
| 主动雷达 | 弹上有可见回波时可以独立接收，缺少回波时只能读取载机提供的有效报告。 | 不模拟通信协议、天线阵面或厂商信号处理。 |
| 诱饵 | 在同一接收类别中比较瞬时亮度。遮挡、消退和离开视野都会影响读数。 | 采用模拟亮度随时间的变化，未标定实物抗干扰能力。 |

新帧的 `signalSource` 和 `signalLevel` 可区分弹上回波、载机报告、外部照射、红外、成像红外、诱饵和无数据。离架姿态用 `up` 保留安装滚转，旧录像继续使用原来的速度方向。机腹挂位的初始旋转与 [F‑15C 挂架](../../tools/modeler/eagle.ts)对应。

### 动力和质量

![AIM‑120C‑5 的动力展台](../media/armament/10-motor.png)

*图 10　橙线显示相对推力，蓝线显示剩余推进剂比例，灰线显示烟迹。拖动时间轴只改变取样位置。*

25 个有动力的展品按当前模拟曲线分组。AIM‑7F/M、R‑27R/T、AIM‑120 系列、霹雳‑12、天剑二型与米卡有两段消耗率。早期响尾蛇、R‑3S、霹雳二型及乙型等沿用单段。训练吊舱的游戏效果和三件地面系统展品均未作为导弹动力台架开放。


- `motor_fit` 给出模拟推进剂份额、相对消耗率、烟迹和阻力面积。消耗率随剩余份额变化。耗尽前的最后一步只用掉剩余质量。动力失效保留未消耗的质量，断电和点火失败各自独立。不同动力段仍使用统一的游戏排气速度。重力和相对气流阻力在动力段与滑行段都生效。
- 每一帧写出剩余份额、推力、整弹质量、尾焰功率和烟迹强度。手册动力页通过 `store_curve` 调用同一段代码，读数来自无目标、无阻力的台架。曲线和工作时长均为模拟拟合，不能用作实物性能数据。尾焰以已烘焙的模型尾端定位。
- 接触按相对运动和当时质量求功。保险尚未解除和未起爆试验都保留机械碰撞。战斗部总成质量包含外壳和其他构件。游戏沿用旧重型试验件的做功尺度，按模拟总成库存连续折算。没有可用质量记录时，以干重的一部分拟合，手册仍保留「未核实」。该尺度不代表实物装药质量或化学当量，也没有厂商试验标定。

### 接触、断裂和战斗部

![霹雳‑8 的战斗部演示](../media/armament/11-board.png)

*图 11　拖动十字改变试验体经过位置。左图记录机体受力点，中图按方向累计分配和吸收的功，右侧按部件汇总。*

- `store_exhibit` 每次创建单独的 F‑20 结构，使用飞行中的 `store_contact` 与 `receive_store`。直线经过时可以选择近炸、仅接触起爆、未起爆或落空对照。重放时间为放慢的演示时间，读数以计算结果为准。试验不读写当前架次。
- 近炸判据是从挂载基准点沿路径扫过的简化球壳，半径为鼻端距离加 0.32 m。飞行端另有模拟保险等待，试验端默认解除。没有按实物波束、工作频率或具体批次电路还原。历史说明只区分有资料依据的探测类别，例如[响尾蛇 B、L 型](https://www.designation-systems.net/dusrm/m-9.html)、[米卡](https://www.mbda-systems.com/sites/mbda/files/2024-07/2022%20MICA%20datasheet.pdf)和[R‑27 出口型](https://roe.ru/pdfs/pdf_4712.pdf)。其他批次留作待核。
- [局部受力](../../src/sweep.cpp)先给各个方向分配有限预算，再检查网格有无材料。普通破片、环形破片和定向破片用不同角分布。杆式和连续杆保留独立的环向样本，前者画分段，后者画连续环。没有把破口形状直接写入机翼。分段数量、相互作用和材料耗散均属游戏近似。未核实的 PL‑12、AIM‑9P4 只在独立试验中提供未起爆选项，飞行端仍用通用拟合响应。
- 新事件中的 `contactWorkJ` 和 `burstWorkJ` 分开记录碰撞与起爆做功，`workJ` 是两者之和。`sourceJ` 是释放预算，落空的份额不会被再次分配。旧记录缺少分项时不补算。
- 机炮与直接接触使用当前相对速度、碰撞点转动惯量、弹丸口径或烘焙模型的中段截面。对同一部件合并重叠弦段，沿机身 12 × 4 × 4 材料网格切分，机翼沿肋和面板分段。已有破口、受损材料和空气间隙不重复吸收做功。仅外表面剥落蒙皮。穿出后有余能的弹丸继续运动，离开本机包围范围前跳过已结算的材料。单次穿越仍按首次接触的机体姿态近似。实体接触的 `kineticJ` 等于 `contactWorkJ` 与 `exitJ` 之和，`received[].pathM` 是相应部件中走过的材料长度。
- 在架弹体按纵向三段估算截面塑性应变。挂架和所挂弹体可分别失效。杆件脱离与弹体断裂同时发生时，先划分同一份外挂质量。残件按实际断点从原网格裁切，旧录像无断面数据时继续显示完整外形。R‑27T 的挂点至前后端分别为 1.766 m 和 2.029 m，接触、离架和残件都保留这个差异。截口尚未补齐内部材料，脱离后的碰撞使用简化体。未实现空中弹体之间相撞、逐片弹翼断裂、固体推进剂受损燃烧和殉爆。
- 直接接触及起爆时，一部分已耗散的功留在邻近破口边缘。湿舱、燃油喷雾和点火判断仍由机体系统处理。空油箱对照检查有做功但无燃油闪燃。方向样本代表有限作用区，未求解实物逐片破片、激波与材料细观破坏。


### 机炮与独立试验

[机炮清单](../../data/traits/guns.csv)按机型记录型号、数量和备弹，[试验弹丸表](../../data/traits/armament-guns.csv)分别记录模拟循环速率、弹丸质量和出膛速度，生成[编译期配置](../../src/aircraft/guns.inc)。设置的射速是每门的循环速率。飞行事件与弹丸逐发对应，歼‑12 的两种口径有独立弹仓。试验指定的是相对速度，不会因切换炮型改变。旧记录中没有 `testGun` 时使用编号 0 的通用弹丸。

机体初始干重按包含备弹处理。机炮每发扣除弹丸质量，机身承载段同步减重，弹丸带走发射位置原有的运动，母机获得反向冲量。挂载离架使用同样的动量交接，外挂质量仍由独立挂点账目扣除。推力只在离架后的时间内积分。

炮口位置、热量与各炮型的弹丸参数仍是游戏近似。弹箱与炮口按同一位置拟合，结构减重分摊到机身。尚未模拟弹壳和发射药质量、闭锁机构及供弹故障，也未补齐各型炮口外观。歼‑8I 的门数缺可靠记录，按一组供弹。没有前射机炮的机型不因可用来弹试验而获得武器。

## 本轮复验

| 项目 | 实测与边界 |
| --- | --- |
| 挂载 | 13 型，包括兼容检查用的 F‑5E。每型 1,670 个收放姿态，合计 21,710 个。181 个挂位与型号组合，1,835 个双挂点组合，两端网格边双向扫描未检出相交。 |
| 在架断裂 | 30、120、540、720 Hz，左右镜像，分别保持支承和使支承过载，共 16 组。核对残件质量、首矩和相对动能。两机擦撞复验保留相反一侧挂架。 |
| 弹丸与能量 | [独立试验脚本](../../tools/armament_survey.py)用同一姿态比较单发和 50 发，包含完全落空的高度对照。四档步率下，通用试验弹的 50 发样例分别在 F‑20、三叉戟和 737‑800 产生 10、37、42 次接触。737‑800 单发样例的吸收功为 4,361 至 4,399 J。结果限于这组几何输入。 |
| 桌面与回放 | Windows 和另一桌面平台分别核对烘焙外廓、动力和在架断裂。28 个试验条目完成 2,991 项选择和录像检查，80 种配置接受，60 种拒绝。截图与测试输出用于开发验收，未代替实际外设和移动设备测试。 |
| 装机来源 | 三种语言的 417 个手册页面、950 条注释和 71 张实拍引用。装机页从两端反查 19 型已装机、7 个驾驶席和 162 条普通挂点链接。中心与副油箱另走专有配置。 |

### 性能对照

`11505d47` 是第一轮检查点，包含原有的 8 秒对抗检查。此前曾临时延长首发观察时间来定位偏差，已完全恢复该测试。旧演示同时改变速度和余量。新动力模型从无目标的历史台架拟合一条共用尺度，剔除已由气流计算承担的旧阻力，分段时沿用两段总时长。由剩余质量和流量求动力，不读目标、机型对手或命中时刻。

一次物理步中，若接收机体的材料和姿态没有变化，连续飞来的一批弹丸共用一份碰撞网格。出现接触做功后立即失效，下一枚弹丸重新取当前破口和连接状态。跨步、跨机体不共享。对照运行的 1,080 帧逐字节一致，包含三种受试机、单发和 50 发、每次 180 步的质量、位置、速度、结构网格应变、事件和余能。

| 540 Hz 工况 | 物理步 P95，改前 → 缓存后 | 连续 180 步中位耗时，改前 → 缓存后 |
| --- | --- | --- |
| F‑20，50 发 | 1.119 → 0.277 ms | 90.48 → 36.65 ms |
| 737‑800，50 发 | 3.447 → 0.460 ms | 306.80 → 54.44 ms |
| F‑20，单发 | 0.236 → 0.238 ms | 33.24 → 34.09 ms |
| 737‑800，单发 | 0.248 → 0.249 ms | 38.92 → 39.49 ms |

以上在同一台桌面测试机连续独立运行三轮，取各轮统计量的中位数。没有计入场景加载、图像和声卡，单发工况没有稳定改善。可在两份独立构建目录中各编译 `armament_bench`，执行 `armament_bench .` 计时，再以 `armament_bench . <输出路径>` 保存逐帧对照。带输出参数时不计整段试验时间。

### 复验方法

先按[构建说明](../build.md)准备工具链和机队。变更挂载外形后，按以下顺序更新模型、尺寸与程序。命令中的 Godot 为本地控制台程序，Python 为项目虚拟环境。开发取帧只写到本地目录。

```sh
node tools/bake.mjs
python tools/skin.py --rays 96
godot --headless --path native -s res://bake.gd
godot --headless --path native -s res://tests/store_survey.gd -- envelopes
python tools/store_geometry.py --check
python tools/aircraft.py --check
python tools/traits.py check
cmake --build build-sim --parallel 4
ctest --test-dir build-sim --output-on-failure -j 3
```

`tools/store_geometry.py` 不带 `--check` 时生成编译用的接触尺寸和横截面核对表。副油箱的碰撞仍采用油箱壁尺寸。将本轮编译的扩展复制到原生开发目录，核对散列后，复查原生机库与回放。

```sh
godot --headless --path native -s res://tests/carried_stores.gd -- --gear-motion --every-tick
python tools/check_external_stores.py --variants
python tools/mount_gaps.py --verbose F-15C
python tools/armament_survey.py --shells --save local/armament-shells.json
python tools/armament_survey.py --save local/armament-single.json
python tools/armament_survey.py --rounds 50 --save local/armament-group.json
python tools/armament_survey.py --hz 540 --encounters --save local/armament-contact.json
godot --headless --path native -s res://tests/trial_catalog.gd
godot --headless --path native -s res://tests/trial_selector.gd
godot --headless --path native -s res://tests/hardware.gd
godot --headless --path native -s res://tests/wiki_reference.gd
godot --path native --audio-driver Dummy -- --qa --offline --armament-qa
godot --path native --audio-driver Dummy -- --qa --offline --trial-fits-qa
godot --path native --audio-driver Dummy -- --qa --offline --combat-qa
godot --path native --audio-driver Dummy -- --qa --offline --exhibits-qa
godot --path native --audio-driver Dummy -- --qa --offline --ui-batch-qa
godot --path native -s res://tests/store_survey.gd -- after 2 3 7 10 11 12 15 16 37 38 35 39 40 26 29 30 31 41 42 43 F-15C Mirage-2000-5 F-CK-1A J-10A J-8I MiG-29A
godot --path native -s res://tests/store_survey.gd -- doors --motion F-5E F-15C
```

`--variants` 按实际装载挂点逐一替换每个可选项，复查机体、起落架与其他挂点所有可选项的双向交叉。采样的机体形变属于基准载荷，未重新计算每一种换装组合下的气动变形。边线法也不能排除完全包在另一实体内部的几何。
