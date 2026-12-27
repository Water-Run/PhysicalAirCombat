# 飞行百科资料与模拟边界

从「手册」搜索中英文名称、机型编号或设备型号。机体页分概览、机体、发动机、雷达和救生，带箭头的设备名称可以打开独立词条。示意图中的滑块只改变原理图，飞机本身由仿真驱动。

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
