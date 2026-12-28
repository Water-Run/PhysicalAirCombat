# 外形、座舱与气动弹性

## 比例参考

| 机型 | 三视图 | 实拍参照 | 座舱 |
| --- | --- | --- | --- |
| F-20 | [NASA-CR-202394，图 8.1，PDF 第 78 页](https://ntrs.nasa.gov/api/citations/19960054381/downloads/19960054381.pdf#page=78) | [美国空军博物馆，照片 060810-F-1234S-030](https://www.nationalmuseum.af.mil/Upcoming/Photos/igphoto/2000546017/) | [美国空军的座舱样机照片](https://commons.wikimedia.org/wiki/File:F-20_cockpit_mock-up.jpg)与 [Northrop 航电系统说明](https://saemobilus.sae.org/papers/integrated-digital-avionics-system-f-20-tigershark-851850) |
| MiG-29A | [GAF T.O. 1F-MIG29-1，图 1-0](https://jasonblair.net/wp-content/uploads/2015/06/MIG29-Flight-Manual-Pt-1.pdf#page=17) | [美国空军博物馆的 MiG-29A 实机](https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/197174/mikoyan-gurevich-mig-29a/) | [平显和侧台实拍，Jackowy](https://commons.wikimedia.org/wiki/File:Mig_29_wyswietlacz_HUD.JPG)和 [GAF 手册仪表图 1-35 至 1-48](https://www.airwar.ru/other/manuals/%5Baviation%5D%20-%20%5Bmanuals%5D%20-%20MiG-29%20Flight%20Manual.pdf#page=101) |
| F-5E，AI | [NASA-TM-SX-3556，图 1](https://ntrs.nasa.gov/citations/19980227417) | [Hill Aerospace Museum](https://www.aerospaceutah.org/museum/our-collections/aircraft-collection/f-5e-tiger-ii/) | AI 无玩家座舱 |

参考了上述实机的相对尺度、布置和材质。源照片不随项目分发，也没有贴到模型表面。不同原型批次、德国 G 型与东欧升级机存在差异。F-20 的早期试飞外形与双显示器样机共同构成游戏构型，MiG-29A 的仪表采用公制。面板、键盘、操作状态和告警组合经过游戏化简化。座舱盖与铰链、座椅、刻度及按钮均由程序绘制或生成网格，仪表接收单向数据。旋钮与开关不可直接点击。

## 米格仪表和挂载

9.12 面板参考了 [MiG-29 Flaming Cliffs](https://www.digitalcombatsimulator.com/en/shop/modules/mig-29_flaming_cliffs/) 的[英文手册](https://www.digitalcombatsimulator.com/upload/iblock/463/DCS%20MIG-29%20Flight%20Manual%20EN.pdf)中图 15、21、29、35 及原型机手册中的挂点图。也对照了[全模拟模块说明](https://www.digitalcombatsimulator.com/en/products/planes/fulcrum/)。姿态仪采用竖向滚动的俯仰刻度、随滚转转动的机形标志、独立指令杆和侧滑球。两处电子显示共用一套矢量符号发生器。

翼下外形对照资料包括 [R-27R 与 R-73 同机挂载实拍](https://commons.wikimedia.org/wiki/File:R-27R_HuAF.jpg)、[R-73 近照](https://commons.wikimedia.org/wiki/File:R-73_HuAF.jpg)和[美国空军博物馆的 AIM-9 照片](https://www.nationalmuseum.af.mil/Upcoming/Photos/igphoto/2000636051/)。模型为自行构建的近似外形，挂架状态来自飞行核心。手册与第三方照片均不随仓库分发。

## 三视检查

完成 README 中的原生模型生成后，在带渲染设备的环境执行以下命令。

```sh
godot --path native -s res://tests/stand.gd -- F-20 MiG-29A MiG-29A.pit F-20.pit F-5E
godot --path native -s res://tests/seams.gd -- MiG-29A
```

结果位于 `build/pictures/`。俯视、正面、侧面使用正交投影。额外检查喷口、挂点、内部构架以及活动面在受载时的接缝。仅通过中性包围盒检查仍不足以确认每段轮廓和细节。

| 中性外廓 | F-20 | MiG-29A |
| --- | ---: | ---: |
| 长度（米） | 14.177 | 17.320，含空速管 |
| 空载宽度（米） | 8.130 | 11.360 |
| 起落架放下后高度（米） | 4.209 | 4.764 |
| 三视图采用的参考长度（米） | 14.17 | 17.32 |

F-20 的 8.53 米为含翼尖挂载的公开构型宽度，空载几何按 NASA 测试模型的 26.7 英尺进行检查。MiG-29 的鼻轮与主轮轴距设为 3.645 米，主轮轮距 3.10 米。实机照片中的透视缩短、轮胎压缩、外挂和原型改型会影响轮廓。本项目没有精密扫描数据。

## 受载形变

[弹性模型](../src/flex.cpp)从 FlightGear 获取法向气动力和力矩。每侧机翼分别积分两阶弯曲和一阶扭转模态，加入随载荷变化的外挂惯性、刚度退化和阵风梯度。解析阻尼响应在物理步执行。渲染器在[翼面顶点与法线](../native/shaders/skin.gdshader)上采样模态，挂架等刚性物体在支点跟随切线。预置的双侧不等形变检视图仅用于发现接缝，数值回归使用真实仿真状态和指定的 6g 合成工况。

`ctest --test-dir build-sim -V -R wing_flex` 可复现 1g 平飞、6 米/秒阵风、合成 6g、非对称外挂与卸载阻尼试验。刚度、模态频率和阻尼仍是工程估算，未取得真实疲劳试验数据。

## F-15C 单座机

采用早期单座仪表布局。外形基准取 [NASA 全尺寸 F-15 三视图，图 6](https://ntrs.nasa.gov/api/citations/19880001383/downloads/19880001383.pdf#page=44)，另用 [NASA 的 3/8 试验模型，图 7](https://ntrs.nasa.gov/api/citations/19750012221/downloads/19750012221.pdf#page=16)核对平面外形。机鼻至平尾的全尺寸图读数约 19.43 m，翼展 13.06 m。模拟采用机队表的 19.44 m 和 13.05 m。图纸前部的研究用测量杆未计入机鼻。机翼转折点、双尾中心距 3.43 m 和尾撑参考正投影。进气唇斜切、短舱形状和着陆姿态另对照[侧面实拍](https://commons.wikimedia.org/wiki/File:F-15C_Eagle_-_190821-F-ZB805-0471.jpg)和[机腹实拍](https://commons.wikimedia.org/wiki/File:F-15C_Eagle_(4543582934).jpg)。

| 侧面与后机身 | 机背、舱盖与轮舱 |
| --- | --- |
| ![侧面轮廓](media/eagle-side.webp)<br>*图 1　F-15C 侧视，沿机鼻、座舱到垂尾检查纵向比例。* | ![前机身](media/eagle-hood.webp)<br>*图 2　从斜前方看固定风挡与活动罩之间的弓框。* |
| ![双喷口外部连杆](media/eagle-exhaust.webp)<br>*图 3　喷口外露的作动连杆与收缩瓣。* | ![主轮机构](media/eagle-wells.webp)<br>*图 4　放轮时，轮架从两侧短舱之间的舱口伸出。* |

### 机械基准

- [收放方向资料](https://www.aircraftrecognitionguide.com/mcdonnell-douglas-f-15)及[机体综述](https://www.joebaugher.com/usaf_fighters/f15_2.html)用于核对前收和主轮翻转。三组机构从 `data/gear/F-15C.json` 生成。轴线、压缩和门板间距为拟合，基于同一组轮轴位置核对物理与画面。
- 进气和尾喷使用两台 [F100-PW-220](https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/196437/pratt-whitney-f100-pw-220/) 的独立状态。外壳和接触面使用 `data/shells/F-15C.json`。外观另有活动喷口、抛光连杆、稳定器内衬和座舱盖。进气唇斜面与活动件外观精度高于分段接触面，进气道未解三维气流。
- 六个模拟挂点保留游戏配置与质量分布的约束。轮舱侧的旧挂点与主轮的活动范围重合。修正后按实际挂载模型投影，检查 224 个姿态，后侧挂点最近纵向余量约 0.295 m。两侧各验 1080 条喷口、480 条进气道射线及平尾支承。收轮后外壳三项通过，背面仍有 62 个采样点，铰链、舱盖和座椅附近仍有相交候选。部分舵面控制、安装位置、舱门运动和挂载数量都作了简化。

### 座舱和试飞

参考[美国空军的座舱照片](https://commons.wikimedia.org/wiki/File:F-15_Eagle_Cockpit.jpg)、[双座机前座的组合玻璃与遮光罩](https://commons.wikimedia.org/wiki/File:F-15D_Eagle_Cockpit.jpg)和 [DCS F-15C 的交互说明](https://www.digitalcombatsimulator.com/en/downloads/documentation/dcs-f-15c_flight_manual_en/)。双油门共用当前油门轴。中央姿态和航向仪、速度和高度表、两列分开的发动机表和右侧导航复示器均读取模拟数据。复示器、开关、告警与表量程有游戏化处理，非逐批次航电复刻。装饰性旋钮不支持点击。

| 正常座舱 | 关闭左发 |
| --- | --- |
| ![F-15C 试飞](media/eagle-flight.webp)<br>*图 5　从驾驶席检查平显与机头轴线。* | ![两个独立转速表](media/eagle-left-off.webp)<br>*图 6　左发停机后，两组转速读数分开变化。* |

`--qa --offline --eagle-qa` 经过选机、挂载和三机编队。关掉左发后核对两台发动机的运行开关与两个仪表指针。再检查回放关车前后的状态。用 `native/tests/optics.gd` 检查设计眼点周围的投影。冷舱启动和离地另见 `world_checks`。试验不能证明实机性能或完整操作能力。

## 米格-29 9.12 轮廓、动力与内构复核

先对照《战争雷霆》的 [9.12](https://wiki.warthunder.com/unit/mig_29_9_12) 与 [9.12A](https://wiki.warthunder.com/unit/mig_29_9_12_germany)、[DCS 的单座 MiG-29A](https://www.digitalcombatsimulator.com/en/news/newsletters/becffd86caa2144cbf38545ccb163bdd/)，再以同代实机的不同视角交叉判断。游戏资产由项目自己的截面和网格生成。下表所列照片仅用于观察，涂装沿用虚构单位。

| 机位和来源 | 原有偏差 | 本次修改与复查 |
| --- | --- | --- |
| [波兰 105 侧面](https://commons.wikimedia.org/wiki/File:105_Polish_Air_Force_MiG-29A_Fulcrum_ILA_Berlin_2016_12.jpg)与[俯视](https://commons.wikimedia.org/wiki/File:105_Polish_Air_Force_MiG-29A_Fulcrum_ILA_Berlin_2016_10.jpg) | 机头轴线偏高，垂尾顶端又窄又长，翼尖和平尾收束过尖 | 调低机鼻和风挡，重画机背过渡、垂尾顶斜切、方向舵、主翼外段和平尾。机长含空速管 17.32 米，翼展 11.36 米。以[三视图](https://commons.wikimedia.org/wiki/File:Mikoyan_MiG-29_3-view.svg)辅助区分透视与外形。 |
| [正前](https://commons.wikimedia.org/wiki/File:Frontansicht_einer_MiG-29_im_Flug.jpg)、[斜前](https://commons.wikimedia.org/wiki/File:MiG-29_Fulcrum.jpg)和[后下方](https://commons.wikimedia.org/wiki/File:Mikoyan-Gurevich_MiG-29A_%289-12A%29%2C_Poland_-_Air_Force_AN2300140.jpg) | 进气道短，机腹外贴轮舱，尾喷口和推力线偏离 | 重建有倾斜唇口的长进气道、上方五片进气门、收腰机腹、翼根前角和喷口隔热段。三个舱口按轮组行程复验。主轮轮距 3.10 米，轴距 3.645 米。 |
| [座舱全景](https://commons.wikimedia.org/wiki/File:MiG-29_cockpit_3.jpg)、[右侧台](https://commons.wikimedia.org/wiki/File:Polski_mig_29_kokpit.JPG)和[风挡](https://commons.wikimedia.org/wiki/File:MiG-29_cockpit_2.jpg) | 外部舱盖后缘断开，左右侧壁贴面绕序相同，内部脚舱与边台空白 | 重做后框过渡，调整观察点、台架、右上控制盒、安全拉环、踏板托盘和线束。杆、脚蹬、配平和两根油门仍由飞行状态驱动。部分开关和线束仅供外观观察。 |

位置采用相对参考重心的米制坐标。数据与[手册](https://jasonblair.net/wp-content/uploads/2015/06/MIG29-Flight-Manual-Pt-1.pdf#page=17)及[公开技术数据](https://www.mo.gov.cz/avis/publikace/pulstoleti_migu/komplet.pdf#page=21)比对。左右出口中心距中线 0.912 米、安装俯仰 2.15°、舱门回转中心、轮胎收纳行程与内构均为本项目拟合值。这个角度一并用于内构轴线与 JSBSim 的力矩计算。接触、显示共用机身、尾翼及发动机截面，唇口剪切、平滑插值和小整流罩保留渲染细节。蒙皮使用独立的粗糙度、金属暴露与凹凸通道，贴花不再改变接缝深度。

复查以 343 个姿态和 86 个执行器节点为基础。收轮样本中，两侧各 34,698 条入口射线均通过。对从前方投影到唇口的机鼻轮廓，在唇口前重新发射同一条射线。370 像素正交扫描没有检出内构或收起的轮组外露，也没有检出舱门缝隙。最新收轮帧的背面候选也为零。78 个活动组中 65 组存在边与固定表面的相交候选，含转轴、支座和密封条。该检查不能排除全行程的所有干涉。侧向双机试验按接触步内插值，分别核对首碰点落在 F-15C 左内翼与米格机鼻。


## 机构和三维资料补查

复杂机构需要同时满足放下时的接地几何、收起时的空间约束和中间行程的净空。首先识别机型与批次，然后分开记录轮轴、上铰点、减震支柱、斜撑、转向机构和各片舱门。截面不清晰时，在相同机位多比较一组角度或另一批实拍。测量值、从图上读取的比例、拟合运动曲线要分别说明。

**米格-29A。** [DCS 的起落架说明，第 17 页](https://steamcdn-a.akamaihd.net/steam/apps/957110/manuals/DCS_MIG-29_Flight_Manual_EN.pdf?t=1562746628#page=17)给出的主轮规格为 840 × 290 mm。主轮向前转收 90°，最后位于进气通道上方。可在[捷克军事历史研究所与 3DČesko 的 8003 号展机](https://3dcesko.cz/mig29)查看具体机体。另有[JD24 的三维复原](https://sketchfab.com/3d-models/mikoyan-gurevich-mig-29a-fulcrum-f97323349d2f4d83bef2607235112f08)和[Pierre Drolet 的活动件说明](https://pmdrolet.artstation.com/store/56dmX/russian-fighter-jet-mikoyan-mig-29-fulcrum)供比较。后两者属于作者制作的模型，不能据此认定实物尺寸。

以本次首次提交的轮组位置为基准，拟合后正向主轮中心距纵轴从 1.906 m 变为 1.184 m，轮心上移到参考面上方 0.162 m。前缘、转弯和内收共用同一支柱行程。轮组展开、收起及中间帧都保留实际轮胎。距参考重心前方 0.64 m 的截面上，距中线 1.90 m 处的下表面从 −0.269 m 变为 −0.040 m。读数只用于对比模型，不代表实机测量精度。切换到空载中立帧后才检查尾翼，单看起落架收好的一帧，平尾和方向舵可能还没回中。

```sh
python tools/orthographic.py MiG-29A --out build/outline.json
node tools/outline_chart.mjs build/outline.json build/outline.png
```

`--baseline` 接收保留旧烘焙文件和运动日志的第二份项目根目录，用于输出轮舱截面对照。三视均以米为单位，按[Kaboldy 的三视图](https://commons.wikimedia.org/wiki/File:Mikoyan_MiG-29_3-view.svg)外轮廓选取稀疏参照点。三向不做独立缩放、仿射拉伸或局部对齐。探头、灯罩、间隙和尾段批次差异需另看特写。

**米格-23MLD。** 目前仅有参数。先用[战争雷霆的 MLD 条目](https://wiki.warthunder.com/unit/mig_23mld)识别批次。[DCS 的 ML 机型](https://files.digitalcombatsimulator.com/en/files/3332941/)和[M 型公告](https://www.digitalcombatsimulator.com/en/news/2026-10-23/)只作近型线索。进一步可对照[MLD 实机](https://commons.wikimedia.org/wiki/File%3AMiG-23MLD_%2812142277663%29.jpg)、[主起落架细节](https://commons.wikimedia.org/wiki/File%3AMig-23_no._28_MW_landing_gear.JPG)、[轮舱三维资料](https://sketchfab.com/3d-models/mig-23-landing-gear-bay-6081af5b8c1b4f7db9867b21e3775d52)及[机构演示](https://www.youtube.com/watch?v=WUZfgNnz5OY)。这些是待核对来源，尚未逐帧核实该批次的运动。后续需将翼套与后掠翼分开，保留各铰点、支杆和轮轴不同步的运动，检查在收放、压缩、故障停留及断裂过程中是否穿插。

## 南昌歼-12 改进原型

在手册里切到正前方，能看到进气唇和中央锥之间完整的环形通道。把模型转到前上方，沿翼面可以看到一片短翼刀。前轮向前收，两侧主轮横向收入翼根。内侧舱门先让开轮胎，放轮结束时又回到机腹。歼-12 在当前机队里是 AI 机，可以用试验页检查它的机构与损伤。

| 进气口、风挡和机号 | 翼刀和翼根 |
| --- | --- |
| ![歼-12 前机身](media/nanchang-nose-145.webp)<br>*图 7　歼-12 以银色 145 号为外观基准，进气锥位于中央。* | ![歼-12 外翼上表面](media/nanchang-wing-fence.webp)<br>*图 8　翼刀沿上翼面延伸，根部随翼型起伏。* |
| ![进气道轴向观察](media/nanchang-inlet.webp)<br>*图 9　沿进气道中心线观察唇口和中央锥的相对位置。* | ![尾段](media/nanchang-aft.webp)<br>*图 10　从后方看单发喷口、垂尾和平尾的间距。* |
| ![前轮折叠过程中](media/nanchang-travel.webp)<br>*图 11　前支柱折叠中途，轮胎正在通过舱口。* | ![主轮在舱门之间穿过](media/nanchang-gear.webp)<br>*图 12　两侧主轮和门板的收放间隙。* |
| ![俯视](media/nanchang-top.webp)<br>*图 13　俯视检查主翼与平尾的前后位置和后掠角。* | ![侧前方](media/nanchang-three-quarter.webp)<br>*图 14　侧前方能同时看到短机身、风挡和翼根。* |
| ![混编中的歼-12](media/nanchang-flight.webp)<br>*图 15　混合编队里，由 AI 驾驶的歼-12 跟随飞行。* | ![半透明机身下的舱段](media/nanchang-report.webp)<br>*图 16　透明外壳下可以观察舱段和内部部件。* |

### 不同原型机的证据

[南京航空航天馆](https://njhkhtg.nuaa.edu.cn/2023/0805/c18250a316764/page.htm)介绍了各架原型机的去向。[实机照片集](https://www.twz.com/37417/the-shenyang-j-12-is-the-lightweight-chinese-fighter-youve-probably-never-heard-of)和[战争雷霆论坛的提案附图](https://forum.warthunder.com/t/guerrilla-teams-j-12-j-12i-in-the-sky/33927)里能看出不同的进气结构。游戏以银色 145 号展机为主要外观依据，采用中央锥、弧形整体风挡、后翻舱盖和斜置垂尾。白色 03 号照片里可以看到不同的竖隔板。北京的 [01 号机腹照片](https://commons.wikimedia.org/wiki/File%3AChinese_Air_Force_Fightere_Jet%2C_Beijing_Aviation_Museum_%2826382557662%29.jpg)只能辅助看翼缘和机腹。下方探管、翼刀截面和轮架行程分别参考不同架次，仍属拟合。没有找到可核验的同型 DCS 实装机。战雷资料是玩家提案，未当作游戏内的已验证模型。

用[公开尺寸](https://rfb.ln.gov.cn/rfb/rfzs/AC91BF8A429446108B4FB9593A0204CC/index.shtml)约束机身和翼展。游戏把 10.66 米量在进气唇和喷口之间，另计前伸探管。三视示意、侧视和馆藏机的批次有差异。下图把手工量出的稀疏参照点连起来，用相同标尺叠到收轮状态的正交投影上。面积重合率取交集面积与并集面积之比。包括模型的探管等小突出物，参照线没有描入这些部分。

| 对照机位 | 调整前 | 调整后 |
| --- | ---: | ---: |
| 侧视 | 86.6% | 90.7% |
| 俯视 | 66.2% | 90.7% |
| 正视 | 79.3% | 78.5% |

改动主要把主翼和平尾向前移，并调整平尾的后掠。正视略有退步。图上能看到机身上缘、垂尾高度和翼尖仍有偏差。翼展继续用 7.192 米，避免为了对齐示意图的翼尖而单独拉长横轴。比例结果只反映与这组读数的接近程度。

![歼-12 实际收轮外形与三视示意的差异](media/nanchang-orthographic.png)

*图 17　收轮状态的三向正投影。蓝色为模型轮廓，橙色为稀疏参考线。*

### 收放与受载

外壳射线从十个方向检查闭合姿态。另以 1,129 个状态检查从收起到放下、再收起的全过程。第一轮发现折叠轮胎会碰内舱门，前支柱还会穿进座椅靠背下方。改用纵向主轮耳轴、独立轮叉、前轮斜支柱和延迟打开的内侧门后，复查中没有轮胎穿舱门、轮胎穿机体或支柱碰座椅的交线。双向检查保留 40 组候选，涉及轮轴与轴套、滑动筒、舱门周缘以及完全关闭时的两扇门接缝。刚性三角面取样没有覆盖相邻物理步之间的全部位置和着色器形变。

在 `movement.gd` 生成 241 个姿态后，运行 `tools/model_guard.py J-12` 和 `tools/actuator_audit.py J-12`。随后按[活动件验证流程](model-verification.md)运行 `gear_sweep.gd` 和 `tools/crossing.py J-12 sweep --only "gear swing,oleo,wheel,inner leaf,hinged door,runway lens"`。前后两组分站同时更新了飞行受载和接触计算。翼刀采用单独几何，随外翼变形和分离，未单独求解翼刀边界层。

## 活动件复核记录

- F-15C 的机背减速板采用拱形蒙皮、卷边、内侧加强筋、双铰座与单个伸缩作动筒。对照 [Chris Boehlein 的 F-15C 特写](https://www.clubhyper.com/reference/f15cspeedbrake/F-15_SpeedBrake.htm)与[千岁基地拍摄的同系列不同结构](https://note.com/yabugoku/n/n287438e85415)。采用有筋版本，曲率、肋数、支点、槽口及 45° 行程为游戏拟合，未核对具体尾号。碰撞面跟随转轴，冲量仍由中央机体承担，减速板尚无独立断裂编号。
- 两侧进气口参考[同系列飞行中的进气口动作](https://www.twz.com/f-15-eagles-tilting-air-intakes-showcased-in-awesome-video)。口框、入口内壁、旁通格栅一起转动，后段固定。迎角、动压、转速、各自液压和损伤决定模拟位移。固定段的伸缩接缝、压力响应和行程为近似。动力表已经反映装机推力，不再叠加推力增益。
- MiG-29A 主轮舱的轮胎与斜撑有不同的收纳空间。前后盖板与固定翼根共用连续截面。F-20 与 F-5A 保持放轮轮轴位置，调整折叠支点和收纳时的支柱行程。歼-7G 使用机腹截面与机翼下表面的过渡曲线。歼-12 调整上方空速管固定端。轮舱内衬和舱门截面为配合现有机体的拟合。
- 737-800 保留收起后外侧轮毂可见的布置，参照[起落架系统图与实拍](https://static1.1.sqspcdn.com/static/f/1003521/25183824/1405303299463/B_NG-Landing_Gear.pdf#page=2)。两扇前轮舱门沿左右铰轴对开，主轮舱口的圆形密封圈与外侧支柱盖板分开。收放铰点与门角为游戏几何估计。

## 从侧影到蒙皮接缝

| 机体 | 对照图与修订 |
| --- | --- |
| F-20 | 对照 [82-0062 空中侧照](https://commons.wikimedia.org/wiki/File%3AF-20_flying.jpg)，重新做垂尾根部前开口、卷边和内壁。检查鼻侧字样与尾号，保持前机身防眩涂层的边界。开口深度与内部连接属于外观拟合。 |
| F-5A | 先看[战雷的 F-5A](https://wiki.warthunder.com/unit/f-5a)。[DCS 的 F-5E](https://www.digitalcombatsimulator.com/en/products/planes/f-5e_flaming_cliffs/) 属于后续型号，只作同系列的动作参照。再以 [130 号机侧面](https://commons.wikimedia.org/wiki/File%3ANorthrop_F-5A_Freedom_Fighter_%E2%80%98130%E2%80%99_%2844321288314%29.jpg)复核前机身和进气口。去掉机身外侧的凸环，保留内框。 |
| 歼-7G | [战雷的歼-7E](https://wiki.warthunder.com/unit/j_7e)可以对照双三角翼。风挡、后机身和涂装另据[歼-7G 照片](https://mil.news.sina.com.cn/2005-04-27/1616283959.html)和 [E/G 系列图集](https://photo.sina.cn/album_8_60922_32284.htm?ch=8)检查。收窄并上移侧方内管，进气口第一框改成贴合内外壁的薄环，主轮舱上方的加强框和纵梁绕开收纳空间。 |
| 737-800 | 按[福州航空 B-1348 实拍](https://commons.wikimedia.org/wiki/File%3A20240420_Boeing_737-8AL%28WL%29_of_Fuzhou_Airlines_%28B-1348%29_at_CGO_01.jpg)检查涂装，以[同系列发动机近照](https://commons.wikimedia.org/wiki/File%3ACFM_International_CFM56-7B24E_engine_mounted_on_Qantas_%28VH-XZP%29_Boeing_737-838%28WL%29_01.jpg)对照下唇和内壁。风扇罩分缝、下缘锁扣和内侧小翼分别建模。锁扣位置和进气口过渡曲线采用拟合。 |

此前，金属管一样的凸环压在歼-7G 蒙皮上。计算环境遮蔽时，接缝恰好挡住一排顶点，渲染插值又把阴影铺到了相邻的钣金上。现在接缝位置按机身纵向站位映射，细小凹陷、粗糙度和紧固件反射由材质表达。轮舱盖、真正的进气唇口和舱内骨架仍有厚度。

F-15C 的活动罩向后上方转动时，前框下角会先靠近固定风挡。检查发现活动框、压条与侧壁在刚开启时接触。调整前框倾斜、锁钩余量和固定侧壁上沿后，537 个开合样本中，正向、反向及活动件互查均未发现穿越。内外视角另外对比了 610 个姿态。这个结果只覆盖所测网格、行程和精度。

| 虎鲨的转弯 | 福州航空进近 |
| --- | --- |
| ![云层上方转弯的 F-20，翼尖挂载和座舱都在画面中](../native/gallery/tiger-turn.webp)<br>*图 18　从右前方看 F-20，留意进气道、机翼与后机身交界处的高光。* | ![福州航空 737-800 在黎明飞过跑道入口](../native/gallery/boeing-gear.webp)<br>*图 19　放轮的 737-800，主轮、吊舱与翼下整流罩分处不同高度。* |
