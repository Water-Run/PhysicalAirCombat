# 试验中的来弹

受试飞机的「配置 → 机炮弹种」只影响机上配弹。比较来弹时，在试验中单独指定炮型和模拟弹种。读数里的首次受力、末次受力和传播结束可以是三个不同的时刻，见[受击画面与时间轴对照](../requirements/armament-integration.md)。

在「测试 → 弹药毁伤」里，先选要观察的物理现象，再选来弹。破片近炸从 AIM-9B 开始，杆式从 R-27R 开始。切到接触起爆，来弹仍保留自己的类别。未爆试验则关闭起爆，保留来弹质量、外形和相对运动，方便单独观察冲击和嵌入。

![R-73 展品的外部形状和翼面](../media/flight/exhibit-5.webp)

*图 1　手册展台上的 R-73。红外导引描述它怎样跟踪目标，不能据此判断战斗部类别。*

## 型号与出处

[早期核对](../requirements/stores-2026.12.31.md)记录了多型共用外形和飞行质量的问题。[开发分支的武备复验](../requirements/armament-2027.01.01.md)给出当前分型、机型适配、模拟边界和复现步骤。下表含开发中的新条目。

同一系列可以换装不同战斗部。表中质量指**战斗部总成**，包含壳体等部件。它与装药量、整弹质量、当量是四个不同的量。资料只给出系列名称、批次有差异或数字不一致时，界面保留「未核实」。出口型资料用于对照本项目明确选用的代表构型。

