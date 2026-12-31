# 试验中的来弹

在「测试 → 弹药毁伤」里，先选要观察的物理现象，再选来弹。破片近炸从 AIM-9B 开始，杆式从 R-27R 开始。切到接触起爆，来弹仍保留自己的类别。未爆试验则关闭起爆，保留来弹质量、外形和相对运动，方便单独观察冲击和嵌入。

![R-73 展品的外部形状和翼面](../media/flight/exhibit-5.webp)

*图 1　手册展台上的 R-73。红外导引描述它怎样跟踪目标，不能据此判断战斗部类别。*

## 型号与出处

部分导弹目前共用外形和飞行质量，差距与重做顺序见[导弹外形与资料核对](../requirements/stores-2026.12.31.md)。

同一系列可以换装不同战斗部。表中质量指**战斗部总成**，包含壳体等部件。它与装药量、整弹质量、当量是四个不同的量。资料只给出系列名称、批次有差异或数字不一致时，界面保留「未核实」。出口型资料用于对照本项目明确选用的代表构型。

| 展品 | 试验分组 | 总成质量 | 参考资料及适用范围 |
| --- | --- | --- | --- |
| AIM-9B | 高爆破片 | 4.5 kg | [Sidewinder 分型表](https://www.designation-systems.net/dusrm/m-9.html)，B 型 |
| AIM-9L、AIM-9M | 环形破片 | 9.4 kg | [美国空军](https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104557/aim-9-sidewinder/)和[分型表](https://www.designation-systems.net/dusrm/m-9.html)，WDU-17/B |
| AIM-7M | 环形破片 | 40 kg | [美国空军](https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104575/aim-7-sparrow/)和[Sparrow 分型表](https://www.designation-systems.net/dusrm/m-7.html)，M 型采用 WDU-27/B，与早期杆式型号分开 |
| AIM-120A 参照展品（编码 16，持久化枚举仍为 `aim120`） | 高爆破片 | 待核 | [美国海军](https://www.navy.mil/Resources/Fact-Files/Display-FactFiles/Article/2168352/aim-120-advanced-medium-range-air-to-air-missile-amraam/)和[各批次差别](https://www.designation-systems.net/dusrm/m-120.html)。界面标 `AIM-120A AMRAAM`：外形参照取 AIM‑120A（主图为 AIM‑120A 馆藏照，A/B 未截尖布局相同），但三维模型是通用训练展品骨架拟合（模型烘焙全长 3.493 m 对比公开 3.66 m），158 kg 为训练质量拟合，发射后使用共用抽象雷达弹参数而非批次实物参数 |
| R-3S | 高爆破片 | 11.3 kg | [R-3 系列资料](https://weaponsystems.net/system/1536-Vympel%20R-3)和[型号对照](https://www.redstar.gr/index.php?Itemid=536&catid=474&id=2740&lang=en&option=com_content&view=article) |
| R-60M | 杆式 | 3.5 kg | [R-60M 改型资料](https://missilery.info/missile/r60)和[米格-29 模拟手册](https://www.digitalcombatsimulator.com/upload/iblock/07d/elvkcoejb1qtqxs6f8xcci26elz0rga0/DCS%20MIG-29%20Flight%20Manual%20RU.pdf)交叉比对 |
| R-73 | 杆式 | 8 kg | 参照[出口型目录](https://roe.ru/pdfs/pdf_287.pdf)和[航空产品目录的 R-73E 条目](https://www.bulletpicker.com/pdf/Rosoboronexport-Aerospace-Catalogue-2003.pdf#page=118) |
| R-27R、R-27T | 连续杆 | 39 kg | 参照[同一目录中 R1、T1 两型](https://roe.ru/pdfs/pdf_292.pdf) |
| PL-2 | 高爆破片 | 待核 | [型号综述](https://xinjiapo.news/news/234108/amp)和[条目汇总](https://en.wikipedia.org/wiki/PL-2)的总质量数字略有差异 |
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

表中总成质量只作识别与核对。模拟沿用简化的能量分组和有限采样，命中部件由运动与接触几何决定。结果适合比较本模拟中的载荷、材料和破口变化，不能用于推断实际武器性能。

[返回传感器与挂载](sensors.md)　·　[手册目录](../README.md)
