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
