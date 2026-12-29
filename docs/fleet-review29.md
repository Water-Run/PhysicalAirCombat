# 新机型对照与试飞

本页区分独立开发分支和整包验收。已开放驾驶和陪飞的机型以当次交付清单为准。第三方实机照片的作者、授权与转换尺寸见[随包实拍](aircraft-photographs.md)，其余公开画面只用于比对。模型、机身涂装、座舱贴图均由项目的建模代码生成。

## 轰-6N 55334

参考 [2019 年新华社的首次公开亮相报道](https://www.xinhuanet.com/politics/2019-10/01/c_1125063356.htm)、[受油型公开说明](https://www.81.cn/zt/2025nzt/fhzjhsshhp/ybfz_251632/kztd_251636/16407668.html)和 [2024 年 11 月 29 日 55334 号机的右侧照片](https://commons.wikimedia.org/wiki/File:PLA_H-6N_55334_2024-11-29.jpg)。保留原有轰-6K 参数。独立轰-6N 条目采用无外挂导航构型，机首固定受油管参与外形和碰撞检查，未接通空中对接和供油。

### 外形与内构

- [轰-6 同系列资料](https://rfb.ln.gov.cn/rfb/rfzs/2CA92A392EA24DFC9A15A1C3FB6250DE/index.shtml)用于选取 34.80 米机长、33.00 米翼展和 10.36 米全高。受油管伸出 1.042 米为照片拟合。机轮完全伸出且未压缩时，烘焙网格包围尺寸为 35.842 × 33.00 × 10.36 米。用[图-16 家族三视图](https://commons.wikimedia.org/wiki/File:Tupolev_Tu-16_3-view_line_drawing.png)按同一比例采样。侧、顶、前三向轮廓偏差的中位数约为 0.27、0.47、0.08 米。机鼻、进气道和后机身的批次差异限制了这项比较的精度。
- [轰-6K 进近照片](https://commons.wikimedia.org/wiki/File:H-6K_landing.jpg)及[同系列主架收放介绍](https://techno-story.ru/articles/aircrafts/457-tu-16-samoljot-epokha)用于观察双轴四轮主架和长整流罩。主架之间 9.77 米，前后轴距 10.91 米为拟合。主架收起时，轮梁相对支柱继续转动，整个行程使两轴合计翻转 180°。主轮舱蒙皮、门、止挡和支承共用翼根的实际位移。前缘固定，后缘襟翼绕轴转动，尚无 N 型滑轨实测数据。
- 两台发动机按 D-30KP-2 动力表拟合，分开更新风扇转速、排温、流量和推力。剖面参考[彼尔姆发动机厂的 D-30KP 系列说明](https://perm-motors.ru/production/archive/gas_turbine/d30kp/?video=1)和[公开 D-30KP-2 外形资料](https://engiru.com/engines/d-30kp-2/)。反推装置、叶片数量及附件位置均有简化。机鼻内的扫描机构为游戏通用展示，未核实 N 型的设备批次。
- [新华社转载的 K 型座舱介绍](https://www.xinhuanet.com/mil/2016-03/04/c_128772466.htm)和[中新网的机组布局说明](https://www.chinanews.com/mil/2016/03-03/7782012.shtml)供同系列参考。前排两席共六屏，读取实时空速、高度、姿态、航向和各自的发动机数据。两个工作席位于后排。四个位置分别记录过载、伤情与失能，只有前排左座执行独立顶盖和座椅的分离。中央按键标记、后排终端及部分顶板件只体现外观。N 型驾驶舱、座椅和机龄均缺乏直接测量，机龄演示取每年 400 小时、20 年的假设，不能用于实机操作。

### 当前独立分支的复验

1. 主机接口 7 项试验核对两台发动机的独立响应、航向偏转、起落架、结构受载、机组分离与残余质量。座椅另按 5 个工况实算静止、离地、高空、反向姿态等差异，记录触地、减速与开伞结果。
2. 完整收轮往返共 1,777 个采样。338 个姿态覆盖约 −1.06 至 +2.43 g，空油、75% 内油、满内油的主支柱压缩约为 75.5、133.0、152.2 毫米。主架支承位移峰值约为 227 毫米。主架两片抗扭连杆共用销的分离峰值小于 0.001 毫米，表示仿真联动误差。三角面检查的接触候选主要集中在轴承、轮毂、轮梁销、套筒和连杆。测试将轮架局部行程同其承受的翼面位移分开核对，避免把整个机翼的弹性挠度误判为收轮不闭合。
3. 1,024 像素十向检查未检出收轮外露、反面或可见内构。两席各检查 425 条前向射线，检查六块屏幕和两条告警带的中心及角部遮挡。首次复查曾发现右座头盔挡住第二设计眼位，已将前排人物保留在机外模型，驾驶席复查两侧 425 条均畅通。
4. 保存 118 个结构、视线和动作检视画面。录像跨两次单侧动力故障采样 30 次，8 次跳转后重新按原始输入积分，核对盘面、翼面、碎片和材料场。原生驾驶流程已通过机库、无外挂配置、手册、动力和机组设备展台、试验、驾驶、暂停与回放。四幅随包游戏画面来自独立场景，初始条件和镜头保存在 [badger.json](../tools/photos/badger.json)。

### 手动开盖与轮舱交叉复核

额外扫描 6,235 帧，覆盖正反行程、中途换向、手动开盖、带载转向和接地。初次发现顶盖绕中点旋转时会切入后缘和顶板。现已收窄顶板，并让顶盖沿导向支承先离开密封边再倾转。内外摄像机共同读取顶盖行程。载荷会使起落架整体随整流罩上移或下沉，测试在同一材料站位核对三者位移，再相对轴座检查闭合。抗扭连杆和耳轴按实际局部轴线复查。复测无穿插，保留 18 组关节接触及 1 组闭合密封边接触。

### 本地复验命令

使用与评审版本一致的机队、原生库和场景。编译后把独立开发库放在项目自己的 native/bin 目录，执行下列步骤。图形检查在本地独立桌面运行。

```sh
python -B tools/aircraft.py --check
python -B tools/gear.py --check
node tools/bake.mjs H-6N H-6N.pit
python -B tools/skin.py --rays 96 H-6N H-6N.pit
godot --headless --audio-driver Dummy --path native -s res://bake.gd -- H-6N H-6N.pit
godot --headless --audio-driver Dummy --path native -s res://tests/gear_sweep.gd -- H-6N
godot --headless --audio-driver Dummy --path native -s res://tests/badger_motion.gd
python -B tools/badger_guard.py
python -B tools/liner_sections.py H-6N --out build/badger.svg
python -B tools/shell_audit.py --strict --res 1024 H-6N
python -B tools/crossing.py H-6N controls --only "stabilator,rudder,front fan"
python -B tests/test_badger.py build/libaircombat_host.dll
godot --path native -s res://tests/badger_views.gd -- badger
```

### 选机音乐

轰-6N 选机使用项目已有的原创 Sound 乐曲《River and Sea》。源文件可从 19254a4c 的父提交中核对。现在只用于这架飞机，不随地图开合切换，也未将旧曲计为新创作。

## 波音 B-52H 60-0024

本机仅作 AI 陪飞及试验模型。外形参照[美国空军公开资料](https://www.af.mil/About-Us/Fact-Sheets/Display/Article/104465/b-52-stratofortress/b-52h-stratofortress/)、[H 型三视轮廓](https://commons.wikimedia.org/wiki/File:Boeing_B-52H_Stratofortress_3-view_line_drawing.png)和[2019 年 10 月 14 日起飞照片](https://commons.wikimedia.org/wiki/File:B-52H_Stratofortress_60-0024_Oct._14,_2019.jpg)。采用这一时期的短垂尾、机鼻下方两组整流罩、八台 TF33、翼下固定油箱外形与 60-0024 号机标记。驾驶舱内有上、下层机组位置和仪表外观，无玩家驾驶席。涂层、铆钉、机体接缝和低可视度标记均由代码绘制。照片的署名与授权见[实拍清单](aircraft-photographs.md)。

### 结构、扰流板与动力

- 两个吊舱位置分布在每侧机翼下方。每一台发动机分别有进气唇、导管、风扇、核心机、尾喷管和独立的承载件编号，风扇角度读取累计转角。左右及内外动力的推力和离重心的力臂分别计算。双发吊舱简化为同一吊点附近两条载荷路径，未模拟整个共用吊架的局部应力场。
- [弗吉尼亚理工学院的上翼面资料](https://archive.aoe.vt.edu/mason/Mason_f/B52S05.pdf#page=14)及 [1963 年公开型式资料](https://www.generalstaff.org/CDA/Air/B-52/B-52H_Stratofortress_SAC_FEB-1963.pdf#page=3)帮助区分早期机型与 H 型。每侧七块向上偏转的扰流板参与滚转，固定后缘保留在原位。左右两组各自使用受载铰链角，反向滚转时交换抬起的一侧，减速时两侧同时展开。铰链面积、偏转极限、升力损失及阻尼使用游戏拟合。七块板尚未分别模拟独立作动器故障。
- 机体采用 48.51 米机长和 56.39 米翼展。机龄演示参考[美国空军 2015 财年预算材料](https://www.saffm.hq.af.mil/Portals/84/documents/FY15/AFD-140310-042.pdf?ver=2016-08-24-094333-650#page=113)中的机队规划数值，27,701 小时按估算标注。此数值不代表照片中单机的寿命限制。

### 轮架与承载

[美国空军的外翼检查照片](https://www.af.mil/News/Photos/igphoto/2000544976/)及[四支柱布局示意](https://ocw.mit.edu/courses/16-885j-aircraft-systems-engineering-fall-2004/0fa0a60eee330284c823041f0fb255df_b52_b_50_85.pdf#page=9)用于观察主轮和辅助支承的关系。四组双轮主架分别位于前、后机身的左右两侧，两个外翼小轮有独立支承。主体参考轴距 15.164 米。起落架主轮外径和轮宽参照[轮胎尺寸表](https://rexresearch1.com/AeroEngineeringLibrary/AircraftLandingGearDesignPrinciplesPractices.pdf#page=324)的 56 × 16 英寸名义值。轮距、转角、收纳路径和油气支柱特性仍有拟合。

- 地面反力按十个轮胎接地点分配。前后四个主架在接近地面时共用航迹偏角的跟随量，前一对另计转向输入。对准角从机身航向与实际地面速度的夹角计算，随液压供给和行程受限。这是游戏自动控制，未复现实机驾驶员操作程序。
- 辅助轮的轴座位置随外翼受载移动，地面反力沿实际翼展力臂影响弯矩。轮轴、舱盖及周边加强段共用同一安装站位。收起时先转向再折入薄翼。以机身为基准的竖向固定量会让轮胎脱离翼面，检查器因此一并读取原生翼面位移。
- 轮舱开口由原蒙皮裁出，保留对应曲面作为舱门。折合前先使舱门离开密封边。主体前后两片盖板在纵向相接，轮廓相邻的两片都需按闭合位置检查。每片须有固定蒙皮约束，再沿相邻活动边检查贴合度。
- 独立测试在 75% 及 5% 内油条件下重复接地。在相同初态下，轻载时辅助轮可悬空，重载时受翼尖挠度影响而出现支承力。单侧横风对照改变了四个主体轮架的偏转和外翼轮的承载分配。对比的是模拟内部量，未取得对应实机同步测量。

### 本地复验

```sh
node tools/bake.mjs B-52H
python -B tools/skin.py --rays 96 B-52H
godot --headless --audio-driver Dummy --path native -s res://bake.gd -- B-52H
godot --headless --audio-driver Dummy --path native -s res://tests/strato_motion.gd
godot --headless --audio-driver Dummy --path native -s res://tests/gear_sweep.gd -- --articulation B-52H
python -B tools/shell_audit.py --strict --res 1024 B-52H
python -B tools/crossing.py B-52H articulation
python -B tests/test_stratofortress.py build/libaircombat_host.dll
godot --path native -s res://tests/strato_views.gd -- strato
```

349 个原生姿态逐一核对 2,792 个风扇转动采样、两侧升降舵轴端、灯具、六个支承和轮载。十向 1,024 像素壳体复查无可见内构、收轮外露、舱门间隙或反面。完整收放和受载扫描覆盖 4,732 帧。交叉检查记录 18 处轴座和 8 处需复看的接触，后者均在四个前后轮舱两片盖板离开密封边的最初几帧，开度 0.45% 或 1.58%。按起始接触点、内外侧截面与收放序列复看，未发现舱门扫入固定结构。保留检查器的复查标记。47 个原生检视画面覆盖俯仰、前后主架、外翼收纳、进气唇、尾喷管和高升力装置。四个独立飞行场景的镜头与初态保存在 [strato.json](../tools/photos/strato.json)。

### B-52H 的选机配乐

原创 Sound 片段《Stratosphere》使用弦乐、拨奏低音、木管与弱音铜管，保留低动态开头。按机队现有流程处理循环接缝、峰值和响度。该曲只在选择 B-52H 的菜单时播放。

## 英国电气闪电 F.6 XR728

### 外形、批次与资料

- AI 陪飞，保留单座座舱外观。[英国皇家空军博物馆](https://www.rafmuseum.org.uk/london/exhibition-items/british-aircraft-corporation-lightning-f6/)与[英国航空航天系统公司](https://www.baesystems.com/heritage/page/english-electric-lightning)记录了 P.1 原型机、F.6 和 1988 年退役节点。XR728 的移交见[保存团队口述](https://www.scalemodellingnow.com/lightnings-live-on)。机身按 [2014 年布伦廷索普实拍](https://commons.wikimedia.org/wiki/File:XR728_at_Bruntingthorpe_(14276213334).jpg)的灰色涂装、圆徽与 JS 尾码绘制。随包照片及其许可见[实拍清单](aircraft-photographs.md)。
- [F.6 三视图](https://commons.wikimedia.org/wiki/File:BAC_Lightning_F_Mk.6_3-view_line_drawing.svg)用于比对翼形、轮位、腹部油箱和两片斜腹鳍。总长取 16.84 米，包含低置空速管。翼展取 10.62 米。不同资料中的参考面积不一致，升力计算采用 [Aircraft Archive 的 35.31 平方米](https://www.gruppofalchi.com/files/1988--AircraftArchive_Vol-1_PostWarJets.pdf#page=69)。重量、油量、气动极线、惯量和机身内部的具体站位有拟合。
- [曼斯顿航空博物馆 XR770 展项](https://www.rafmanston.co.uk/visit-us/our-aircraft-and-cockpit-displays/english-electric-lightning/)及[闪电协会 F.6 资料](https://www.lightningassociation.co.uk/f-6)用于同型动力比对。两台埃文 301R 的推力线分列上下，发动机机匣按前后错位放置。下方一号的尾管较长。模型支持独立转速与喷口行程。外部座舱可见的九枚表针读取两台发动机的转速、排温、流量和整机的等效空速、高度、地速。表盘位置、刻度、雷达观察罩和座椅采用外观近似。
- 机龄演示采用同型 [XS925 在 1987 年退役时的累计时数](https://www.rafmuseum.org.uk/documents/collections/1990-0690-A_LIGHTNING_F.6_XS925.pdf#page=5)，取整为 4,015 小时并标记估算。XR728 单机的飞行时数和该型统一寿命限值均未核实。

### 承载与动作复核

[早期闪电的轮架资料](https://scottbouch.com/rtfm/manufacturer/ee-bac/course-notes/lightning-cn-af-f1-f1a/lightning-cn-af-f1-f1a-s4.pdf#page=5)用于核对收纳方向。[机体课程插图](https://scottbouch.com/rtfm/manufacturer/ee-bac/course-notes/lightning-cn-af-phb/lightning-cn-af-b-s8.pdf#page=5)用于比对后机身上半部的两片减速板。前轮向前进入进气道下方，主轮向外、向后折入薄翼。翼根与外翼共用同一轮舱开口。盖板从原蒙皮切下，法线与涂层连续。前轮按当地接地速度随动，油气支柱压缩量、轮胎压扁量与行程末端缓冲分别传给画面和回放。前轮偏转范围、拖距、轮胎压力、收放轨迹和作动筒均为游戏拟合。

- 以 480 Hz 和相同起始姿态对照 5% 与 100% 内油。重载时三条支柱的峰值反力均较大。正负 0.75 度初始坡度使左右主轮载荷差互换。横风测试单独改变风向和风速，前轮随动角和主轮载荷差增大。另按 8.1 千米起始高度核对两台发动机总流量与燃油余量。五组主机库测试通过。
- 5,334 帧机械行程复查包含反向开合、舱盖升起、前轮承重偏转和接地。结果含六处轴座与两处复看点。两处均位于左右主轮舱内、外盖板闭合相接的边上。逐帧比对后未见扫入相邻部件，保留复查记录。十向 1,024 像素射线检查无内构外露、收轮漏出、舱门间隙或反面。
- 独立原生检查覆盖 317 个姿态、2,853 次表针读数、4,438 次转轴相位。舱盖两侧支杆从 0.459 米伸至 0.733 米，伸足后保留约 63 毫米搭接。常规动作检查另采 241 个姿态，几何快速扫描给出 33 组宽泛候选，包含座椅、乘员、表针、舵面和轴承等相接部位。另留 57 个专用视角复查。四个独立试飞镜头见 [lightning.json](../tools/photos/lightning.json)。

### 本地复验

```sh
python -B tools/aircraft.py
python -B tools/gear.py
node tools/bake.mjs Lightning-F6
python -B tools/skin.py --rays 96 Lightning-F6
godot --headless --audio-driver Dummy --path native -s res://bake.gd -- Lightning-F6
godot --headless --audio-driver Dummy --path native -s res://tests/lightning_motion.gd
godot --headless --audio-driver Dummy --path native -s res://tests/gear_sweep.gd -- --articulation Lightning-F6
godot --path native -s res://tests/movement.gd -- Lightning-F6
python -B tools/model_guard.py Lightning-F6
python -B tools/shell_audit.py --strict --res 1024 Lightning-F6
python -B tools/crossing.py Lightning-F6 articulation
python -B tests/test_lightning.py build/libaircombat_host.dll
godot --path native -s res://tests/lightning_views.gd -- lightning
```

### 闪电 F.6 的选机配乐

原创 Sound 片段《North Sea Cumulus》以低音拨奏、弱音铜管和鼓刷开场，电吉他与长笛轮流接过旋律。与其他选机配乐按同一流程处理接缝、响度和峰值。

## 达索幻影 2000-5EI 2046

### 版本与取材

新增的可驾驶型为单座 2000-5EI。保留早期 `Mirage-2000C` 参数行和原来的 AI 身份，选机、图鉴、存档与组件使用独立键 `Mirage-2000-5`。以下记录供合并后的整包复验。仿真完整度与画面精细度分开判断。

| 资料层次 | 用途与边界 |
| --- | --- |
| 2046 单机 | [玄史生于 2015 年 11 月 21 日拍摄的左侧照片](https://commons.wikimedia.org/wiki/File:ROCAF_Mirage_2000-5EI_2046_Taxiing_at_Hsinchu_AFB_after_Flying_Past_20151121b.jpg)核对机号、涂装和舱盖。随包照片依 CC BY-SA 3.0 等比缩放并转码，见[授权清单](aircraft-photographs.md)。实拍机所带中线油箱未纳入当前训练构型。 |
| 同批次实物 | [2035 号机鼻近照](https://commons.wikimedia.org/wiki/File:ROCAF_Mirage_2000-5EI_2035_Taxiing_at_Hsinchu_AFB_Runway_Head_Close_up_20120602.jpg)、[2048 号尾后视角](https://commons.wikimedia.org/wiki/File:ROCAF_Mirage_2000-5EI_2048_Display_at_Hsinchu_AFB_Apron_20120602.jpg)及[正面实拍](https://commons.wikimedia.org/wiki/File:Mirage_2000-5EI_Front_View_20111015a.jpg)分别核对半锥、进气唇、双前轮、垂尾整流罩和喷口。 |
| 繁中及英文原始资料 | [空军繁中机型页](https://air.mnd.gov.tw/TW/Weapon/Weapon_Detail.aspx?CID=55&ID=7)用于 1997 年开始交付、单台 M53-P2 与约 47、30、17 英尺的长宽高。[国防部繁中介绍](https://www.mnd.gov.tw/news/pressrelease/328)用于无平尾三角翼布局和两侧进气口。[英文版说明](https://www.mnd.gov.tw/en/informationservices/publication/13448)确认包含 HUD 的五个显示位置。[达索英文年报](https://www.dassault-aviation.com/wp-content/blogs.dir/2/files/2023/09/Dassault_Aviation-2021_Annual_Report.pdf#page=46)把 -5 与 -9 的空重列为约 8 吨，作为装备空重的系列估计。 |
| 法文实物和同系列外推 | [Master194 法文座舱实拍图辑](https://master194.com/2026/07/17/mirage-2000-5f-walkaround-du-cockpit/)记录第戎的 2000-5F，核对中央显示器、三块多功能屏和机械备份表的分工。[Plouqueton 的机库实拍](https://commons.wikimedia.org/wiki/File:Cockpit_Mirage_2000.jpg)仅参照中央握把、踏板和两侧台架。其具体批次不明。[早期 C 型三视图](https://commons.wikimedia.org/wiki/File:Dassault_Mirage_2000C_3-view_line_drawing.gif)只用于外形站位交叉对照。DCS 2000C 与其他模拟器用作次级参照。座舱、仪表文字、涂装和模型均独立绘制。 |
| 服役时数与座椅 | [法国国民议会 2017 年预算意见第六卷](https://www.assemblee-nationale.fr/14/pdf/budget/plf2017/a4130-tVI.pdf#page=19)记载法国幻影 2000 机队的 7,500 小时规划。机龄试验采用这一系列参考值并标明估算。2046 的单机寿命、既有疲劳量、座椅批次均未核实。[Martin-Baker Mk10](https://martin-baker.com/ejection-seats/mk10/)仅作座椅家族参考。 |

### 六项验收

| 项目 | 实测或交叉核对 | 尚未核实 |
| --- | --- | --- |
| 几何 | 从实际烘焙顶点量得净机长 14.360 米，翼展 9.130 米，轮架伸足高度 5.229 米。上下左右、前后和四斜向各用 1,024 像素网格检查，内构外露、收轮外露、舱门缝隙与反面命中均为零。 | 机身站位、翼型厚度、前缘小翼与喷口细节按照片估算。轮架伸足高度与地面承重后的机高有差别。 |
| 舱内与操纵 | HUD、中央航迹屏和三块多功能屏各用 53 × 53 条视线取样，14,045 点均能从设计眼位看到。准直器另测 584 条偏眼位射线，角度数值回算误差小于 0.00007 毫弧度。独立检查 10 根表针、21 个随动控件、16 格状态灯和两片镜架。断电后同一时刻检查投影和屏幕残留，另核对控制输入、复位与回放。 | 视线测试只覆盖中心 88% 的有效区域，并裁去梯形玻璃边角。误差是软件投影一致性。EI 全部页面、开关逻辑、镜架折角和光学标定均未取得实机测量。镜片随动控制由整包统一接入。 |
| 活动机构 | 5,069 帧覆盖轮架全行程、反向操作、舱盖、承载转向和着陆，交叉检查只记录六个轴座。前轮向后收，支柱旁的窄门保留，后段门在放轮后重新闭合。主轮向内进入翼根。四轮分别计算接地，油气支柱、轮胎和末端缓冲分别回传。六挂点并置时另查 1,250 帧，未检出挂载、蒙皮及轮架交叉。 | 机械行程、油气参数及舱盖导向是拟合。宽泛边线扫描仍保留 33 组候选，含座椅、轴、舵机安装段和进气道接合面。没有把候选标记清除当作验收。 |
| 气动 | 无独立平尾。左右内外四块后缘舵面混合俯仰与滚转，实际铰链偏角、剩余翼面和局部动压共同影响载荷。关闭辅助，输入 ±0.18 俯仰一秒后，俯仰角速度分别约 +7.89 和 −6.29 度每秒。输入 ±0.5 滚转得到 +103.02 和 −103.01 度每秒。只改变失效侧，外翼故障引起的滚转方向随之反转。 | 极线、压心、混控分配、惯性矩、结构参数和包线外响应均属游戏拟合。未取得实机同步测量。 |
| 动力与系统 | 采用原有 M53-P2 参数表，机匣前端和喷口位置分开。进气锥由两个液压行程驱动。0.7 和 1.0 油门各进四秒，测得推力 35.82 与 82.20 千牛，燃油消耗 1.37 与 3.90 千克。累计流量和油箱差值误差小于 0.025 千克。只改高度，1,600 米和 8,700 米试验的推力不同。 | [赛峰法文登记文件](https://www.safran-group.com/fr/download/media/412798#page=62)给出约 9.5 吨力，空军网页标称约 20,000 磅力。模拟表沿用 95.1 千牛加力静推。三者测量口径不明。故障、进气行程和耗油图未按 2046 单机实测修订。 |
| 试验与资料 | 120、240、480 Hz 执行相同的两秒联合输入。最终俯仰角差约 0.021 度，滚转角速度差约 0.06 度每秒。另取 288 个实时姿态，逆序回读其中 41 个，逐一比较翼梁、舵面、进气锥、轮胎和轴系，共 2,303 次转动相位采样。五种离机条件含地面、不同初速、高空和低空大坡度。保存 59 个外部检查视角及 12 个驾驶舱视角，五个飞行镜头见 [mirage.json](../tools/photos/mirage.json)。 | 离机结果只对应游戏试验初态。负数表示观察期内未发生对应事件，不能据此推断安全包线。 |

本机的四个机腹展示位使用持久编号 35 的 MICA 训练展品。编号 0–34 不变。蓝色识别带、外形、质量、阻力和显示均采用项目的模拟类别。战斗部种类与质量保留未核实状态。未加入实物制导、引信或杀伤参数。机腹前、后两对展品分别接入机体，前一对和两对全挂时的纵向重心变化方向相反。试算把所有展品的质量与力臂计入。

### 复验入口

几何和动态都需要本次构建的原生库。挂载测试先烘焙已有挂载及编号 35 的模型。交互测试使用独立配置目录。不同版本的飞行图以机号、视角和采样帧号区分。

```sh
python -B tools/aircraft.py --check
python -B tools/gear.py --check
python -B tools/performance.py --check
node tools/bake.mjs Mirage-2000-5 Mirage-2000-5.pit store-35
python -B tools/skin.py --rays 96 Mirage-2000-5 Mirage-2000-5.pit store-35
godot --headless --audio-driver Dummy --path native -s res://bake.gd -- Mirage-2000-5 Mirage-2000-5.pit store-35
python -B tools/mirage_guard.py
python -B tests/test_mirage.py build/libaircombat_host.dll
godot --headless --audio-driver Dummy --path native -s res://tests/mirage_motion.gd
godot --headless --audio-driver Dummy --path native -s res://tests/gear_sweep.gd -- --articulation Mirage-2000-5
python -B tools/crossing.py Mirage-2000-5 articulation
godot --path native -s res://tests/movement.gd -- Mirage-2000-5
python -B tools/model_guard.py Mirage-2000-5
python -B tools/shell_audit.py --strict --res 1024 Mirage-2000-5
godot --headless --audio-driver Dummy --path native -s res://tests/carried_stores.gd -- --gear-motion --every-tick
python -B tools/check_external_stores.py Mirage-2000-5
godot --path native -s res://tests/mirage_views.gd -- review-ei
godot --path native -s res://tests/mirage_deck.gd -- review-cabin
godot --path native -- --offline --qa --pilot-qa --pilot=Mirage-2000-5
```

### 幻影 2000-5EI 的选机配乐

原创 Sound 曲目《Ligne d’azur》使用尼龙弦吉他、颤音琴、合成器铺底和轻打击乐，按项目母带流程制作循环与响度匹配。

## 闪电与幻影的单轴显示、回放和声源

[闪电 F.3、T.5、F.6 的发动机课程资料](https://scottbouch.com/rtfm/manufacturer/ee-bac/course-notes/lightning-cn-en-f3-t5-f6/lightning-cn-en-f3-t5-f6-s1.pdf#page=24)列出埃文 Mk.301 的单转子和 8,000 转每分的参考转速。[赛峰的系列回顾](https://www.safran-group.com/fr/actualite/il-45-ans-premier-vol-du-mirage-2000-equipe-du-moteur-m53-2-2023-03-10)说明 M53 的单轴双流布局。[法国航空史委员会的 M53-P2 章节](https://www.3af.fr/global/gene/link.php?doc_link=%2Fdocs%2Fcomaero_06.lasserre_moteurs.pdf&fg=1#page=104)给出 10,600 转每分及台架加力推力约 9,700 千克力。后者约合 95.1 千牛，与项目参数表接近。台架与装机工况仍有区别。

JSBSim 的通用涡轮模型保留内部控制量。读取单轴机型时，取附件和起动系统已经使用的核心转速，使压气机前后级、座舱读数、轴相位积分和声源阶次共用同一根轴。每台发动机各算各的。对于没有记录转每分的旧飞行帧，从记录的核心转速比还原声源基频。既有双转子发动机保留独立转速。这个改动没有引入新的推力表，尚不能逐级模拟压气机内部的流场与转子惯量。

- 两型各追踪 68 个连续物理步，按记录转速积分并核对转角。单独给闪电的上方或下方安装座逐步增加同样的模拟故障，其余发动机维持原转速。另用 737-800 对照两轴仍可异速。
- 静止听音台将转速比设为 75%。两型合成基频分别为 100 和 132.5 赫兹。原生混音中，基频及既有合成谐波的能量均高于两侧对照频点。两例删除转每分字段后，从转速比重新合成的立体声样本与原样本逐点一致。保留既有喷流、舱内衰减与传播模型。谐波及音色属于游戏拟合，尚无同场实机录音标定。

```sh
python -B tests/test_single_spool.py build/libaircombat_host.dll
build/acoustic_sources.exe . build/audio-spool --single-spool
ctest --test-dir build -R "^(sound|sound_sources)$" --output-on-failure
```
