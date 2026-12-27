# 飞行百科资料与模拟边界

从「手册」搜索中英文名称、机型编号或设备型号。机体页分概览、机体、发动机、雷达、救生和历史，带箭头的设备名称可以打开独立词条。示意图中的滑块只改变原理图，飞机本身由仿真驱动。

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

机体、挂载和设备共用三维页面。左键或右键拖动、触屏拖动都能旋转，滚轮或双指缩放，双击复位。机型之间切换保留标准、白模、几何面或透明结构。通过型号链接进入另一页后点「返回上页」，会恢复标签、视角、缩放和阅读位置。原理词条仍使用文字和可操作的示意图。

| 机型 | 机型沿革 | 动力与设备比对 |
| --- | --- | --- |
| F-20 | [美国空军寿命周期管理中心的原型机回顾](https://www.aflcmc.af.mil/NEWS/Article/3142483/this-week-in-aflcmc-history-august-29-september-4-2022/) | [F404 试车外观](https://commons.wikimedia.org/wiki/File%3AGE_F404_engine.jpg)、[APG-67 研制记录](https://saemobilus.sae.org/papers/apg-67-multimode-radar-development-program-841453)、[Stencel 座椅](https://ejectionsite.com/siiisseat.htm)。未能确定每架原型机的座椅配置。 |
| MiG-29A | [德国联邦国防军回顾](https://www.bundeswehr.de/de/meldungen/armee-der-einheit/mig-29-russische-jaeger-gesamtdeutscher-himmel-2961952) | [布拉格军事历史研究所的 RD-33](https://www.vhu.cz/exhibit/letecky-motor-klimov-rd-33/)、[RD-33 机匣外观](https://commons.wikimedia.org/wiki/File%3AKlimov_RD-33_turbofan_engine.JPG)、[K-36DM](https://www.ejectionsite.com/k36dmseat.htm)与[米格-29 公开手册](https://server.3rd-wing.net/public/Spider_/MiG-29_petit_manuel.pdf#page=7)。 |
| F-15C | [卢克空军基地的服役记录](https://www.luke.af.mil/About-Us/Fact-Sheets/Air-Park/) | [F100-PW-220 馆藏](https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/196437/USAFmuseum/pratt-whitney-f100-pw-220/)、[APG-63 机械扫描天线](https://www.radartutorial.eu/19.kartei/08.airborne/en/karte030.en.html)、[改型记录](https://www.ang.af.mil/Media/Article-Display/Article/436008/air-guard-rolls-out-new-radar-for-f-15/)和[ACES II 服役回顾](https://www.safety.af.mil/Portals/71/documents/Magazines/FSM/1980s/198208%20-%20FlyingSafetyMagazine.pdf#page=10)。 |
| 歼-7G | [歼-7G 接装报道](https://news.sohu.com/20041201/n223273267.shtml) | [歼-7E、G 与涡喷-13F](https://news.sohu.com/20041215/n223502035.shtml)。采用机头中央锥内的模拟安装空间和国产零零型座椅类别。 |
| 737-800 | [波音首飞公告](https://boeing.mediaroom.com/1997-07-31-Longest-Boeing-737-Makes-First-Flight)和[交付记录](https://boeing.mediaroom.com/1998-04-23-First-Boeing-Next-Generation-737-800-Goes-To-Hapag-Lloyd) | [CFM56-7 取证记录](https://www.cfmaeroengines.com/press-articles/cfm56-7-jointly-certified-by-faa-and-dgac)。风扇、核心和排气锥均为展示用近似。 |
| F-5A | [YF-5A 馆藏](https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/196074/northrop-yf-5a-freedom-fighter/) | [通用电气的 J85 发展回顾](https://www.geaerospace.com/news/articles/100-year-anniversary-product-technology/long-live-j85-ges-little-tough-guy)及[J85-GE-13C 近型展品](https://commons.wikimedia.org/wiki/File%3AGeneral_Electric_J85-GE-13C_at_the_RoCAF_Museum._10-3-2026_%2855300892827%29.jpg)。 |
| 歼-12 | [南京航空航天大学航空航天馆](https://njhkhtg.nuaa.edu.cn/2023/0805/c18250a316764/page.htm) | [涡喷-6 系列馆藏说明](https://www.mike1927.com/show/20210907/2485.html)。未将系列资料当作特定批次的零件图。 |

设备模型在本地用几何曲面、剖面和紧固件生成。网上的照片仅用于比对。机匣、导轨和机箱为辨识性外形，叶片数量、级数、内部管线和座椅附件均有简化。发动机静推力、涵道比及慢车百分比从与飞行相同的涡轮表生成。雷达显示的是安装包围盒及模拟方位运动，座椅显示当前救生模型和试验中的实际读数。挂载质量来自配置服务，全长来自展品边界，训练载荷为通用模型。系列史和光电演示的来源与限制见[物理世界设计](physical-world.md)。

回归时运行 `--guide-qa`、`--wiki-qa` 和 `--exhibits-qa`，再复核触屏模式。逐一检查模型的三个显示模式、内构、旋转缩放复位、相关设备、扫描极限及试验组，确认试飞配置未改变。手册页不触发发射、弹射或真机操纵。

### 原理词条的史料

- 早期滑翔试验与测力天平见 NASA 的[风洞模型记录](https://www1.grc.nasa.gov/beginners-guide-to-aeronautics/wind-tunnel-models/)和[无动力飞行回顾](https://www.nasa.gov/aeronautics/aeronautics-stem/bga/unpowered-aircraft-1900-1902/)。数字电传操纵见[德莱顿 F-8 项目记录](https://www.nasa.gov/news-release/nasa-dryden-flight-research-center-news-room-news-releases-nasa-dryden-recognized-for-fly-by-wire-development/)。跨声速飞行见[第一代 X-1](https://www.nasa.gov/aeronautics/first-generation-x-1/)。
- 喷气动力、电子显示与材料变化分别参考 NASA 的[早期喷气发动机](https://www.nasa.gov/special-projects-laboratory-early-jet-engines/)、[玻璃座舱](https://www.nasa.gov/image-article/nasa-contribution-glass-cockpits/)和[航空复合材料](https://www.nasa.gov/aeronautics/advanced-composites-coming-of-age-in-aviation-with-help-from-nasa/)。
- 地面天气雷达沿革见[美国国家气象局](https://www.weather.gov/about/radar)。雷暴试飞见 [NASA F-106B 试验](https://ntrs.nasa.gov/citations/19830025567)。史料中的地面雷达和试验飞机与机载设备分开说明。
