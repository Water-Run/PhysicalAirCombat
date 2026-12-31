[飞行手册](README.md)　/　[机体复查](model-verification.md)　/　[物理世界](physical-world.md)

# 安-22A 的四组对转桨

在机鼻前方停一下。上方的驾驶员能看见机翼两侧的四台发动机，下方的领航员能从玻璃窗望向地面。每个桨毂前后各有四片叶片。如果外侧一台发动机停车，先看桨距和转速，再看那段机翼的载荷和机头的偏转。

![安-22A 从云层上方转弯，四组桨盘分布在机身两侧](../native/gallery/antei-cruise.webp)

*图 1　原生模拟器中的 UR-09307，机翼内侧两组发动机比外侧两组稍靠前。*

本页记录 **AI 运输机** 安-22A 的开发试飞。目录和回放使用 `An-22`，外形按安东诺夫航空 2016 年的 UR-09307 制作。切换命名方案能看到原名「Антей／安泰」或北约代号「Cock／雄鸡」，参见[乌克兰大百科全书](https://vue.gov.ua/%D0%90%D0%BD%D1%82%D0%B5%D0%B9_%28%D0%BB%D1%96%D1%82%D0%B0%D0%BA%29)。手册、编队和开发试验能载入这架飞机。普通飞行不会开放它的驾驶席。安装包是否收录，以该包机库和导出回归为准。

## 先核对是哪一架

[安东诺夫公司机型沿革](https://www.antonov.com/history/an-22)把系列首飞记在 1965 年 2 月 27 日。[安东诺夫航空货运手册第 12–13 页](https://www.antonov.com/en/file/V5hQc2hGrJGRs#page=7)把 UR-09307 列为 1974 年制造的改进型安-22A，2016 年 9 月恢复货运。这两个年份分别描述机型和单机。对转桨直径 6.20 m，机身直径约 6 m，另见[制造商的乌克兰语回顾](https://www.antonov.com/article/55-rokiv-z-dnya-pershogo-polotu-naybilshogo-turbogvintovogo-litaka-v-sviti-an-22-antey)。

| 要查的部位 | 用来判断的资料 | 采用范围 |
| --- | --- | --- |
| 总长、翼展、高度 | [运营方三视图](https://www.antonov.com/en/file/V5hQc2hGrJGRs#page=7)、[施派尔技术博物馆展机](https://www.speyer.technik-museum.de/de/entdecken/exponate/antonov-an-22/) | 以运营方的 57.90 × 64.40 × 12.50 m 为准。博物馆展机标注的长度为 57.31 m，未将两组尺寸取平均。 |
| 涂装、舱窗、轮舱 | Vasiliy Koba 摄于[基辅斯维亚托申](https://commons.wikimedia.org/wiki/File:Antonov_An-22_in_new_livery_at_Kyiv_Sviatoshyn_Airfield.jpg)与[霍斯托梅尔](https://commons.wikimedia.org/wiki/File:Antonov_An-22_landing_at_Gostomel_Airport.jpg)的两次拍摄，以及[天津到访报道](https://tj.sina.com.cn/news/2020-05-02/detail-iirczymi9575932.shtml?from=tj_ydph) | 辨认蓝黄飘带、注册号、翼尖和垂尾。转载同一底片只算一次。 |
| 翼面、支柱、轮胎 | [雅库博维奇的俄语技术说明](https://djvu.online/file/KDTD3lLh44W2u)、[俄语结构资料](https://testpilot.ru/russia/antonov/22/index_1.php)、[法语机型资料](https://aviationsmilitaires.net/v3/kb/aircraft/show/4853/antonov-an-22a)、[施派尔轮组实拍](https://commons.wikimedia.org/wiki/File:Antonov_An-22_Antaeus_landing_gear_Speyer.jpg) | 核对高置机翼、外翼下反角、双缝襟翼、七条支柱和十四条轮胎。收放导轨、舱门分界和伸缩量为模型拟合。 |
| 座舱和货舱 | [驾驶舱](https://commons.wikimedia.org/wiki/File:Antonov_an-22_cockpit.jpg)、[下层领航舱](https://commons.wikimedia.org/wiki/File:Antonov_an-22_navigator.jpg)、[货舱](https://commons.wikimedia.org/wiki/File:Antonov_an-22_cargobay.jpg)、[运营方第 14–15 页](https://www.antonov.com/en/file/V5hQc2hGrJGRs#page=8) | 展机用于比对分层、视野、仪表排列和吊轨。专用设备的批次和机组编制仍有缺口。 |

随手册分发的实拍只有 [Vasiliy Koba 的一张照片](aircraft-photographs.md)，按 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) 保持原构图和 1600 × 1060 尺寸转为 WebP。以下模型、涂装、展台和逐帧画面均在本项目中制作。前述资料只用于核对。试验数值只描述这个模型。

## 外形与舱内

![机首近景，上方是分块风挡，下方是领航舱玻璃](media/an22-deck.webp)

*图 2　两层舱窗都能看到后方的人员和舱内构件。机身侧面标明改进型号。*

[轮廓检查](../tools/check_antei.py)从三视图读取机翼 10 个展向站位和机身 14 个纵向站位，避开被短舱和起落架遮挡的区段。按三视图的总长和翼展定标，再对烘焙网格逐三角形求交。翼面前、后缘绝对偏差的中位数为 0.186 m，最大 0.280 m。机身上、下缘分别为 0.155 m 和 0.459 m。图线粗细、取点和站位选择都影响结果，这项比对只衡量与同一幅三视图的吻合程度。

网格包络为长 57.900 m、翼展 64.400 m、支柱未压缩时高 12.500 m。近景网格有 485,267 个顶点，三档细节分别为 654,517、322,623、130,401 个三角形。按[翼面站位](../data/planforms.json)积分，含机身内中心段的参考面积为 344.985 m²，双缝襟翼覆盖 72.000 m²。

![平尾向机身延伸，两片垂尾各有上下两段方向舵](media/an22-twin-tail.webp)

*图 3　垂尾装在平尾上。方向舵在平尾处让出间隙，上下两段共用舵轴。*

![上层驾驶舱的双驾驶盘、发动机仪表和中央四根油门杆](media/an22-cockpit.webp)

*图 4　两名驾驶员的手跟随驾驶盘，中央仪表分别取四台发动机的读数。*

六名模拟机组各有座位、视点和供氧位置。驾驶员双臂按肩、肘、腕几何求解，手掌随实际驾驶盘转动。20 根活动表针读取桨速、温度、流量、等效空速和高度，其余仪表与开关只作布置。两个驾驶盘随操纵面反馈联动。尚未逐项复原 UR-09307 的电气面板、导航设备、刻度和接线。

![从货舱后部向前看，地面有滚轮，舱壁有系留点和折叠椅，顶部设两道吊轨](media/an22-freight.webp)

*图 5　货舱中段。两道顶轨上各有两台吊车，舱壁两侧设系留点。*

运营方给出的货物限重为 60 t，平段长 26.4 m，宽和高各 4.4 m，另有 6.3 m 尾坡道。模型目前细化了中央 21.586 m 货舱地板、内衬、滚轮和吊轨，尾门保持关闭。未接入吊装、尾门动作或可变载货质量。试飞按无货物、无外挂计算。

## 对转桨与局部气流

![朝机头方向看两台同侧发动机及其前后桨列](../native/gallery/antei-av90.webp)

*图 6　飞行画面采用 1/250 秒模拟曝光。每片桨的拖影由它在曝光区间内的网格位置叠加。*

四台 NK-12MA 分别有轴功率、燃油流量、转速、桨距和相位。每台用同一具减速器驱动两排反向旋转的四叶桨。[发动机数据卡](https://uvauga-dvig.narod.ru/nk-12MA.pdf)给出起飞功率、干重和定高巡航工况，[雅库博维奇的 NK-12 系列参数表](https://djvu.online/file/KDTD3lLh44W2u)与[俄语桨系资料](https://www.k204.ru/books/Aviadvigatel2.pdf#page=190)用于核对两端转速和 АВ-90 的质量。[结构资料](https://testpilot.ru/russia/antonov/22/index_1.php)列出单台约 14,500 kgf 的静推力，折合约 142.2 kN。

- 数据卡同时列出 11,025 kW 和 15,000 公制马力。模型按后者换算为 11,032.48 kW。按动力端 8,325 r/min 和桨端 730 r/min 取减速比。每台发动机干重 3,170 kg，两排桨共计 1,600 kg。结构模型将装备空重的 4.4% 分给一组动力装置，约 5,224 kg，差额约 454 kg 作为短舱和安装附件的估算。叶片质量分配、0.69 m 排距和四台发动机的相位初值为拟合。
- [13 个叶片截面](../data/av90.json)同时给出半径、弦长、厚度比、扭转和后掠。[离线计算](../tools/paired_rotor.py)按半径积分质量和载荷，得到每台等效转动惯量 2,606.813 kg·m²。前、后两排看到不同的诱导速度，共用一个流管的质量流量。
- [运行时推进](../src/dynamics.cpp)把合计推力、功率系数交给 JSBSim 的涡桨与变距桨模型。完好状态假设两排转速等大、轴向反力矩抵消。损伤后按各排剩余叶片的径向载荷权重修正推力、功率和净反力矩。
- [翼段计算](../src/sections.cpp)按桨盘和翼段的实际相对位置求尾流覆盖。局部速度随推力、空气密度和下游距离而变。襟翼在无桨流时的增升已计入整机模型，翼段只补上加速气流作用的部分。

![右侧短舱前方两排桨叶朝相反方向旋转](media/motion/antei-shutter.webp)

*图 7　连续 20 个物理步，每秒 480 步，1/8000 秒模拟曝光。按每秒 24 帧放映，速度为原来的 1/20。*

![从内侧发动机前方斜看下方轮舱肩部与桨尖的间隙](media/an22-clearance.webp)

*图 8　内侧桨盘靠近主轮整流罩前肩。复查时包络覆盖整个转动周期。*

初次扫查发现桨尖会擦进整流罩。重新拟合前肩后，相邻两组桨盘的名义径向净距为 0.295 m。把 376 个姿态中测得的桨轴位置变化、任意桨距和整周转角合并包络，与相邻机身及轮舱三角形的包围盒比较，得到保守净距下限 0.2412 m。这个下限只覆盖已测得的轴心活动范围，不能推到断翼或超限变形状态。

| 单独改变的条件 | 测得的变化 | 这项试验能检查什么 |
| --- | --- | --- |
| 海拔 5 m、空速 0.1 m/s，给足功率 | 单台 11,031.9 kW、141.394 kN、730 r/min，耗油 3,375.1 kg/h | 功率单位、推力量级、调速器和油耗。手册静态试算约 141.47 kN，采用额定转速查表。 |
| 高度 10 km，马赫数 0.56 | 按数据卡的 5,940 kW 目标反求油门，得到 5,937.71 kW、0.22290 kg/(kW·h)，推力功率与轴功率之比 0.838 | 比对数据卡的 0.225 kg/(kW·h)。功率为校准目标，不能计作独立预测。 |
| 固定 76 m/s、迎角 4°、襟翼约 25°，只将左外桨组推力设零 | 左侧对应翼段轴向流速量值 104.23 → 75.82 m/s，左翼法向力 443.54 → 394.87 kN，右翼保持 443.54 kN | 排除整机姿态变化，隔离一组桨流对同侧翼面的影响。 |
| 高度 6,300 m、161.11 m/s、75% 燃油，分别关闭一台发动机后飞 2 s | 左内、左外、右外的偏航角速度依次为 −0.00409、−0.00800、+0.00815 rad/s。左外桨转速 729.98 → 91.57 r/min，桨距 46.37° → 80.52° | 左右力臂、顺桨、风车转动。正常四发累计流量和油箱扣减同为 3.08161 kg。 |
| 同高、同初始俯仰 6.4°，把空速从 110 增至 161.11 m/s | 0.3 s 时，法向过载 0.6804 → 1.2404 g，左侧挠度 0.713 → 1.373 m。保持后一个速度，初始俯仰改为 −4° 后，分别为 −0.0386 g 和 −0.171 m | 载荷随动压增大，反向受载时挠度也反向。 |

![双缝襟翼的前段和后段沿不同的滑轨伸出](media/an22-slots.webp)

*图 9　前后两块襟翼展开时偏角和后移量不同。碰撞面与蒙皮使用相同的铰线和滑轨参数。*

这套模型采用叶素和动量理论近似，未获得原厂叶型极曲线、全包线风洞数据、两排间的瞬态旋流或实测变距油路曲线。翼面升阻、静态下挠和动态刚度均为拟合。手册展品用慢转查看相对位置，飞行和回放采用实际积分相位。

## 落地时七条支柱怎样分担重量

![安-22A 在跑道附近放下起落架，双缝襟翼展开](../native/gallery/antei-approach.webp)

*图 10　进近中的原生画面。主轮分成三排，每排左右各有一条双轮支柱。*

[装备空重 118,727 kg、最大燃油量 96,000 kg](https://military.wikireading.ru/az8gNSG0CV)用于质量基线。前轮直径 1.45 m、宽 0.58 m，主轮直径 1.75 m、宽 0.73 m。两侧主支柱中心相距 7.95 m，前支柱到中排主支柱的距离为 17.27 m。十四个接地点分别计算轮胎力，再汇总为七条支柱的反力。[支柱数据](../data/gear/An-22.json)中的轮胎压力 491 kPa、前支柱总行程 0.527 m、主支柱总行程 0.561 m 都是模拟参数。

![同侧主起落架三组双轮和敞开的轮舱](media/an22-mlg-100.webp)

*图 11　前、中、后三对主轮具有各自的轮轴、缓冲支柱和受力记录。*

![从正下方向上看处于半行程的六组主轮及轮舱](media/an22-bays-050.webp)

*图 12　收放中段。舱门先沿法向脱离密封面，随后沿两层导轨滑动。*

1. 只把燃油从 5% 加到 100%，静置后的右后主支柱反力由 179.26 kN 增至 315.15 kN，压缩量从 0.4435 m 增至 0.5767 m。满油时按 240 和 480 Hz 求解，右后反力分别为 315,008、315,147 N。支柱合力与重力相差约 0.25%，计入切向力的等效力臂小于 0.1 mm。
2. 保持高度 5.275 m、速度 77 m/s、设定下沉率 1.2 m/s 和俯仰 1.2°，触地时实际为 1.97 和 2.17 m/s。仍只改变燃油，鼻轮支柱的峰值从 147.1 kN 增至 423.4 kN，右后支柱从 220.3 kN 增至 810.3 kN。各自取全程峰值，不应将它们相加当作同一时刻的总反力。
3. 交换初始左右坡度 ±0.75°，三排主支柱的先受力侧随之交换。单独断开右后支柱的承力通路后，该处轮地力归零，相邻两条支柱仍承载。

## 一片桨尖离开以后

![右外发动机的桨叶依次碰到地面，第一片桨尖先脱离](media/motion/antei-strike.webp)

*图 13　同一原生试验的连续 42 个物理步。第 256 步出现首片短桨，之前保留 8 帧完整桨叶。*

[接触求解器](../src/propeller.cpp)给每片桨分四个径向接触段。接触点速度包括机体平移、自转和桨叶的切向运动。材料弯矩限制能传回轮毂的冲量，塑性功跨步累积，达到当前截面能吸收的功后再移除相应区段。断片从短舱扣减质量，带走动量和动能。剩余半径同时用于下一步接触、推进、外观和回放。

- 在[独立桨尖夹具试验](../tests/antei.cpp)中，以 360 和 480 Hz 计算，分别得到相同量级的法向冲量 88.422 N·s、接触耗散 17.38 kJ 和断片切向动能 289.78 kJ。半径保留 75%，脱离质量 14.2738 kg。两次能量收支残差均小于 6 × 10⁻⁹ J。这个结果只适用于夹具的能量检查。
- [整机试验](../tools/antei_trials.json)按 480 Hz 连续积分，右外桨组第一片受损叶片的半径由 3.10 m 降至 2.325 m。其他三台当时保持完整。再过 15 步，该桨组累计四片缩短。步号是这次测试的观测结果。
- 四组严重接地初值按两种频率复测。360 和 480 Hz 的最大接触重叠分别为 0.232、0.263 m，最大垂向位置修正为 4.42、4.63 mm。两者都通过现有接地回归，但严重碰撞仍有显著局部穿入和步长敏感性。夹具能量闭合不代表整机破坏过程已经收敛。

![从后上方看安-22A 在海岸线附近转弯](../native/gallery/antei-tail.webp)

*图 14　垂尾的载荷经左右平尾传至尾段，四台发动机分别装在对应机翼上。*

机龄对照使用[安-22 机队资料中的 8,000 小时或 3,000 次着陆](https://hups.mil.gov.ua/assets/doc/announcement/dovidnik-uchasnika-oos-hnups.pdf#page=493)作为历史参照。这里只输入等效小时。0 小时与 7,500 小时两架模拟机在无扰动时完整度均为 1。对同一外侧吊点施加相同的游戏测试扰动，完整度分别降到 0.9540 与 0.8313。再提高扰动使短舱脱落，母机、散件和逸出燃油合计 190,726.75 kg，初始 190,727 kg，差值包含这段飞行的耗油。离开机体的动力装置不再给母机提供推力或消耗其燃油。未取得 UR-09307 的检查、修理和延寿记录，以上对照不能用于推断任何真实单机的适航性或事故原因。

## 六项复查记录

| 项目 | 可重复检查的结果 | 仍需补充 |
| --- | --- | --- |
| 几何 | 三视图 24 个站位，机翼和襟翼积分，四组桨盘和整流罩净距 | 实机断面、翼根过渡和轮舱内部尺寸 |
| 舱内 | 6 个机组位置，20 根活动表针，1,504 次握点检查。双手到目标点偏差均小于 0.15 mm | 完整货舱与坡道、全套设备、单机席位清单 |
| 活动件 | 376 个姿态，184 个绑定节点中有 153 个测得相对运动。3,008 个桨毂相位、12,032 次桨距、7,520 次表针及 1,504 次方向舵跟随检查 | 实机收放轨迹和各机构在高载下的相对行程 |
| 气动 | 切断单侧桨流，保持另一侧状态。正负载荷与速度对照。45 s 编队内速度 169.77–170.00 m/s，坡度 −0.41° 至 +0.39° | 实测升阻、尾流速度场、失速与侧滑曲线 |
| 动力与系统 | 四台单独停车，顺桨、偏航、油耗和载荷同步。四路发电、两路液压、分区油量与供油、座位载荷进入共同状态 | 实机多油箱按三个总区近似。增压按 550 m³ 等效单舱处理，货舱与驾驶舱未分区调压。起动、传动效率和材料参数仍为拟合 |
| 资料与验证 | 乌克兰语、俄语、法语、中文、德语和英语资料交叉核对。简中、繁中和英语手册及独立发动机展台通过检查。32 帧回放经过 7 次跳转和 32 次输入重算 | 仍需原厂全套手册、载荷数据和真实机务记录。螺旋桨逐片切削只用于固体地面接触 |

## 复验

按[构建说明](build.md)准备已配置的原生构建目录、模型生成依赖和图形环境。在独立的应用数据目录运行。以下示例沿用 Windows MinGW 的输出名。更换构建目录时同步修改路径。

```powershell
npm run check
python -B tools/aircraft.py --check
python -B tools/gear.py --check
python -B tools/performance.py --check
python -B tools/check_aircraft_photos.py
python -B tools/flight_album.py --check
cmake --build build-sim --parallel 3
ctest --test-dir build-sim --output-on-failure
./build-sim/ground_sweep.exe . An-22
./build-sim/antei_test.exe .
python -B tests/test_antei.py build-sim/libaircombat_host.dll
Copy-Item build-sim/libaircombat_native.dll native/bin/aircombat.dll -Force
node tools/bake.mjs An-22
python -B tools/skin.py --rays 96 An-22
godot --headless --path native --import
godot --headless --path native -s res://bake.gd -- An-22
godot --headless --path native -s res://tests/antei_motion.gd
python -B tools/model_guard.py An-22
python -B tools/actuator_audit.py An-22
python -B tools/clearance.py An-22
python -B tools/shell_audit.py --res 1024 --strict An-22
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation An-22
python -B tools/crossing.py An-22 articulation
godot --path native -s res://tests/antei_views.gd -- antei-exterior
godot --path native -s res://tests/antei_guide.gd -- antei-guide
$trials = (Resolve-Path tools/antei_trials.json).Path
godot --path native -s res://tests/flight_stills.gd -- $trials antei-strike antei-proof 1280 3 6
godot --path native -s res://tests/flight_stills.gd -- $trials antei-shutter antei-proof 1280 3 6
python -B tools/check_antei.py --series antei-proof
```

查看 `build/pictures/motion` 和 `build/captures/antei-proof`。每次复查选新目录名。动作采样要晚于网格生成。若运行过通用动作脚本，先重跑 `antei_motion.gd` 恢复含受载、接地、静置和收放的完整记录。

起落架双向边面相交扫描覆盖 5,421 帧，留下 14 对支柱、套筒和轮轴的嵌套连接。整机粗筛查看了 180 组，42 组需要按结构判读，涉及灯座、座椅和机组、油门杆槽、襟翼导轨、短舱翼根和尾面安装处。已复查握盘手臂、表针、襟副翼与桨尖的运动范围。1024 分辨率的外壳检查未发现外露内构、收轮露毂、门缝透空或反面像素。静态相交筛查不能代替变形后的逐帧检查。

本次独立 Windows 开发包还运行了 `--qa --offline --delivery-qa --show-fleet` 和 `--qa --offline --equipment-qa`。整合其他机型后应再从目标包核对机库、机组、展台和画册。
