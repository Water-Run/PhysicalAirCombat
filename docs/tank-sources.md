# 机内燃油、设备与安装位置的依据

对应 U1214 至 U1216、U1238、U1251。按[实际装机表](airframe-baseline.md)验收。与机型同名的[构型记录](../data/tank-plans.json)保存站位、分舱和转输方向。[实拍索引](aircraft-photographs.md)只用来核对能看见的轮廓。箱体截面、阀的流阻、泵径、设备支架、材料和安装间隙有大量拟合量。

## 三型容量的复核

所有体积都指公升。可用燃油质量按游戏用油密度 790 kg/m³ 换算。公布质量的条目直接使用原质量。闭合网格还要容纳膨胀余量，不能把壳体围成的总体积全部装成可用油。登记内油不包括任务选装的副油箱。下面是这一开发线选定的构型。

| 机型 | 采用值和计算 | 取舍 |
| --- | --- | --- |
| A340-313 | [EASA.A.015 第 28 版第 34 页](https://www.easa.europa.eu/en/downloads/19823/en#page=34)列出基本构型的可用油量。两翼 91,056，中央 41,468，配平 6,114，合计 138,638 L。按游戏密度可用 109,524.02 kg。 | 选择不装附加中央油箱的标准构型。表中 0.8 kg/L 时为 110,910 kg。不能把其他重量变型、附加油箱或不同密度混在一起。涂装编号也不足以确定实际装机构型。原 118,470 kg 未找到匹配依据。 |
| F-5A | [1964 年 12 月的 Flight International 同型剖面与特性表](https://www.scribd.com/document/140479473/F-5a-Deliveries-Fl-Intl-Dec-1964)、[机型资料汇编第 112 页](https://citeseerx.ist.psu.edu/document?doi=5efcf719d90931760d5e933c1964bb56350fe55d&repid=rep1&type=pdf#page=112)和 [J. Baugher 的单座型资料](https://www.joebaugher.com/usaf_fighters/f5_2.html)均指向 583 美制加仑。按 3.785411784 L/US gal 得 2,206.895 L，登记 1,743.447 kg。 | 图中有前后两个背部油囊、中央油囊和后油囊。按两路组合拟合连接。对照[特性表扫描本](https://www.scribd.com/document/1058733465/F-5A-B-Characteristics-Manual)时保留转录差异。单独核对 [F-5E](https://www.joebaugher.com/usaf_fighters/f5_25.html)，没有沿用其 677 美制加仑。原 2,015 kg 与 A 型资料不合。 |
| 歼-7G | [2004 年 12 月 15 日的歼-7G 技术数据](https://news.sohu.com/20041215/n223502035.shtml)直接列了机内燃油重量 1,926 kg。由此反算约 2,438 L。 | 暂用这一型号明确的二手数值。另一份[型号资料](https://www.redstar.gr/en/other/world-aviation/air-force-of-the-peoples-liberation-army-of-china/chengdu-aircraft-industry-company-caic/j-7g-multipurpose-fighter.html)写 2,385 kg，装备描述也有差异。[Jane’s 的 F-7M 条目](https://janes.migavia.com/chn/cac/j-7.html)中 2,385 的单位是升，型号也有差异。保留冲突，仍需国内 G 型手册或称量记录。原 2,400 kg 不再作为几何目标。 |

A340 的配平箱按左右平尾结构拆成两个镜像半箱，容量只计一次。配平机构带动整片平尾时，一起变换翼面和湿壁，再量间隙。左右半箱接在辅助供油回路。现阶段没有该架飞机的自动配平泵控制律，不能以[重量与平衡资料](https://theairlinepilots.com/forumarchive/concepts-procedures/weight-and-balance-airbus.pdf#page=51)中的飞行程序代替动力学计算。

## 逐型内构

引用的切面和翼肋均在模拟机机体坐标中重新布置。结构坐标按右、上、后排列，尺寸用米。实机资料不足以给出全部舱壁坐标。表中的“拟合”指用该机自己的座舱、隔框、起落架活动范围、进气道和发动机占位约束。

| 机型 | 资料可支持的范围 | 本轮取法与边界 |
| --- | --- | --- |
| 米格-29A | [GAF T.O. 1F-MIG29-1 图 1-18](https://www.airwar.ru/other/manuals/%5Baviation%5D%20-%20%5Bmanuals%5D%20-%20MiG-29%20Flight%20Manual.pdf#page=56)和[图 1-19](https://www.airwar.ru/other/manuals/%5Baviation%5D%20-%20%5Bmanuals%5D%20-%20MiG-29%20Flight%20Manual.pdf#page=58)有五个机身箱、两个翼根箱和分组转输顺序。手册对应德国接装构型。 | 1 号在座舱后，2 号供发动机，3 号与发动机外侧的两个 3A 分开。用受油舱腾出的空间控制转输阀。控制模型保留 1→2、3→1 和 3A→3 的路径。双吸口、蓄压器和两翼与机身回路之间仍有等效处理。[德军手册的油量表](https://jasonblair.net/wp-content/uploads/2015/06/MIG29-Flight-Manual-Pt-1.pdf#page=62)区分加满 4,300 L 与计划可用 3,899 L，后者扣除 7% 和 100 L 余油。表中 1、2、3、两只 3A、双翼合计依次为 650、900、1,800、300、650 L。当前 3,380 kg 是原机型的加满质量估计，舱间比例和 3 号箱内的液压储液罐仍需按该表核验。 |
| F-20 | [北罗普 NTM 1F-20A-1，1984 年 1 月 15 日，第 1 节](https://www.scribd.com/document/670027625/NTM-1F-20A-1-15-January-1984)明确为前组一个、后组四个机身软油囊。[研制沿革](https://www.joebaugher.com/usaf_fighters/f5_51.html)和[后续厂商数据](https://usaf-sig.org/index.php/references/downloads/4-technical-orders/38-type-specific/97-f-20-tigershark-northrop?download=586%3Anorthrop-f-20-tigershark#page=4)区分 677 美制加仑和 5,050 磅的不同构型。 | 早期内油保留 2,050 kg 的拟合。后组两个主囊、两个上层囊按双侧进气和背部空间布置。自动顺序先用后组 1,500 磅，再两组同时供油，后组剩 150 磅时优先用前组。按共同阶段各供一半、部分装油按已从满油消耗估算。省略告警延时和手动阀，前组耗尽时允许取剩余后组油。 |
| F-5A | 见上面的同期剖面。 | 机身和背脊使用两个相交的截面系列，油囊上、下层以弯曲隔板分开。各囊体积分配和检修口位置为拟合。 |
| F-15C | [Eagle Talk II 的供油图](https://www.f15sim.com/files/Eagle%20Talk%20Vol%20II.pdf#page=132)、[美空军剖面](https://media.defense.gov/2012/May/16/2001330012/-1/-1/0/AFD-120516-036.pdf#page=65)和 [C 型改动](https://www.joebaugher.com/usaf_fighters/f15_8.html)。[Jane’s](https://janes.migavia.com/usa/mdc/f-15.html)列 2,070 美制加仑。 | 前部转输舱、中央附加容积和供油舱分开。[Eagle Talk 第三卷](https://www.f15sim.com/files/Eagle%20Talk%20Vol%20III.pdf#page=139)说明两翼与 1 号向供油舱同时转输。2 号供右发、3 号供左发，模拟中按左右配对拟合形状。初装先充供油舱，其余三组按容积比例分配。进气道按唇口后部、轮舱顶和发动机入口截面转弯。内翼湿区也向外让开通道。保留原有重量和左右翼分量，未加保形箱。 |
| 歼-7G | [国内 G 型实拍](https://mil.news.sina.com.cn/zhengming/2021-01-06/doc-iiznezxt0865233.shtml)可核对机鼻、机身和双三角翼。[F-7M](https://janes.migavia.com/chn/cac/j-7.html)只作近型结构参照。 | 六个机身分舱环绕进气通路，给主起落架留出通道。箱号、实际分舱比例和泵位仍属拟合。 |
| 歼-10A | [同型机机腹和进气道资料](https://www.ausairpower.net/APA-Sinocanard.html)。 | 给下颌进气口、单发动机和鸭翼支承留空间。前、中、后三舱为可检验的结构假设。 |
| 经国号 F-CK-1A | [双发构型概述](https://gvgoebel.nekoweb.org/av/avf16_4.html)、[座舱增压说明](https://thaimilitaryandasianregion.wordpress.com/2015/10/20/aidc-f-ck-1-ching-kuo-taiwan-fighter-plane/)和 [Jozef Tóth 2008 年单座 A 型座舱照片](https://commons.wikimedia.org/wiki/File%3AAIDC_F-CK-1A_%28cockpit%29.jpg)。 | 在两条弯曲进气道之间拟合左右供油舱。右侧两列动力仪表、原有双屏、上部备用仪表和告警板对应早期面板。照片无法辨认全部铭牌，告警词和门限按已有系统读数拟合。 |
| 歼-12 | [展机与型号资料](https://rfb.ln.gov.cn/rfb/rfzs/AC91BF8A429446108B4FB9593A0204CC/index.shtml)。 | 机头进气，向后绕过座舱和轮舱。把中后部油囊放在背部，前后分配、座舱气密性能和分舱数待查。 |
| 歼-8I | [J-8-I 早期构型表](https://www.airwar.ru/enc_e/fighter/j8.html)与[同系列资料](https://testpilot.ru/china/shenyan/j8/2/)均列机内 5,400 L，折算 4,266 kg。两份二手资料可能同源，且发动机栏与所模拟批次有差异。原 5,250 kg 无出处。 | [顾诵芬访谈](https://www.sohu.com/a/1031190873_121118976)提到超载油箱约增加六百多千克。按常规舱先加、超载舱后加拟合初装。前段避让减速板槽，集油舱止于 z 约 −0.49 m，两对侧舱避让转折管道和主轮。 |
| 幻影 2000-5 | [Jane’s 单座型资料](https://janes.migavia.com/fra/dassault/mirage-2000.html)给出两翼合计 1,325 L、机身 2,675 L。 | 两翼按对称布置。翼内分段、缝翼避让、2046 号机的具体批次差异及前后舱壁仍须核实。 |
| 苏-15TM | [胜利博物馆型号资料](https://victorymuseum.ru/encyclopedia/technic/voenno-vozdushnye-sily/samolet-istrebitel-perekhvatchik-su-15tm-sssr/)提供机身三箱和左右翼箱关系。 | 在两条管路之间布置三段机身舱。除已有座舱容积外，局部净空与占用比例按装机拟合。 |
| 闪电 F.6 | [飞行手册的燃油章及容量表](https://scottbouch.com/rtfm/codified/ap/101/b/10/03-05-06/15a/to-al2/ap101b-1003-5-6-15a-p1-c2.pdf#page=5)区分带炮和无炮机腹舱，机翼、前缘与襟翼均有燃油。 | 按有炮构型安排机腹前、中、后三段。共 1,251 英制加仑，按模拟密度为 4,492.855 kg。单侧 33 加仑的襟翼回路约 150 L，现有活动面内只能放下约 82 L，差额留在紧邻后梁的固定翼舱，未虚增活动面的厚度。 |
| B737-800 | [737-800 调查资料](https://asn.flightsafety.org/reports/2016/20161202_B738_PH-HZW.pdf#page=17)和[主轮舱照片与液压图](https://www.virtualairlines.hu/737NG_Videok/737NG_06_HYD_FLTCONT_LDGGEAR_BRAKES.pdf#page=2)。 | 中央翼箱包含两侧翼根。A、B 储液器装在主轮舱前隔框，独立验证四个安装脚到实物隔框的距离和收轮扫掠。 |
| A340-313 | 见前面的型号合格证数据表、[ATA 28 培训资料](https://www.scribd.com/document/870001328/A340-from-A330-Diff-Course-28)、[维护培训资料](https://www.scribd.com/document/235536788/340-maintainence)与 [A340 系统简报](https://manualzz.com/doc/61722158/airbus-a340-series--a340-200--a340-300-brochure)。 | 内翼分前、后舱，外翼留出通气区。外舱每侧约 3,688 L，内侧余量降到约 4,000 kg 时开始转输。翼肋位置和阀控制为拟合。翼根后舱让开主轮，中央翼箱给液压检修留出空间。独立计量配平半箱。 |
| 三叉戟 1E | [HS.121 型号资料](https://alexoloughlin.org/the-hawker-siddeley-hs121-trident.html)和[结构介绍](https://doi.org/10.1108/eb033889)。 | 中央翼箱及两侧内外翼区域按现有翼梁拟合。起落架、前缘和发动机的动力连接分别检查。 |
| 图-154M | [事故调查报告第 40 页](https://s1.stc.all.kpcdn.net/share/i/13/2742495.pdf#page=40)给出 1 号 3,300 kg、2 号每侧 9,500 kg、3 号每侧 5,425 kg、4 号 6,600 kg。 | 按总计 39,750 kg 划分。1 号与 4 号独立，2、3 号按左右回路分组。 |
| 轰-6N | [轰-6 早期型号介绍](https://www.wenxuecity.com/blog/200702/22960/18435.html)只作族系参照。 | 以当前 N 型下部凹槽、双发和机翼可用空间拟合前后与成对软箱。未取得 N 型燃油系统图。 |
| B-52H | [MIT 案例研究第 6 章表 4](https://ocw.mit.edu/courses/16-885j-aircraft-systems-engineering-fall-2004/3ff9e94b5c439382add47c4bd9e5238f_b52_a_1_49.pdf#page=46)区分 4 只主箱和 8 只辅助箱。总量 48,030 美制加仑包括两只固定翼下箱。 | 地面维护总量和飞行可用量分开核对。两只固定翼下箱各 700 美制加仑，含在 141,610 kg 内。保留 JP-4 的原质量和各箱比例，舱壁按游戏燃油密度检验。[美国空军训练资料](https://files.eric.ed.gov/fulltext/ED265361.pdf#page=289)列出四个主箱的安全油位开关。内侧按 50%、外侧按 30% 折合每翼许可油量，达到该量才动用外段和固定翼下箱。每侧两只主箱互不连通，各供同侧两台发动机，两只用得不一样快时经交输管补平，见[供油说明](wing-feed.md)。 |
| 安-22A | [安-22 结构资料](https://ru.wikipedia.org/wiki/%D0%90%D0%BD-22)列有中央翼 14 个软油囊、翼内 10 个隔舱和两侧轮舱整流罩各 3 个软油囊，总容量 127,619 L，内油 96,000 kg。整流罩的油最先用完。 | 中央翼七排各一对，翼箱后壁让开襟翼和副翼。整流罩油囊装在轮舱之后，前部留给两台辅助动力装置，容积取总容量减去其余各箱，共 6,987 L。前后位置和各囊大小是拟合。中央翼与整流罩同属一路，先于机翼消耗。 |

## 电源、安装和气密

- [米格-29 飞行手册](https://www.airwar.ru/other/manuals/%5Baviation%5D%20-%20%5Bmanuals%5D%20-%20MiG-29%20Flight%20Manual.pdf)的附件齿轮箱和电源章说明两台发动机均能驱动共用齿轮箱。一个直流源和一个交流源分别接入，银锌电池不能靠机上发电机反充。两组电池的安时数保留等效值。增压阀的高空压差上限取手册图 1-51 的近似值。
- [闪电系统资料](https://scottbouch.com/rtfm/manufacturer/ee-bac/course-notes/lightning-cn-en-f3-t5-f6/lightning-cn-en-f3-t5-f6-s6.pdf#page=3)有共用引气涡轮传动。直流发电机与交流发电机分开，主电瓶取 25 Ah。应急照明电池和备用发电机的人工切换未完整复现。
- [B-52H 电源系统图](https://ocw.mit.edu/courses/16-885j-aircraft-systems-engineering-fall-2004/0fa0a60eee330284c823041f0fb255df_b52_b_50_85.pdf#page=1)和[发动机编号资料](https://studylib.net/doc/27726106/redefining-airmanship)分别支持四台发电机、前后各 22 Ah 的电瓶及每个吊舱一台发电机。按从左翼向右翼数的 1、3、5、7 号轴映射到程序顺序。
- [737 NG 电源说明](https://737ng.co.uk/B_NG-Electrical.pdf#page=13)与[维护培训资料](https://studylib.net/doc/26036022/b737-ng-refresher)有单、双电池构型。这里使用双 48 Ah，备用电池在主电池前方。选用[三组 37 Ah 的 A340 资料](https://studylib.net/doc/28899132/86393355-a340-flight-deck-and-systems-briefing-for-pilots)，两组接主网，APU 电池独立，未把它当主网容量。未模拟完整 APU 负载。
- [幻影 2000 电气章](https://letsflyvfr.com/wp-content/uploads/2024/11/mirage-2000c-flight-manual-2-pdf-free.pdf#page=20)给出一台发动机驱动双交流发电机。其他单独轴驱动、转换器、断路器和汇流条按[动力源表](../data/equipment-drives.json)折合到现有用电负载。额定视在功率和低压端实际电流分别记录。
- [实体量取与安装点](../data/installation-mounts.json)的干重估算只用于紧固和损伤。空机质量已包括这些装置。使用四点支承、等效钢制螺栓，实测设备重量、材料批次、疲劳曲线和拧紧扭矩尚缺。
- [舱压区域](../data/pressure-zones.json)按玻璃罩、舱壁和有效下部深度估计单座机自由空气体积。多座机以压力框区间的截面积分扣除占用量，已有专门容积的机型沿用原值。现阶段为单区等温气体，进气、泄漏、外压回填和调压阀按质量收支核算。缺少型号专用调压表时使用共用近似。不会据此推定乘员失能或伤亡。
