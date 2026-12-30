# 飞行百科资料与模拟边界

[新版图鉴操作与实拍来源](handbook30.md)　·　[机场和机坪](scenery30.md#机场和图鉴)　·　[语言设置](language30.md)

## 从飞行计划进入手册

打开「手册」，卷首页左侧是当前计划机型的照片，右侧是机型简介和机场入口。点照片或「阅读机型条目」翻到正文。向下滚动，可按装机型号查设备，也可从「飞行原理」开始读。操纵速查与暂停时的操纵指南使用同一张按键表。

目录分成「模型」与「知识」。模型包括飞机、挂载和有独立三维外形的设备。知识包括飞行原理、仪表、系统、操作与机场。搜索接受型号、译名、外文、别名和沿革中的年份。目录可以整体收起，各分类也能分别折叠。查资料、放大照片和试算都不会更改飞行计划。

点右上角的「收藏」可保存一篇条目。「最近」保留最近阅读的 32 篇。两者存放在本机 `user://handbook.cfg`，不保存搜索文字。点「返回上页」可以回到刚读过的地方。Esc 先收起放大的照片、三维检视或独立图表，再返回前一个条目。

## 两种阅读方式

**模型条目**先给出外形、历史和主要数据。机型页用实拍照片，图下注明对象、作者与许可。照片来源和许可条款可单独打开，链形按钮可复制原始标题、出处、授权和图像处理说明。照片中的个体与模拟涂装可能不同。例如，三叉戟 1E 的照片是馆藏机，模型采用 256 号涂装。歼-7G 页标为「近型实拍」，照片中是斯里兰卡空军的 F-7GS。照片缺失时显示带说明的模拟轮廓。各图的具体来源与条款见[飞机照片授权记录](aircraft-photographs.md)。

「三维检视」打开独立展台。拖动旋转，滚轮或双指缩放，双击或点「复位」还原。正侧、正前、俯视和仰视便于检查进气、机翼和起落架。也可以从正文上方直接进入「参数」「发动机」等分栏，保留模型和读数的对照。「返回正文」可以回到刚才读到的位置。

**知识条目**把原理、沿革、模拟观察与适用范围排成连续正文。图解和参阅条目放在旁栏，窄屏改为上下排列。副翼等词条的滑块只影响图解。机场以项目航图为主，保留跑道选择、航图和带署名的照片。

「机体」里的尺寸、质量和推力取自当前机型数据。带箭头的数值可进入具体设备或相关原理。「挂载」从装配表读取可用型号、挂点和质量。单件展品的「适用机型」可反查所装机体和站位。可选组合还受左右联动、批次和配置约束。发动机的「转子」可以手动转动或慢转，展示转子相对机匣的位置，各转子组按同一角度转动，不能据此读取飞行时的 N1、N2。

「试算」改变海拔、真空速、内油和法向载荷。使用配置页的发动机性能表、标准大气和无外挂阻力估算。动压为 ½ρV²，所需升力系数为 nW/(qS)。剩余功率除以实际重量，超出参考升力范围时不报告这一项。总温按空气定压比热 1004.5 J/(kg·K) 估计，代表气流绝热减速的温度上限，不能代替蒙皮测温。试算忽略瞬态、配平阻力和实际受损几何。

## 复做接地试验

在「手册 → 计划机型 → 接地」设真空速、下沉、内油和起落架。每次点「开始试验」都会建立独立的飞行实例，不会向当前飞行计划写入试验参数。固定初始条件为离地 6 m、抬头 4°、晴空、无外挂。用相同速度和内油重复试验，只改一项，比较本次和上次。

- 试验持续 2 秒，共 960 个物理步。每 12 步记录一次各轮支撑力之和，加上初始点共 81 个样本。指向或触碰曲线可读两次试验在同一时刻的总轮载，单位为 kN。首次测到轮载的时刻不等于精确接触时刻，采样可能漏过很短的尖峰。
- 座舱峰值使用乘员记录的最大正过载，最高胎温取采样时各轮温度的最大值。完整度和断链数来自试验末步的结构计算。断链数是失效连接数量，不能直接换算成损失面积。
- 「看原机」与「看试验后」切换同一视角下的姿态、活动件和结构场。只展示仍与机体相连的部分，完全解体后保留原机供对照。要追踪飞出的残片或精查碰撞时刻，请用顶部「测试」和架次回放。
- 在试验中按「停止试验」或切到其他章节，会放弃这一次尚未完成的测量。原机外观和结构场会还原。手册只临时保留最近两次完整测量，关闭程序后不保留试验档案。

## 副油箱与挂点

机型的「挂载」页和挂载的「适用机型」页共用装配表。普通挂架、中线与独立左右翼箱分别登记，站号沿用原有配置。机型和展品入口按已安装资源筛选。配置页、模板与飞行计划的实际用法见[飞行速查](quick-flight.md)。

「充填」页中，空箱质量和可用外油取自当前飞行服务。合计质量为箱体质量加上按充填比例折算的外油质量。青色表示外油，剖面以水平圆筒等效。设无量纲液位为 h，底部取 −1，顶部取 1，圆弓形面积分数为 (acos(−h) + h√(1−h²)) / π。展示时反算对应液位，未模拟俯仰和加速度造成的自由液面晃动。

飞行与回放的「透明结构」按每只在架油箱的剩余燃油与容量更新剖面。输油时管路发绿光，发生外漏时显示橙色标记。具体流量看「战斗 → 副油箱」。外形阻力采用当前服务返回的外挂阻力系数，同一套油箱的充填变化会改变质量，空箱仍有阻力。旧服务缺少独立阻力数据时，性能卡只按未计外油的外挂质量估算。

歼-10A 的中线和翼下油箱分别按 800 L 与 1600 L 拟合，分开登记。雷达和零零型救生座椅采用游戏中的类别与参数。展示中的安装空间、转动和试验读数都不构成对实机具体批次的鉴定。

## 资料来源

- 操纵面、飞行原理、仪表和系统的文字与示意图按项目自行编写。原理核对参见 FAA 的[飞行操纵](https://www.faa.gov/sites/faa.gov/files/08_phak_ch6.pdf)、[机载系统](https://www.faa.gov/sites/faa.gov/files/09_phak_ch7.pdf)、[仪表](https://www.faa.gov/sites/faa.gov/files/10_phak_ch8.pdf)与[航空知识手册](https://www.faa.gov/sites/faa.gov/files/pilots/pilot_handbook.pdf)。涡扇的内外涵道对照 [NASA Glenn](https://www.grc.nasa.gov/WWW/K-12/VirtualAero/BottleRocket/airplane/aturbf.html)，气象雷达对照 [NWS 雷达说明](https://www.weather.gov/mkx/using-radar)。
- F-14 的扰流板、全动平尾与后掠关系对应 [NAVAIR 01-F14AAD-1 的横向操纵和扰流板章节](https://cart.squadronnostalgia.com/wp-content/uploads/2024/02/F-14-NATOPS.pdf#page=185)。图示简化了调度、襟翼和直接升力控制。机型用于说明原理。
- F-15C 的设备按 [USAF 雷达改装资料](https://www.saffm.hq.af.mil/Portals/84/documents/FY07/AFD-070315-008.pdf?ver=2016-08-22-120816-473#page=90)和 [Robins 空军基地救生设备介绍](https://www.robins.af.mil/News/Article-Display/Article/378302/f-15-egress-shop-ensures-pilots-land-safely/)核对。APG-63 系列的不同改型并未分别建模。
- 米格-29A 对照[美国空军国家博物馆资料](https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/197174/mikoyan-gurevich-mig-29a/)与 [GAF T.O. 1F-MIG29-1 的 K-36DM 章节](https://www.airwar.ru/other/manuals/%5Baviation%5D%20-%20%5Bmanuals%5D%20-%20MiG-29%20Flight%20Manual.pdf#page=111)。
- F-20 参考[原型机航电资料](https://www.joebaugher.com/usaf_fighters/f5_51.html)和 [Dziennik Zbrojny 的机型考证](https://dziennikzbrojny.pl/artykuly/art%2C6%2C26%2C7787%2Clotnictwo%2Csamoloty-po-1945-r%2Cnorthrop-f-20-tigershark)。座椅仅作方案参考。F-5A 的基本航电参考 [FAS 历史资料](https://man.fas.org/dod-101/sys/ac/f-5.htm)。
- 歼-7G 雷达参考[机型发展资料](https://capssindia.org/wp-content/uploads/2022/09/Vishal-Nigam-2.pdf#page=26)，使用项目已有的 KLJ-6E 配置。座椅标明为类型拟合，具体批次未核实。歼-12 参考[南京航空航天大学航空航天馆](https://njhkhtg.nuaa.edu.cn/2023/0805/c18250a316764/page.htm)与[中国新闻网](https://www.chinanews.com/gn/news/2009/12-14/2016927.shtml)。

本文献仅作比对。游戏不含上述手册的扫描页或外部模型。尺寸、质量、翼面、推力、座椅质量、离轨速度和助推时间来自本项目的模型表或拟合值。示意图不按比例绘制，不能作为现实中的驾驶、维护或救生依据。

## 座椅试验

ACES II 的低速对照采用 [美国空军《TAC Attack》1985 年 2 月号图 3](https://www.acc.af.mil/Portals/92/Docs/ACC%20SAFETY/COMBAT%20EDGE/TAC85_02.pdf#page=7)。参考资料与本项目的计时起点和主伞展开判据存在差异。数字相近只能说明对应低速示例的顺序和时间量级吻合。K-36DM 参考上列德国空军资料的双稳定伞与延迟分离描述。其余座椅保留型号或批次不确定性。未对任何型号宣称真实救生包线认证。

构建并运行 `escape_profiles <项目根目录>`。每型分别检查静止跑道、低速平飞、高速平飞、高空延迟、近地大坡度五种工况。加 `--write` 可刷新手册的 `data/escape_trials.json`。表中升高量取触发前飞机参考点与乘员最高位置的高度差。伞降按投影面积、相对气流和当地空气密度积分，结果仅限游戏。

## 型号沿革与展台核对

机体、挂载和设备共用三维页面。左键或右键拖动、触屏拖动都能旋转，滚轮或双指缩放，双击复位。机型之间切换可保留标准、透明结构、材料应力或气动载荷视图。通过型号链接进入另一页后点「返回上页」，会恢复标签、视角、缩放和阅读位置。原理词条仍使用文字和可操作的示意图。

### 从展台读一架飞机的经历

打开一架飞机的正文，先看它为什么被研制出来，再看原型机、生产型和具体运营机队各自经历了什么。最后一段回到展台，说明这里选用的动力、外观或航电批次。需要对照外形时，点「三维检视」旋转模型。想连着阅读时，点「阅读」再选「历史」。从其他章节回来，分栏页会回到上次读到的位置。

19 型机体均提供简体中文、繁体中文和英文沿革。其余界面语言暂用英文沿革。机型名称仍遵循独立的名称和别名设置。搜索 `D-AIGO`、`RA-85684` 或 `9.12` 可以找到对应条目。手册中的实拍照片用于核对真机，以下三幅插图为模拟器中的飞行画面，便于对照。史料链接另列在下表。

![清晨云层上方的三架 F-15C](../native/gallery/eagle-formation.webp)

*图 1　F-15C 编队从云顶飞过。三架飞机都能看到双垂尾和并列的双喷口。图中的飞行地点与手册所述首批交付地点无关。*

读到“首飞”时，先确认是哪一架飞机。例如，歼-8I 的全天候型试飞与歼-8II 的研制有一段重叠。歼-7G 在 2004 年 11 月的报道则讲述首批接装部队的飞行。对照两架飞机的机鼻，可以看到它们都让进气口与雷达共用机头空间。后来采用两侧进气的歼-8II 改变了这种布局。

![侧转中的 145 号歼-12 改进原型机](../native/gallery/prototype-turn.webp)

*图 2　从斜上方观察歼-12，短翼刀在银色翼面上投下暗线。展台参照 145 号机的外观，图中的飞行由模拟器生成。*

歼-12 的资料还有一处分歧。南京航空航天大学馆藏说明把原型机首飞记为 1969 年 12 月 26 日，辽宁省公开资料和中国新闻网记为 1970 年 12 月 26 日。手册采用两者都能支持的小型机研制背景，另列改进型在 1975 年 7 月 1 日的试飞。馆藏说明将静力试验机计入六架试验机，其中五架用于试飞。

![阿尔罗萨航空图-154M 在跑道上方放下起落架](../native/gallery/tupolev-wheels.webp)

*图 3　图-154M 的两组主轮架在机翼下方展开，每组有三根轮轴。涂装参照 RA-85684，图中为模拟进近。*

### 机型史与设备来源

下表按机型列出主要时间依据，设备栏说明具体型号与项目构型的对应关系。座椅、发动机与雷达分项的补充资料见后文。

| 机型 | 机型沿革 | 动力与设备比对 |
| --- | --- | --- |
| F-20 | [美国空军寿命周期管理中心的原型机回顾](https://www.aflcmc.af.mil/NEWS/Article/3142483/this-week-in-aflcmc-history-august-29-september-4-2022/) | [F404 试车外观](https://commons.wikimedia.org/wiki/File%3AGE_F404_engine.jpg)、[APG-67 研制记录](https://saemobilus.sae.org/papers/apg-67-multimode-radar-development-program-841453)、[Stencel 座椅](https://ejectionsite.com/siiisseat.htm)。未能确定每架原型机的座椅配置。 |
| MiG-29A | [美国空军国家博物馆的研制背景](https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/197174/mikoyan-gurevich-mig-29a/)、[布拉格军事历史研究所的出口型号记录](https://www.vhu.cz/mikojan-gurjevic-mig-29-a/)、[产品编号对照](https://www.historic-aircraft-infoweb.de/media/files/version-der-mig-29.pdf#page=1)和[德国联邦国防军回顾](https://www.bundeswehr.de/de/meldungen/armee-der-einheit/mig-29-russische-jaeger-gesamtdeutscher-himmel-2961952) | [布拉格军事历史研究所的 RD-33](https://www.vhu.cz/exhibit/letecky-motor-klimov-rd-33/)、[RD-33 机匣外观](https://commons.wikimedia.org/wiki/File%3AKlimov_RD-33_turbofan_engine.JPG)、[K-36DM](https://www.ejectionsite.com/k36dmseat.htm)与[米格-29 公开手册](https://server.3rd-wing.net/public/Spider_/MiG-29_petit_manuel.pdf#page=7)。 |
| F-15C | [美国空军的 F-15 系列史](https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104501/f-15-eagle/level/f-15-eagle/)和[卢克空军基地的服役记录](https://www.luke.af.mil/About-Us/Fact-Sheets/Air-Park/) | [F100-PW-220 馆藏](https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/196437/USAFmuseum/pratt-whitney-f100-pw-220/)、[APG-63 机械扫描天线](https://www.radartutorial.eu/19.kartei/08.airborne/en/karte030.en.html)、[改型记录](https://www.ang.af.mil/Media/Article-Display/Article/436008/air-guard-rolls-out-new-radar-for-f-15/)和[ACES II 服役回顾](https://www.safety.af.mil/Portals/71/documents/Magazines/FSM/1980s/198208%20-%20FlyingSafetyMagazine.pdf#page=10)。 |
| 歼-7G | [中国军网的歼-7E 研制回顾](https://www.81.cn/kj_208559/9876715.html?big=fan)、[系列与出口构型图集](https://photo.81.cn/bqtk/2012-07/16/content_5573570_7.htm)和[歼-7G 接装报道](https://news.sohu.com/20041201/n223273267.shtml) | [歼-7E、G 与涡喷-13F](https://news.sohu.com/20041215/n223502035.shtml)。采用机头中央锥内的模拟安装空间和国产零零型座椅类别。 |
| 737-800 | [波音首飞公告](https://boeing.mediaroom.com/1997-07-31-Longest-Boeing-737-Makes-First-Flight)和[交付记录](https://boeing.mediaroom.com/1998-04-23-First-Boeing-Next-Generation-737-800-Goes-To-Hapag-Lloyd)、[福州航空首航日期](https://zx.fuzhou.gov.cn/zz/csfz/tpxw/202311/t20231113_4715699.htm) | [CFM56-7 取证记录](https://www.cfmaeroengines.com/press-articles/cfm56-7-jointly-certified-by-faa-and-dgac)。风扇、核心和排气锥均为展示用近似。 |
| F-5A | [YF-5A 馆藏](https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/196074/northrop-yf-5a-freedom-fighter/)和[美国空军寿命周期管理中心的 F-5E 回顾](https://www.aflcmc.af.mil/NEWS/Article-Display/Article/3476495/this-week-in-aflcmc-history-july-31-august-4-2023/) | [通用电气的 J85 发展回顾](https://www.geaerospace.com/news/articles/100-year-anniversary-product-technology/long-live-j85-ges-little-tough-guy)及[J85-GE-13C 近型展品](https://commons.wikimedia.org/wiki/File%3AGeneral_Electric_J85-GE-13C_at_the_RoCAF_Museum._10-3-2026_%2855300892827%29.jpg)。 |
| 歼-12 | [南京航空航天大学航空航天馆](https://njhkhtg.nuaa.edu.cn/2023/0805/c18250a316764/page.htm)、[辽宁省的改进型试飞记录](https://rfb.ln.gov.cn/rfb/rfzs/AC91BF8A429446108B4FB9593A0204CC/index.shtml)和[中国新闻网的研制回顾](https://www.chinanews.com/gn/news/2009/12-14/2016927.shtml) | [涡喷-6 系列馆藏说明](https://www.mike1927.com/show/20210907/2485.html)。未将系列资料当作特定批次的零件图。 |
| 歼-8I | [中国航空报的全天候型试飞与定型记录](https://www.thepaper.cn/newsDetail_forward_26951948)、[歼-8 与歼-8II 两次系列首飞](https://m.thepaper.cn/newsDetail_forward_30434425) | [人民网](https://military.people.com.cn/n/2014/0623/c1011-25184596.html)所述早期涡喷-7甲与项目的 WP7B 动力表分开标注。 |
| 歼-10A | [国防部的首飞、列装与公开表演回顾](https://www.mod.gov.cn/gfbw/gfjy_index/4861902.html)、[新华网的歼-10CE 交付报道](https://www.news.cn/mil/2022-03/11/c_1211604335.htm) | 手册选择早期单座 A 型。AL-31FN 及雷达拟合范围见下文。 |
| F-CK-1A | 汉翔的[安翔计划回顾](https://www.aidc.com.tw/tw/news20190529.asp)和[原型机、先导机及量产记录](https://www.aidc.com.tw/tw/military/idf) | [空军的翔展项目简介](https://air.mnd.gov.tw/TW/Weapon/Weapon_Detail.aspx?CID=55&ID=89)。展台按早期单座型组织资料，1435 为外观标识。 |
| A340-313 | [空客 A330 与 A340 机族资料](https://www.airbus.com/sites/g/files/jlcbta136/files/2021-07/eads-ipo-en.pdf#page=71)、[CFM 国际的汉莎运营记录](https://www.cfmaeroengines.com/press-articles/lufthansa-cfm56-5c-engine-achieves-100000-flight-hours)和 [EASA 型号合格证第 26 页](https://www.easa.europa.eu/en/downloads/19823/en#page=26) | 1993 年为汉莎 A340 系列投入运营的年份，1995 年为 -313 获批的年份。涂装另据[汉莎新版视觉设计](https://newsroom.lufthansagroup.com/en/heritage-meets-the-future-lufthansa-presents-a-new-brand-design/)及 [D-AIGO 实机照片](https://commons.wikimedia.org/wiki/File%3ALufthansa%2C_D-AIGO%2C_Airbus_A340-313_%2853212374837%29.jpg)。 |
| 三叉戟 1E | [BAE Systems 厂史](https://heritage.baesystems.com/page/hawker-siddeley-hs121-trident)、[256 号和 AP-ATL 的机籍对照](https://www.planespotters.net/airframe/hawker-siddeley-trident-1-256-peoples-liberation-army-air-force-chinese-air-force/rmd7kg)、[人民网的相关记录](https://dangshi.people.com.cn/n/2014/0225/c85037-24456924.html) | 1C 的首飞、1E 的出口和 3B 的助推发动机分属不同构型。 |
| 图-154M | 俄罗斯国家技术集团的[研制与定期航班回顾](https://www.rostec.ru/media/news/tu-154-sovershil-posledniy-passazhirskiy-polet-v-rossii/)及[改型记录](https://rostec.ru/media/news/aleksandr-shengardt-i-ego-tu-154/)、[塔斯社的伊日马着陆记录](https://tass.ru/info/6766495) | [托尔马切沃机场馆藏名录](https://tolmachevo.ru/mediacenter/news/425257/)区分 RA-85684 与同馆另一架图-154M。[联合发动机集团装机试飞](https://www.uecrus.com/about/structure/ao-odk-aviadvigatel/history/1953-1982/)和[量产记录](https://www.uecrus.com/about/structure/pao-odk-saturn/history/1981-1996/)对应 D-30KU-154 系列。 |

设备模型在本地用几何曲面、剖面和紧固件生成。用于比对的授权照片另行署名。机匣、导轨和机箱为辨识性外形，叶片数量、级数、内部管线和座椅附件均有简化。发动机静推力、涵道比及慢车百分比从与飞行相同的涡轮表生成。雷达显示的是安装包围盒及模拟方位运动，座椅显示当前救生模型和试验中的实际读数。挂载质量来自配置服务，全长来自展品边界，训练载荷为通用模型。系列史和光电演示的来源与限制见[物理世界设计](physical-world.md)。

回归时运行 `--guide-qa`、`--wiki-qa` 和 `--exhibits-qa`，再复核触屏模式。逐一检查模型的三个显示模式、内构、旋转缩放复位、相关设备、扫描极限及试验组，确认试飞配置未改变。手册页不触发发射、弹射或真机操纵。

### 原理词条的史料

- 早期滑翔试验与测力天平见 NASA 的[风洞模型记录](https://www1.grc.nasa.gov/beginners-guide-to-aeronautics/wind-tunnel-models/)和[无动力飞行回顾](https://www.nasa.gov/aeronautics/aeronautics-stem/bga/unpowered-aircraft-1900-1902/)。数字电传操纵见[德莱顿 F-8 项目记录](https://www.nasa.gov/news-release/nasa-dryden-flight-research-center-news-room-news-releases-nasa-dryden-recognized-for-fly-by-wire-development/)。跨声速飞行见[第一代 X-1](https://www.nasa.gov/aeronautics/first-generation-x-1/)。
- 喷气动力、电子显示与材料变化分别参考 NASA 的[早期喷气发动机](https://www.nasa.gov/special-projects-laboratory-early-jet-engines/)、[玻璃座舱](https://www.nasa.gov/image-article/nasa-contribution-glass-cockpits/)和[航空复合材料](https://www.nasa.gov/aeronautics/advanced-composites-coming-of-age-in-aviation-with-help-from-nasa/)。
- 地面天气雷达沿革见[美国国家气象局](https://www.weather.gov/about/radar)。雷暴试飞见 [NASA F-106B 试验](https://ntrs.nasa.gov/citations/19830025567)。史料中的地面雷达和试验飞机与机载设备分开说明。


## 新增设备的核对材料

安装目录中须有对应外形及机型配置才会出现机体入口。下表记录型号和展台的比对资料，并不表示这些机型已开放驾驶。手册中的代码保留参数表原标识。展台管线、外壳分段与叶列是本项目自行绘制的简化结构，外形建模未使用外部游戏模型。

| 机型与展台 | 来源和适用范围 |
| --- | --- |
| 歼-8I · 涡喷-7 系列 | [歼-8 发展回顾](https://www.thepaper.cn/newsDetail_forward_26951948)记录了全天候型试飞和歼-8II 进气形式的变化。[南航航空航天馆](https://njhkhtg.nuaa.edu.cn/2023/0805/c18251a316773/page.htm)用于比对系列结构。[人民网资料](https://military.people.com.cn/n/2014/0623/c1011-25184596.html)称早期型号使用涡喷-7甲，游戏沿用动力表的 `WP7B`，未将其作为特定批次的鉴定结论。 |
| 歼-10A · AL-31FN | [国家国防科技工业局首飞回顾](https://www.sastind.gov.cn/n10086200/n10086344/c10181430/content.html)与[俄文发动机报道](https://www.kommersant.ru/doc/833115)分别核对原型机时间和附件传动装置位置。 |
| F-CK-1A · TFE1042-70 | 汉翔的[经国号发展记录](https://www.aidc.com.tw/tw/military/idf)、[发动机资料](https://www.aidc.com.tw/tw/engine/tfe1042)及[霍尼韦尔 F125](https://www.honeywellaerospace.com/us/en/products-and-services/products/power-and-propulsion/engines/turbofan-engines/f125-turbofan-engine)。汉翔所列 41.1 kN 与当前模型表 41.4 kN 分开显示。 |
| A340-313 · CFM56-5C4 | [EASA 机型数据表](https://www.easa.europa.eu/en/downloads/19823/en#page=32)、[EASA 发动机数据表第 11 页](https://www.easa.europa.eu/en/downloads/7797/en#page=11)及 [CFM 国际的汉莎航空运营回顾](https://www.cfmaeroengines.com/press-articles/lufthansa-cfm56-5c-engine-achieves-100000-flight-hours)。2.622 m 为法兰间距，展品另含尾部混合器与排气锥。 |
| B-52H · TF33-P-3 | [美国空军机型表](https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104465/b-52-stratofortress/)、[廷克基地回顾](https://www.tinker.af.mil/News/Article-Display/Article/845791/tf33-still-powering-aircraft-after-54-years/)和[换发历史](https://www.aflcmc.af.mil/News/Article-Display/Article/2090666/history-in-two-new-power-for-an-old-soldierre-engining-the-b-52-stratofortress/)。仅按 TF33 动力批次展示。 |
| 三叉戟 1E · 斯贝 511-5 | [BAE Systems Heritage](https://heritage.baesystems.com/page/hawker-siddeley-hs121-trident)核对三发家族和 1E 与 3B 的区别。[256 号机档案](https://www.planespotters.net/airframe/hawker-siddeley-trident-1-256-peoples-liberation-army-air-force-chinese-air-force/rmd7kg)、[1E 动力资料](https://alexoloughlin.org/the-hawker-siddeley-hs121-trident.html)和[英国皇家空军博物馆的同系列 505-5 馆藏](https://www.rafmuseum.org.uk/research/collections/engine-rolls-royce-r-b-163-spey-505-5/)分开引用。附件按系列外观估计。 |

## 回归方法

全机队安装后，可在项目根目录运行 `godot --headless --path native --audio-driver Dummy -s res://tests/aircraft_history.gd -- --qa`。它依次打开 13 型手册，用简体中文、繁体中文和英文检查两种宽度，核对照片归属、图注、完整段落、滚动到底、返回位置和连续阅读。测试使用独立展台，不读写用户飞行记录。

在隔离用户数据目录中使用原生图形后端执行 `--qa --offline`。下列参数每次追加一项，检查退出码、完整日志和输出图片。

- `--reader-qa` 检查手册首页、模型和原理筛选、收藏与最近、连续阅读、缩放与复位、试算保存、挂点反查和跨页回退。加 `--mobile` 时按 1300 × 740 的逻辑画布复核。
- `--guide-qa` 逐架检查原生视口首帧、显示模式和机型数据。只改速度时复查动压变化与质量不变，只改内油时复查质量变化与动压不变。
- `--equipment-qa` 独立构造设备展台，检查几何边界、转子和参考资料，确认未建模的发动机有文本回退。单独的设备展台验收不代表整机已可驾驶。
- `--wiki-qa`、`--exhibits-qa`、`--airfields-qa` 依次遍历已安装的原理与设备、挂载和机场。检查雷达左右极限、设备内构、光学演示能量收支、段落高度、航图图层和跨跑道切换。
- `--landing-qa` 对每架已安装机型分别用 1.5 和 9 m/s 下沉，检查两组测量的初始质量相同、时标一致、轮载曲线不同。另测收轮、改油量和初速，核对停止、切页和恢复原机都不影响原计划。
- `--firebird-ui-qa` 从实际选择器进入歼-10A 的计划、组件、配置、测试和手册，核对机型与别名搜索、设备返回、座舱、鸭翼检查及回放。
- `--tank-qa` 检查歼-10A 的共用挂点，追加 `--tank-eagle` 检查 F-15C 的独立翼箱。两项均覆盖飞行、逐箱剖面、暂停页、仅抛油箱和回放前后跳转。需要配套的飞行库、挂架和展品文件。使用 `--headless --script res://tests/loadout_ui.gd -- --qa` 可单独核对五机配置、模板、燃油质量和阻力。