| 展品 | 试验分组 | 总成质量 | 参考资料及适用范围 |
| --- | --- | --- | --- |
| AIM-9B | 高爆破片 | 4.5 kg | [Sidewinder 分型表](https://www.designation-systems.net/dusrm/m-9.html)，B 型 |
| AIM-9L、AIM-9M | 环形破片 | 9.4 kg | [美国空军](https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104557/aim-9-sidewinder/)和[分型表](https://www.designation-systems.net/dusrm/m-9.html)，WDU-17/B |
| AIM‑7F | 连续杆 | 39 kg | [Sparrow 分型表](https://www.designation-systems.net/dusrm/m-7.html)将 Mk 71 与 M 型分列 |
| AIM-7M | 环形破片 | 40 kg | [美国空军](https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104575/aim-7-sparrow/)和[Sparrow 分型表](https://www.designation-systems.net/dusrm/m-7.html)，M 型采用 WDU-27/B，与早期杆式型号分开 |
| AIM‑120A、B | 爆破破片 | 23 kg | [A/B 型 WDU‑33/B](https://www.designation-systems.net/dusrm/m-120.html)，编号 16 保留给 A 型，37 为 B 型 |
| AIM‑120C‑5 | 爆破破片 | 18 kg | [C‑5 型 WDU‑41/B](https://www.designation-systems.net/dusrm/m-120.html)，与早期批次分列 |
| AIM‑9X 早期型 | 环形破片 | 9.36 kg | [美国海军](https://www.navy.mil/Resources/Fact-Files/Display-FactFiles/Article/2168989/aim-9-sidewinder-missile/aim-9x-sidewinder-missile/)，不同资料有舍入差异 |
| 米卡 EM、IR | 定向破片 | 待核 | [MBDA](https://www.mbda-systems.com/sites/mbda/files/2024-07/2022%20MICA%20datasheet.pdf)列明两种导引方式及战斗部类别 |
| 魔术二型 | 预成破片 | 待核 | [Forecast International](https://www.forecastinternational.com/archive/disp_pdf.cfm?DACH_RECNO=592)与[分型资料](https://www.redstar.gr/en/greek-aviation/hellenic-aerial-means-af/weapons/air-to-air-missile/r-550-magic-2-short-range-air-to-air-missile.html)的质量口径不同 |
| R-3S | 高爆破片 | 11.3 kg | [R-3 系列资料](https://weaponsystems.net/system/1536-Vympel%20R-3)和[型号对照](https://www.redstar.gr/index.php?Itemid=536&catid=474&id=2740&lang=en&option=com_content&view=article) |
| R-60M | 杆式 | 3.5 kg | [R-60M 改型资料](https://missilery.info/missile/r60)和[米格-29 模拟手册](https://www.digitalcombatsimulator.com/upload/iblock/07d/elvkcoejb1qtqxs6f8xcci26elz0rga0/DCS%20MIG-29%20Flight%20Manual%20RU.pdf)交叉比对 |
| R-73 | 杆式 | 8 kg | 参照[出口型目录](https://roe.ru/pdfs/pdf_287.pdf)和[航空产品目录的 R-73E 条目](https://www.bulletpicker.com/pdf/Rosoboronexport-Aerospace-Catalogue-2003.pdf#page=118) |
| R-27R、R-27T | 连续杆 | 39 kg | 参照[同一目录中 R1、T1 两型](https://roe.ru/pdfs/pdf_292.pdf) |
| PL-2 | 高爆破片 | 待核 | [型号综述](https://xinjiapo.news/news/234108/amp)和[条目汇总](https://en.wikipedia.org/wiki/PL-2)的总质量数字略有差异 |
| 霹雳二乙 PL‑2B | 高爆破片 | 11.3 kg | [型号资料](https://mil.sina.cn/sd/2017-10-03/detail-ifymkwwk8107993.d.html)给出乙型尺寸和总成质量 |
| PL-5E | 破片式 | 待核 | [PL-5E 公开图文资料](https://mil.sina.cn/sd/2017-06-22/detail-ifyhmtcf2770881.d.html)，同系列不同批次的资料分开处理 |
| PL-8 | 高爆破片 | 11 kg | [GlobalSecurity 的 PL-8 条目](https://www.globalsecurity.org/military/world/china/pl-8-specs.htm) |
| TC-1、TC-2 | 高爆预成破片 | 待核 | 研制单位的[天剑一型](https://www.ncsist.org.tw/csistdup/products/product.aspx?catalog=8&product_Id=87)和[天剑二型](https://www.ncsist.org.tw/csistdup/products/product.aspx?catalog=29&product_Id=88) |
| PL-12、AIM-9P4 | 待核 | 待核 | 现有资料不足以确定展品对应批次，只列入未爆试验 |
| HQ-9 | 破片式，游戏拟合 | 待核 | [中国军网实拍](https://eng.chinamil.com.cn/MEDIA/PhotosChina/8015318.html)，只核对系列和外形 |
| MIM-104C PAC-2 | 爆破破片式 | 待核 | [美国陆军装备资料](https://www.govinfo.gov/content/pkg/GOVPUB-D101-PURL-gpo51357/pdf/GOVPUB-D101-PURL-gpo51357.pdf#page=106)、[美国导弹防御局图集](https://www.mda.mil/news/gallery_pac2.html) |
| 48N6E | 破片式 | 待核 | [S-300PMU-1 型号资料](https://www.redstar.gr/en/greek-aviation/hellenic-aerial-means-af/anti-aircraft-systems/s-300pmu-1-long-range-sam-system.html) |

三件地空展品只供试验。模型按照片作外形概括，统一使用重型试验体的模拟质量和效应，不能装到飞机上。试验不包含地面发射、搜索或制导。机炮的密度指垂直于预览线的圆形截面上每平方米的弹丸数。样点成对排列，奇数时有一枚位于中心。

## 怎样读结果

分类决定哪些选项可用，以及计算中是否存在杆式接触。环形破片也属于破片组。编辑器、轨迹预览、实际开局和手册都查询同一张型号表。录像保留录制时的选择，旧录像中的标签可能与现在的分组不同。

在挂载图鉴打开「战斗部」，拖动十字改变试验弹的相对位置。观察近炸判定区与受力位置，再切到仅接触起爆、未起爆和落空对照。展台与飞行共用接触求解，右侧列表按各部件吸收的功排序。

模拟以总成库存和统一的虚拟试验件尺度分配有限做功。没有可靠质量时另用干重占比拟合。机炮和直接接触沿变形网格逐段扣除消耗，已穿透的部分不二次计入，余能单列。杆式样本另有环向轨迹。简化的球形近炸判据、作用分布和模拟能量不能用于推断实物性能。[复验说明](../requirements/armament-2027.01.01.md)列出仍未覆盖的范围。

[返回传感器与挂载](sensors.md)　·　[手册目录](../README.md)
