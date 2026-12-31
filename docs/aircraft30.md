# 机体接缝、机构与受载复核

## 机队联测

12 月 30 日交付 19 型，其中 11 型有驾驶席，8 型为 AI 机。轰‑6N、B‑52H、闪电 F.6 的驾驶席只保留开发检查记录，未装入试玩包。逐一装载机体和驾驶席，核对 35 种独立挂载、当前涂装目录和 108 张场景照。飞行相册中的每个机型至少有四个不同场景。正式分发以导出包内的复验为准。

| B‑52H 前斜视 | B‑52H 正侧 |
| --- | --- |
| ![风挡、鼻锥、下颌与侧面整流罩](media/dec30/b52-forward.webp)<br>*图 1　正前偏左观察 B‑52H 驾驶舱至机鼻的连续曲面。* | ![侧窗和前机身](media/dec30/b52-side.webp)<br>*图 2　转到正侧方，风挡下缘与机头整流罩的高差更容易辨认。* |

![幻影 2000-5EI 的六处挂位](media/dec30/mirage-six.webp)

*图 3　幻影 2000‑5EI 的六个挂位随各自的安装面运动。*

- B‑52H 的 349 个采样包含 2,792 个轴角。三个有雨刷的机型又做了 594 个正反向姿态对照。幻影 2000‑5EI 正向采集 288 帧，逆向检查 41 帧，复核进气锥、翼面、座舱和六处挂位。
- 苏‑15TM 新增五个场景。闪电 F.6 在原有四景基础上补充两景，可查看前机身两侧的训练展示件。展示件参与质量与阻力计算，暂无相应实弹能力。

| 苏‑15TM | 闪电 F.6 |
| --- | --- |
| ![苏-15TM 机翼](../native/gallery/flagon-sweep.webp)<br>*图 4　从斜上方看苏‑15TM 内外翼的后掠角变化。* | ![闪电的机身挂架](../native/gallery/lightning-cheeks.webp)<br>*图 5　闪电 F.6 机身两侧各装一件训练展示件，薄翼下留出收轮空间。* |


同一个飞行状态决定舵面、轮舱、机轮和外挂的位置。下面的尺寸来自模型，载荷与位移来自模拟，不用于实机判断。核对流程见[活动件、结构与穿模验收](model-verification.md)。机队范围以实际导出包为准。

## 苏‑15TM 的机翼与主轮舱

[同系列实拍](https://www.flankers-site.co.uk/Su-15.htm)可以看到外翼前缘的弯度变化。[红 16 号资料](flagon.md)区分了襟翼末端和前缘折角。两处在模型中距中线分别为 2.585 m 和 3.072 m。翼刀附近保留前缘下偏。过渡范围和轮舱余量是形状拟合。

在 2026.12.29.4 外形中，轮舱下方的鼓包停在内翼边缘。相邻外翼直接使用薄翼型，同一截面出现两个不同的下表面，还各有一块端板。飞行时，旧主轮舱盖从起落架取得开度，却没有取得周围翼面的挠度。即使三条支腿的开度都是零，也能从门缝看见舱内支柱。

[翼面生成器](../tools/modeler/flagon.ts)现在沿用同一片下表面到外翼，在前缘和轮舱外侧逐渐收平。两块面板的公共边取消内封板。[机轮舱盖](../tools/modeler/flagon_gear.ts)的内外两片都用关门时的材料坐标，从[机体显示](../native/rig.gd)取得左右前、后梁各自的位移。外门在固定轴上旋转，内门仍有离开密封面的行程。转角和支柱行程来自模拟，图形层没有追加力或质量。翼盒刚度的改动和依据另见[结构复验](physics30.md)。

### U905、U974 的同条件对照

原生摄影台采用 1360 × 850，垂直视野 20°，相机在机体坐标 (0, 0, −25) m，朝向原点。初始高度 1 250 m，俯仰 1°，内油 75%，标准挂载，关闭辅助，动力指令 0.76。每秒 540 步，记录第 432 步。下表读取右翼端前后缘的竖直位移，单位为毫米。每种速度都只改变纵向杆量复试。

| 初速 | 纵向杆量 | 旧版前缘 / 后缘 | 仅换几何和安装 | 新几何及翼盒 | 新版当帧法向过载 |
| --- | --- | --- | --- | --- | --- |
| 180 m/s | 0 | 598.0 / 656.1 | 598.0 / 656.1 | 14.9 / 16.5 | 0.94 g |
| 180 m/s | 0.32 | 700.6 / 758.7 | 700.6 / 758.7 | 48.5 / 53.9 | 3.10 g |
| 280 m/s | 0 | 692.7 / 750.8 | 692.7 / 750.8 | 32.3 / 35.9 | 2.06 g |
| 280 m/s | 0.32 | 703.0 / 761.4 | 703.0 / 761.4 | 143.9 / 159.8 | 9.16 g |

每行三次测量使用同一组输入。更换几何和安装后，原来的大挠度仍可复现，门缝已闭合。更换刚度后，翼端位移随载荷变化。这里比较的是固定时刻的响应，未用这四个点反推实机强度。最后一行是过载检查。

### 机构复验

内外翼公共截面左右各 128 个采样点，双向最大位置差均小于 0.1 mm。检修台每秒 120 步，完整收放、折返、再收起、开盖、静载转向，接地段每秒 240 步。苏‑15TM 一共 5 025 帧，双向边面检查归为 12 组关节接合，没有其余干涉候选。另有 486 个工作姿态，覆盖双侧进气、襟翼引气、升降、接地和减速板。48 帧录像按 8 个位置跳转，再从输入复算全部 48 帧。

折叠状态下的轮轴随承力翼段移动，因此台架另存两侧前后梁的原始采样。[几何核对](../tools/model_guard.py)按机型肋站独立重算支点位移和转角，分别核对支点和轮轴，再在同一支承坐标系比对往返闭合。闭合误差门限维持 0.1 mm。三角面相交检查使用离散姿态，不能排除相邻步之间的短暂交叉，也不能单独判断着色器对翼面的弯曲。另需核对受载近景。

## 歼‑8I 座舱盖（U987）

按[早期型与改进型侧照](https://sinodefence.wordpress.com/2016/11/28/shenyang-j8/)区分前铰和后铰舱盖，再用[同系列馆藏机的侧后照](https://commons.wikimedia.org/wiki/File:J-8I_at_SAC_Aviation_Expo_Park_20260401123039.jpg)核对机背。照片用于辨认轮廓。具体轴位和橡胶密封条截面是拟合值。

旧网格的玻璃后框中心与机背首截面沿纵向相差 77 mm。扣除圆框厚度后仍能从侧后方看到舱内支件。[内外共用的座舱结构](../tools/modeler/shenyang_cockpit.ts)现在包含随盖转动的后框折边、下角端头、固定密封唇和后隔板。两侧围绕同一根横轴转动。闭合时活动折边和固定密封唇的标称纵向距离是 3 mm。开盖后能看到固定轴座和机背端面。

在同一眼位左右各拍摄闭合、部分开启、全开、回转及再次闭合。检修和接地共 4 788 帧，双向边面检查有 12 组关节接合，没有其余干涉候选。另从驾驶席检查了 16 根表针、3 个显示开口、23 项操作件。保持操纵中立，只将初始俯仰从 −8° 改为 +8°，第 36 步分别为 −2.40 g 和 +3.14 g。

另一个回放案例暴露出辅助进气口对发动机损伤重复响应，详见[进气压差对照](physics30.md)。修订后用原有故障条件核对 49 帧、105 个部件和操作件变换、9 次跳转、392 步重算。中线油箱分离时系统记录质量 564.6 kg，扣除当步耗油后的机体减重约 564.64 kg。

## 闪电 F.6 的侧挂演示件（U973）

[XR728 在布伦廷索普的侧照](https://commons.wikimedia.org/wiki/File:XR728_at_Bruntingthorpe_(14276213334).jpg)和[另一场展演的照片](https://commons.wikimedia.org/wiki/File:English_Electric_Lightning_F6,_UK_-_Air_Force_AN1103896.jpg)用于比对前机身两侧的安装位置。机翼下方的活动板属于轮舱。本机的两个展示件由机身承载。其比例、表面装饰和支架剖面按照片拟合。

早先的配置界面可以选标准预设，但运行层没有可接受的挂位，外模中也没有挂接节点。现在前两个槽位分别对应左、右机身。其余四槽保留原存档长度并保持空置。标准预设在两个支架上各挂一件，空载时支架和展示件一同卸下。Red Top 训练件使用新编号 36，沿用模拟器的练习件质量等级，每件 158 kg，只展示和随载，不具备发射能力。现有编号不变。

在金门尚义 06 跑道上使用 75% 内油，对照空载和标准预设，检查预览与实际飞行第一帧。近景同时核对两侧训练标注的上下和阅读方向。机身位置表和飞行质量位置来自同一份安装数据。

### 轮舱与支点（U820、U973）

旧模型把翼下内、外两片门分别下移 34 和 39 mm 再转动，门与翼面之间没有轴座。现在[前轮和主轮的舱门](../tools/modeler/lightning_gear.ts)直接绕支座转动。固定耳座和主轴随舱壁，活动轴套和加强边随门。主支柱上端用两轴支承，支架只绕翼下横轴转，支柱另在架内向外转。门边、轮舱顶和支架都为照片拟合，未取得该架飞机的装配公差。

主轮门和机翼使用同一份前后梁位移。闭合和开启时，轴心都要落在弯曲后的舱壁上。检验记录各叶片实际使用的顶点位移修正量，独立从梁端采样反算旋转后的支点，误差门限 0.1 mm。前轮门的铰线随腹部倾斜，交点距离按实际轴向计算。

中间版本的全程扫描发现内外门边缘交叠、折叠时轮叉擦到加强条、上支座与转轴相交。修正门边余量、舱顶厚度和两轴连接后，5 334 帧检查仅剩 26 组关节接合。另取 317 个活动姿态，逐次核对双发动机转子、表针、舱盖支杆搭接和胎面压缩。全机队挂载脚本共 649 项检查，含闪电标准与空载差值 316 kg、六帧录像之间反复跳转和切回空载时的支架显隐。

### 近景投影

机库投影先前统一覆盖 4.2 倍机长或翼展。现在根据机体包围盒在镜头方向上的投影分配阴影范围，地面机位还保留机体投到平台上的影子。闪电前轮门同机位的投影距离由 70.73 m 减至 13.61 m，正后方机位为 32.78 m。保持原有阴影贴图、光源和四倍多重采样。近景仍有轻微的滤波颗粒。此处使用机库主灯，与飞行场景的太阳投影分开。

## 歼‑10A 鸭翼与后机身（U912、U913）

外形比对使用[50655 侧面实拍](https://commons.wikimedia.org/wiki/File:China_-_Air_Force_Chengdu_J-10A.jpg)、[同型近景](https://thelexicans.wordpress.com/2013/12/25/chengdu-j-10-photo-walkaround/)和[分型识别资料](https://www.aircraftrecognitionguide.com/chengdu-j-10)。保留 A 型的腹鳍和四片减速板。轴套、蒙皮接缝、减速伞舱端盖、轮门行程与喷流亮度均为模拟拟合。

旧轴端伸入鸭翼超过 0.1 m，轴的半径在局部超过翼型半厚度。现在[两侧根面和轴孔](../tools/modeler/firebird.ts)都垂直于斜轴，转动件有独立轴孔和随动扭力管。固定段和活动段共用受载位移，角度只施加给鸭翼。两侧垂直轴向的净距均为 8.05 mm。317 个姿态含 64 个受载姿态，记录约 −3.27 至 +6.13 g、鸭翼转角约 ±0.406 rad。634 次两端支点核对的最大误差小于 0.001 mm。

后机身按腹鳍根部和机身曲面生成整流结构。垂尾基部收进减速伞舱，接触截面同步更改。原来按外包盒采样喷流，镜头移动时靠近喷口的采样点成排进出计算区。现在先求出视线在喷流内的区间，再按不透明物的深度截断，沿保留区间做同样的 12 次采样。歼‑10A 的起始截面和喷口调节片共用实际开度。比较初始高度 1 400 m、速度 228 m/s、俯仰 1°，动力指令分别为 0、0.48 和 1，第 1 296 步的俯后和斜后两种视角。

全行程复验还发现舱盖后框擦到固定支座、支柱压缩后机轮碰到套筒和门边。收窄后框支座，缩短固定套筒并延长滑动行程，按收轮空隙将主轮外门最大角从 89.8° 调到 94.8°。相同 4 787 帧的扫描从 7 组干涉候选降至 0，余 10 组关节接合。另核对 1 129 个收放姿态、9 409 条射线和 39 帧跨单侧鸭翼脱离的回放。旧录制的活动件仍使用记录的角度。

## 蒙皮、承力格与挂架（U919、U920）

剪切损伤给出的是一层薄蒙皮的等效破口。过去外形着色器把同一个圆同时切穿机翼上下两面，能让有支撑的挂架看起来悬空。现在[实际蒙皮](../native/shaders/skin.gdshader)与[部件页缺失轮廓](../native/shaders/missing_surface.gdshader)共用[两层判断](../native/shaders/wing_sheet.gdshaderinc)。按切口中心相对翼肋中面的高度选择受损面，保留另一面及尚连通的翼梁。只有材料格达到贯穿状态或部件实际脱离才去掉对应的贯穿区域。旧记录缺少翼段字段时，沿用其已有破口数据。用中面推断破口朝向是近似，翼尖和大弯度段仍需另查。

验证用独立构造的歼‑7G 外翼局部剥离，固定镜头、受力状态和 0.30 m 半径，轮流改变受损面，再增加双面贯穿，最后回到完好帧。两个观察方向各取中心 2 916 个像素。旧版任意一侧剥离后覆盖率均为零。修订后两次单面损伤的覆盖率均为 100%，另一面的平均 RGB 差为零。贯穿时两面覆盖率都为零，回看完好帧恢复到原图。部件页只在对应一面绘制缺口，贯穿时双面可见。

另一项偏差来自[歼‑7G 挂架外形](../tools/modeler/chengdu.ts)。旧外侧支架按下一道翼肋估计高度，中心比实际翼下表面低约 17 mm。新挂架的根部贴合当前截面并止于活动面之前。固定端有通往纵梁的翼肋和两个承力接头。四个挂位共 88 条射线测得安装面搭接约 1.3 至 3.3 mm。单面破损后仍可看到这些连接。测量只覆盖此项支承与外形，不代替全机机构或毁伤验收。

### 同一块蒙皮跨越内外翼（U954、U957）

用 F‑15C 左右翼各构造一块覆盖材料格第 5 至 49 排的分离件，保留 12 列。固定原生正投影视角，分别测量距中线 3 m 和 5.24 m 两个位置的 32 × 32 像素。整块分离件在内、外两处均覆盖 1 024 点。仅保留第 5 至 24 排后，内侧仍覆盖 1 024 点，外侧为 0。倒回上一帧后两处恢复。另将本机相同格全部标为已失去，在此状态下单独复制无面板记录的外翼，两个位置均为 0。此测试验证[显示归属](../native/tests/panel_carrier.gd)，质量分配另由结构模拟检查。

### 歼‑7G 的座舱和轮舱

同一轮扫描查到 32 组与挂架无关的干涉候选。旧舱盖下角在开盖初段越过前风挡，内饰的固定弧框也与外模位置不同。现在[内外玻璃](../tools/modeler/chengdu_glass.ts)共用前风挡分界线、后铰轴和弧框。前缘向后倾斜，下角随盖上翻。内外视角都按记录的开度转到最大 0.72 rad。

前轮收起时滑行灯避开座椅下缘，主轮套筒与活塞同轴，主轮内门先离开密封面再转动。襟翼内根下表面按轮舱边界留出缺口。全程 4 808 帧、61 条活动轨迹，末轮双向检查余 4 组关节接合，没有其余干涉候选。安装位置和间隙按游戏中的轮廓与活动范围拟合，未取得实机公差。

## 透明结构与显示开销（U963、U984）

材质分类跟随零件层级。蒙皮、整流外壳和轮舱门淡化，轮胎、支柱、轮毂、发动机转子、座位、支架和内部设备保留实体。轮舱门上的灯座随门运动，仍按设备显示。切回标准模式后，网格继续使用同一份涂装、纹理和形变输入。分离的支架只从自己的残件记录恢复挂载。空挂架、已断开的挂架和普通卸载分别检查。

在 19 个实装外形上检查材质角色、纹理、支点和切换恢复，含 8 型 AI 飞机。经国号和米格‑29A 在 Vulkan 中另查收起、行程中、完全放下和切回标准。固定镜头下，切换前后两架飞机的标准图像逐像素相同。挂载回归另覆盖挂点故障先到、结构分离先到、空架残件与直接跳到分离后的录像帧。

旧代码为每个表面逐项读回并重填相同的着色器参数，跳帧时也清空每块完好表面的损伤值。现在保持材质实例及参数，切换渲染方式，只重置曾写过损伤的部件。用同一批网格和 16 个原生姿态，依次运行旧、新、新、旧、旧、新共六个进程。每进程预热后取 128 次姿态更新、16 次标准到透明再返回和 32 次完好帧重置。下表给每组 3 轮中位数的中位数，单位为毫秒。

| 机型 | 透明往返，旧 → 新 | 透明往返 P95，旧 → 新 | 更新姿态，旧 → 新 | 恢复完好帧，旧 → 新 |
| --- | --- | --- | --- | --- |
| 经国号 | 50.624 → 0.523 | 51.842 → 0.687 | 0.625 → 0.532 | 2.688 → 0.001 |
| 米格‑29A | 59.525 → 1.132 | 64.397 → 1.307 | 0.827 → 0.758 | 3.242 → 0.002 |
| 歼‑7G | 31.335 → 0.404 | 32.581 → 0.469 | 0.443 → 0.384 | 1.529 → 0.001 |
| A340‑313 | 82.258 → 0.448 | 91.728 → 0.553 | 1.144 → 0.963 | 3.655 → 0.002 |

以上为无窗口模式下的主线程 CPU 测量，不含 GPU 出帧。经国号首次切换仍需初始化，往返中位数 26.4 ms。资源加载约 0.2 至 0.32 秒，未观察到各机型一致的提升。整局帧率和卡顿须在飞行中另测。

## 抬高眼位回看机尾（U704、U705、U708、U940）

旧驾驶席替换了整个前机身和中机身。歼‑8I 视点升高到上限再回头，隔板上方可以直接看到两台发动机的热端。现在装配时检查中机身最前端相对眼位的距离。中段完全在驾驶员后方且避开视点移动范围时，保留这一段实际蒙皮。米格‑29A 和 F‑20 的中段延伸至座位周围，仍按原来的驾驶席切面处理。后视镜继续使用完整机体。结构分离与跳回完好帧均服从部件状态。

原生试验固定初始高度 1 800 m、初速 199 m/s、75% 内油、最大动力，每秒 540 步，取第 288 步。垂直视野 86°，左右转头各 2.599 rad，眼位比标称高 102 mm。第一次保留真实发光面和尾流，第二次只改发光面颜色和尾流可见性。1240 × 775 的图像每隔 3 个像素取样，归一化 RGB 绝对差之和大于 0.19 的点，歼‑8I 向左和向右由 224、228 降至 0、0。两次渲染只用于定位可见表面，飞行中没有关闭发光面和尾流。

另将视野放大至 118°，14 型有内饰的机体共 28 个方向均为零。该项只检查正常机身在指定眼位对后部热端的遮挡。另存 737‑800、轰‑6N、B‑52H 八个非主驾驶席的正视、左后和右后视图，含 B‑52H 上层朝后的工作席。五型座舱操纵件回归覆盖中立、配平、灯光、踏板和回看。幻影 2000‑5 单独核对减速板杆运动并确认没有普通襟翼杆。

## 侧窗、雨滴和窗框（U707、U938、U939）

米格‑29A 和 F‑20 的旧内饰只有前风挡曲面。现在[侧窗和后罩](../tools/modeler/cockpit.ts)从座舱前弧框过渡到外形截面，与外形共用后铰轴。补上后隔框、支座和密封条。歼‑7G 与这两型的座椅后架收进侧窗下沿，头靠、支轨和后舱平台分离。仪表保护片、平显和准直光学件不接收水膜。

水膜以闭合时的玻璃材料坐标为准。曲面沿弧长近似和前后方向排布水滴，平窗把来流投影到各自的平面。着色器按不透明表面的深度和座舱包围盒排除弧框、立柱、仪表台及镜架，折射取样也检查遮挡。座舱包围盒只是近似。水量和结冰沿用飞行状态，未增加新的储水或热量计算。雨刷只在有分区记录时读取刮扫量。

[座舱台架](../native/tests/glazing.gd)覆盖 14 型、237 项装配检查，包括干湿切换、开盖、雨刷和倒放。原生 Vulkan 另在相同飞行帧分别转头 ±0.523 和 ±1.38 rad，视野 71°。为分开观察水膜和天气，测试固定水量 0.016 kg/m²、径流速度 0.209 m/s、横移 0.038 m/s，再仅将累计流动距离增加 20 mm。用同一机位生成不透明件轮廓，关闭镜头泛光，排除距轮廓边缘不足 2 个像素的点。按 3 像素间隔检查 RGB 差之和大于 0.14 的采样点。

米格‑29A 左右正侧窗分别有 10 653、17 910 个点随径流变化。歼‑8I 左右前斜视的 50 332 个舱内实体采样点均未超过阈值。14 型 56 个视图的窗区都有响应，1 420 203 个不透明区采样点中剩 3 个孤立差值，分别在 737‑800 和轰‑6N 的右前斜视。此检查不代表所有日照角度、画质和分辨率。

## 737‑800 的前机身和尾翼（U748、U802、U809、U900）

三视图对照[波音 D6‑58325‑7 Rev C，第 2‑14 页](https://www.boeing.com/content/dam/boeing/v2/airports/acaps/737NG_REV_C.pdf#page=35)的 737‑800W。另用[福州航空 B‑1348 侧照](https://commons.wikimedia.org/wiki/File:20240420_Boeing_737-8AL%28WL%29_of_Fuzhou_Airlines_%28B-1348%29_at_CGO_01.jpg)核对舱窗、前门和垂尾轮廓。保留机鼻至前轮轴 4.09 m。外形图上的线宽、视角和批次均限制了比对精度。截面和整流过渡为拟合。

旧机鼻用前轴反算起点，浮点舍入使第一道截面被排除。改用实际首截面并封住极点。雷达罩分界从距机鼻 1.158 m 前移至 0.898 m，前缘、机腹、左右压力舱和接触剖面一并修正。六片平面玻璃保留共同的内外边界，修改窗框斜率和圆角。前后舱门直边按曲面均匀采样，消除从外面看见的间断。尾门下的黑斑来自撞出收窄截面的矩形地板角，旧角点超出线性插值机身约 172 mm，现已收进舱内。

[网格复核](../tools/boeing_guard.py)向机鼻投射 6 145 条射线，含中心点。内外风挡对应点最大距离约 0.00041 mm。另取客舱、机组和地板 39 098 个点检查是否露出压力壳。垂尾增加随外形收窄的根部过渡，固定端 291 处采样在机背内最少搭接 30.5 mm。整流面与水平安定面根部横向相距 123.86 mm。4 746 帧机构核查余 8 组关节接合。

放下前轮检查左右门上的机号时，发现门前端与机腹之间留有楔形开口。改按机腹前后缘的坡度求一条整体铰线，前轮舱左右各配四组固定耳座、销轴和活动轴套。固定内衬补齐弯曲的机腹与直轴间的余量。相同 4 746 帧复验余 10 组关节接合，没有其余干涉候选。

沿用此前修订的双轴机构，左右共核对 216 组姿态。检修台仅拉、推杆，安定面角均为 0°，升降舵分别为 −21.40° 和 +21.40°。仅保持配平输入时安定面 −4.24°，升降舵 0°。配平并拉杆时两值分别为 −4.24° 和 −21.40°。方向舵单动至 21.50° 时前两者回到零。

飞行复验固定 1 550 m、156 m/s、75% 内油、每秒 540 步，第 432 步分别取中立、纵向杆量 0.32 与方向舵输入 0.6。未给配平时安定面角均为 0°。三组尾部弹性位移分别为 −34、−57.9、−33 mm。第二组升降舵转至 −0.1299 rad，第三组方向舵转至 0.2502 rad。安定面随承载结构产生位移，单独记录这一量有助于分辨操纵面绕轴偏转和机尾挠度。

## 可换涂装（U763、U777）

涂装槽 0 继续使用原机。另选涂装时，[生成器](../tools/modeler/export.ts)按原图集和替换图集成对登记，[原生打包](../native/bake.gd)只另存有变化的颜色层。同一套机体保留原来的粗糙度、金属层、控制面、座舱、骨架及受损状态。其他飞机和已脱离的部件持有各自的材质实例。旧录制未选择涂装时，原机仍使用出厂图集。

| 机型和编号 | 用作外观比对的时期 | 模型中的识别项 |
| --- | --- | --- |
| 737‑800，0 | [福州航空 B‑1348，2024 年](https://commons.wikimedia.org/wiki/File:20240420_Boeing_737-8AL%28WL%29_of_Fuzhou_Airlines_%28B-1348%29_at_CGO_01.jpg) | 原红白色带、前后舱门、尾翼、翼梢和机号，补前轮门数字 |
| 737‑800，1 | [中国南方航空 B‑5743，2014 年北京](https://commons.wikimedia.org/wiki/File:B-5743_-_China_Southern_Airlines_-_Boeing_737-81B%28WL%29_-_PEK_%2817004279576%29.jpg) | 跨雷达罩的深蓝腰线、细色边、木棉尾徽、机翼和前轮门编号 |
| 737‑800，2 | [山东航空 B‑5350，青岛](https://commons.wikimedia.org/wiki/File:B-5350_-_Shandong_Airlines_-_Boeing_737-85N%28WL%29_-_TAO_%2815002102649%29.jpg) | SDA、橙色飘带、深蓝尾翼、翼梢与编号 |
| 737‑800，3 | [东方航空云南 B‑1791，2019 年 12 月](https://commons.wikimedia.org/wiki/File:B-1791_Boeing_737-89P%28WM%29_China_Eastern_Airlines_20191207.jpg) | 对照照片中的橙色孔雀、羽翎、云纹及飞燕标志。机号另据[民航局通报](https://www.caac.gov.cn/XXGK/XXGK/TZTG/202204/t20220420_212895.html)核实 |
| 米格‑29A，0 | 旧版灰绿迷彩 | 保留原来的 217 号图样和识别符号，未据此认定实机身份 |
| 米格‑29A，1 | [2016 年元山展演的 555 号，第 1、4、5 页](https://www.4aviation.nl/wp-content/uploads/2016/12/North-Korea-oct16-Target-Magazine-Li-Yu-Wu.pdf#page=1) | 灰蓝斑块、浅青下表面、进气侧红号和后机身星徽。[AirHistory](https://www.airhistory.net/photo/976498/555)与[Airfighters](https://www.airfighters.com/photo/181827/M/North-Korea-Air-Force/Mikoyan-Gurevich-MiG-29A-9-12A/555/)对亚型标注不一致。仅将展演配色移植到现有机体 |

标记、色块与字形均为项目重绘。资料中模糊的小字仅表现大小与位置。上述年份表示照片拍摄时期，不代表当前在役状态。涂装不改变设备或载荷。其余型号需要分别核对机号、机身和尾面图集。

换装复验先保留一架同型原机作对照，逐套切换透明结构、标准显示和分离件，最后输入负数及越界编号，再比较恢复后的原机图像。这两型共完成 2 040 项无窗口检查和 2 124 项原生图形检查。恢复后两型的侧视图与原图逐像素一致。相同机型进入另一场景时复用最近一套已解码图集。在本机 Vulkan 测量中，737 三套首次指定需 51 至 58 ms，米格约 159 ms。同一套再次指定均小于 0.2 ms。未包含读取机体、相机运动或场景加载。多人数据与存档另需整包联测。

## 幻影 2000‑5EI（U746、U812、U864、U865）

以[2046 号左侧实拍](https://commons.wikimedia.org/wiki/File:ROCAF_Mirage_2000-5EI_2046_Taxiing_at_Hsinchu_AFB_after_Flying_Past_20151121b.jpg)为整体参照，另对照[2035 号舱盖开启近景](https://commons.wikimedia.org/wiki/File:ROCAF_Mirage_2000-5EI_2035_Taxiing_at_Hsinchu_AFB_Runway_Head_Close_up_20120602.jpg)和[同批次右前斜视](https://commons.wikimedia.org/wiki/File:Mirage_2000-5EI_Front_View_20111015a.jpg)。按这些照片调整弧框、下缘金属带、舱内支架、机背色块、应急标记和半锥前端。照片中的中线油箱未加入本机的模拟配置。附装和连杆形状为拟合，设备版本仍见[机队审查](fleet-review29.md)。

原前弧框碰到固定风挡，前轮收起时也穿过两侧进气道的下折边。旧自动检查还把组合开盖当作纯平移，规定导轨单独至少移动 150 mm。当前开盖保留约 143.6 mm 的短导向行程，随后绕轴转动。现在逐帧核对轨道、实际转角以及运动总成最前端的位移。纯滑动舱盖继续要求超过 150 mm。另加卡滞、错轴和行程不足的反例，12 项测试均通过。

[座舱模型](../tools/modeler/mirage_glass.ts)的两根后支杆原先悬在玻璃下方。现有支承从固定平台连到后框，两端随记录的开度重新定位。套筒和内杆全程有搭接，支点间距约 349 至 572 mm。计入密封条和活动支撑，保持 5 069 帧的比较条件，从 5 组干涉、1 组待查降到仅余 6 组关节接合。飞行和台架测量另有 288 个连续姿态，按相反顺序重现其中 41 个。最大翼梁位移约 64.1 mm。2 303 次转子位置核对与 4 个支杆组件的往返验证均通过。

[进气道和挂架复验](../tools/mirage_guard.py)从左右前方各投射 5 629 条直线。原模型每侧有 777 个采样点先遇到机身，331 个点遇到翼根。按进气道内轮廓切开重叠面后，每侧仅遇到 4 172 处管壁和 1 457 处半锥。六个安装面从统一高度改为随实际机翼、进气道和机身取形。144 个位置测得搭接约 3.02 至 3.53 mm。空载、练习、标准、混合展示的已用挂位分别为 0、2、4、6。机翼下两处可挂现有练习件，标准预设使用四个机腹位置。

以驾驶员设计眼位向四块显示器和平显各取 2 809 个视点，合计 14 045 条视线均通过。原生驾驶席另检查 10 根表针、25 个操作件、陀螺和大气数据失效及断电。平行移位后高位显示的公共发光点为 1 969 / 1 970。驾驶开放状态以发行包清单为准。

## B‑52H 60‑0024（U751、U808、U864、U865）

以[60‑0024 起飞照片](https://commons.wikimedia.org/wiki/File:B-52H_Stratofortress_60-0024_Oct._14,_2019.jpg)和[三视轮廓](https://commons.wikimedia.org/wiki/File:Boeing_B-52H_Stratofortress_3-view_line_drawing.png)核对 H 型机鼻与机身的关系。另对照[60‑0059 正视](https://commons.wikimedia.org/wiki/File:Boeing_B-52H_USAF_60-0059_front_ETNG.jpg)、[同机前斜近景](https://commons.wikimedia.org/wiki/File:60-0059-LA_B-52H_Stratofortress_96BS_AF_USA_cocokpit--Geilenkirchen_2007_P1010469_%2850852821197%29.jpg)和[另一架 H 型的近景](https://commons.wikimedia.org/wiki/File:Boeing_B-52H_nose_at_RIAT_1999.jpg)。机鼻曲率和舱侧标记取照片比例，细小开口及附件形状仍为外观拟合。

旧机鼻向前下垂，分色形成一个单独的深色锥体，机腹有两排球形凸起。现在[机鼻截面](../data/shells/B-52H.json)与接触表一起修订，前端相对模型原点从 −0.30 m 抬到 +0.136 m。保留机长、两名驾驶员和其余三个工位的眼位、轮轴与发动机位置。两侧盖板随壳面收尖，机腹的两组整流罩沿多个截面过渡到下表面。

[内外共用的十二块玻璃](../tools/modeler/strato_nose.ts)按各自平面重排。前风挡、转角窗、后段带圆角的小窗和顶窗分别与壳体开口相接。内外网格对应点误差小于 0.001 mm。两名驾驶员每一侧的视线在外模和内饰中分别合计 2 320 条，抽检均未被实体挡住。乘员、座椅和舱内设备共 20 276 个网格点对照接触截面，最小侧向余量约 31.7 mm。

驾驶席上方的释放板曾绕整架飞机的原点转动，穿过两层乘员。现在从本地支座起算导向与转角。轮舱内门将铰轴移到实际三角面切口，左右间留固定龙骨。旧模型 6 224 帧查到 8 组干涉和 8 组待查。中间方案的两片内门越过垂直位置后互相扫到。修正支点和龙骨宽度后，同一批姿态余 20 组关节接合。另查 349 个姿态、2 792 个转子角度和六组轮载。机内三种工况记录 53 根表针、12 个显示面和 41 个活动件。五个工位另保留正视、左后和右后图像。

两支前窗雨刷沿用[物理组的供电和停放状态](physics30.md)。在 450 m、170 m/s、每秒 540 步的阵雨试验中，关、低、高三档分别在第 81 步读取 0、0.09475、0.26604 的归一化行程。B‑52H、737‑800 与轰‑6N 每型取 99 次实时姿态再倒序重现，共 594 个姿态，内外轴线与输入相符。此轮玻璃装配复验更新至 240 项。B‑52H 的四组前斜和侧向遮挡复验在右侧有 1 个采样点超过阈值。

## 歼‑12 的轮地接触、座舱盖与翼下支架（U787、U813）

福州义序 08、晴、75% 内油、540 Hz。原生试验分别从冷舱和热机开始，在第 0 和第 1 步读取离地高度、机体姿态、三轮法向载荷和支柱压缩量。把每个车轮的实际网格顶点变换到该姿态，测其沿重力方向到支撑面的最小距离。无外挂时首帧高度 1.2190 m，前、左、右轮各约 6,562、16,357、16,357 N。换为标准挂载后高度为 1.2148 m，三轮各约 6,805、16,971、16,971 N。24 次轮面测量的偏差都小于 0.007 mm。这是同一求解位置和显示网格的数值对照，不代表地形测量精度。试验台用局部支撑平面检查轮胎，主页还需单独检查跑道地景及预览姿态。

支架旧版靠翼底一个点定位，翼面有弦向和展向曲率，贴合面两头可见透光。现在两种支架分别沿固定翼段下表面放样，在襟翼前收口，下侧补与展示件接触的承托。左右各两种配置，每种取 3 列 × 21 排，252 个位置逐点射线检查。上缘埋入蒙皮 3.71–4.01 mm，下缘与展示件都有交叠。这里只检验模型接缝。固定机位另拍空挂、演示件与副油箱在 164 m/s 起飞行 432 步后的受载姿态，三次读数依次为 5.10、5.37、6.08 g。

前窗框和移动前弓沿同一倾斜分缝收边，后部枢轴移至舱盖顶部，内外模型共用断面。根据压缩极限缩短固定支柱下端，并延长滑杆，给轮胎和轮叉留出空间。内舱门先离座再回转。4,842 帧双向收放、开合与压缩试验从 18 处干涉及 3 处待复核降到仅余 9 组连接副。另跑 281 个机构及受载姿态，法向载荷因数覆盖 −2.38 至 4.72 g。驾驶席雨滴试验左右两侧均无溢出。

## F‑15C 全动平尾（U827）

![F-15C 6.95 g 姿态下的平尾根部与转轴](media/dec30/eagle-axis.webp)

*图 6　F‑15C 在约 6.95 g 的一帧。用平尾根部检查尾轴仍与机身相连。*

上版已把粗黑固定轴换成随平尾运动的芯轴。重新以两侧网格逐帧互查，发现平尾首站仍埋在整流罩和垂尾根部。现在平尾根肋距对称面从 1.746 m 改为 1.862 m，物理接触剖面和显示用同一站点，转轴位置、尾翼外端、发动机与机鼻不变。尾部整流罩的外缘向内收，轴套与转动芯轴分开建模。这些是面向模拟接缝的拟合尺寸。

在 281 个维护台与试飞姿态中，左右平尾分别扫过相反的偏角，轴心随结构上下位移 −76.1 至 76.8 mm。按实际位姿对尾翼和机体双向作边与面的相交检查，平尾外皮、根肋与机身之间的交点为零。轴套和芯轴仍相互咬合，另查芯轴位置和两侧蒙皮的包覆，不把整个支点区排除。原生维护台与试飞图包含正负行程、回中和两侧俯仰视角。1,250 m、198 m/s、初始俯仰 1°、540 Hz 下，各飞 432 步后法向载荷因数为 1.78、6.95 和 −2.05 g。4,795 帧收放与开合检查剩余 7 组连接副。

## 轰‑6N 的顶舱盖和主轮架

顶舱盖内外视图都保留原蒙皮的曲率和纹理，把密封条连同舱盖抬离切口 3.8 mm，原先闭合时与固定壳面重叠的圆边已分开。6,235 帧收放、转向、开合与压缩检查只余 18 组连接副。281 个综合姿态的轮轴和收放行程检查通过。驾驶席雨滴对照中，右窗台的 73,262 个固定像素有 1 个超过运动阈值，另外三个机位均为 0。

落地时旧式轮架记录相对机体的总压缩量。例如复测中左主轮支座随翼下挠 55.97 mm，总压缩量 167.52 mm。若在总压缩上再加支座挠度，会把显示位置和预期轮心相差近 56 mm。检查器现在区分整机高度与支座相对行程。带活塞、轮胎、缓冲器分项的支柱保留局部行程和支座位移。另测了未接地、未放下、挠度超过压缩量以及独立支柱四种反例。

## 安‑22 的前轮舱

原先后半对舱门把两侧的驱动方向反用，轮子经过时自由边向上撞入舱壁。现在两段都从外侧铰接，后段依照自己的短行程信号打开，并在车轮通过后回到关闭位置。每块门布置三处沿斜铰轴分布的滑动轴套及固定导向座。舱门离座后，转轴仍可从下方追到舱壁。

5,421 帧复查，7 组干涉清除，32 组连接副保留。另在 120 Hz 维护台从收上状态放轮，行程到达约 10.2% 时核对两块后门的自由边都在铰轴下方。初开、过中位、全放和返程各拍正面、下方或侧后视角，增加了 198 个综合机构姿态。该机仍按 AI 运输机验收。

## 前窗弓、活动盖和尾部的近景复查

米格‑29A、F‑20 和 F‑5A 按各自的座舱断面重排挡风玻璃与活动盖的分界。在倾斜前弓内侧加回折压条，后弓转回固定压力框上方，侧围有独立的内挡边。米格和 F‑20 的驾驶席按相应机型的眼位换算同一个轴心。外观比对采用 [波兰米格‑29A 的右前视图](https://commons.wikimedia.org/wiki/File:105_Polish_Air_Force_MiG-29A_Fulcrum_ILA_Berlin_2016_01.jpg)和 [F‑20 82‑0062 的侧面](https://commons.wikimedia.org/wiki/File:F-20_Northrop_colors_in_flight.jpg)。照片用于核对座舱与机背轮廓，轴心与扣合量按模型行程拟合。

歼‑7G 的弓框下端比上端更靠后。旧检查把两个不同高度的纵向极值相减，测不到真正的接缝宽度。新检查在同一高度验证前后两片玻璃就座，定位容差仍为 1 mm。对弓框单独作 73 × 21 条射线检查，屏蔽座舱家具、机体和透明玻璃。歼‑7G 原有 165 条射线漏过两道圆形胶条，增加连续内衬后全部覆盖。四型合计 6,132 个点都能命中压条或框架。歼‑7G、F‑20 与米格‑29A 各四个驾驶席雨滴机位，固定遮挡区均无像素超过变化阈值。

米格‑29A 旧版短轴把机身坐标又当作平尾局部坐标使用，钢件偏到了翼尖附近。新模型将芯轴和外套分开，旋转轴只换算一次。343 帧中两侧轴心随结构位移覆盖 −57.8 至 57.9 mm，平尾外皮和机身双向相交为零。F‑5A 的主轮舱开口与舱门后缘改在内襟翼之前收口，按轮胎外包面修正盖板弧度，后舱架降到活动盖下方。

| 机型 | 密集收放与开合 | 仅剩连接副 | 综合姿态 |
| --- | ---: | ---: | ---: |
| 歼‑7G | 4,808 | 4 | 281 |
| 米格‑29A | 6,941 | 17 | 343 |
| F‑20 | 4,578 | 10 | 281 |
| F‑5A | 4,816 | 8 | 241 |

米格‑29A、F‑20 和 F‑15C 各用 610 个姿态复验舱盖开合、离座、座椅脱离和前后跳帧。内外舱盖变换最大误差小于 0.001 mm。F‑5A 只验外部视角。

## 五型外部乘员及脚窝

F‑20、米格‑29A、歼‑7G、歼‑12 和 F‑5A 的外部乘员现有曲面护目镜、镜框、耳罩、面罩、波纹软管、肩带、调节扣、手套和靴子。衣料与盔色按机型配色。米格参考 [K‑36DM 馆藏座椅](https://commons.wikimedia.org/wiki/File:K-36DM_ejection_seat.jpg)的深色头靠和侧垫，并比对 [ZSh‑7 系列头盔的公开照片](https://commons.wikimedia.org/wiki/Category:ZSh-7)。这些是外观拟合，不能据此识别具体装备批次。手脚为就座姿态，没有引入新的操纵动作或弹射时序。

三型原座舱存在上机身和假地板横穿躯干的问题。现在按眼位切出容纳座椅的开口，补上侧壁、台面和前后隔板。F‑20 的电源和电池保留原包络尺寸、纵向站位和承载分区，向两侧下移，检查各顶点均有外壳覆盖。歼‑7G 与歼‑12 座舱紧靠前轮舱，缩短椅背下端，降低座盆厚度，靴子向前伸到轮舱顶板上方。检查器分别检查座椅、头盔、乘员、前轮舱和透明罩的实际网格。

每型在头盔上方取 223 个点。闭合时抽样所得最小净空，歼‑12 为 116.52 mm，F‑5A 为 120.41 mm，F‑20 为 123.69 mm，歼‑7G 为 127.17 mm，米格‑29A 为 132.60 mm。五型均未检出头盔与头靠、乘员与玻璃或乘员及座椅与前轮舱壁的边面穿插。四个可驾驶机型各复测 610 个舱盖、离座和回放姿态，并检查左右窗台与侧窗雨膜。五型外模、驾驶席、图标和米格附加涂装文件合计从 177.75 MiB 增至 179.22 MiB。

## 机队动作和动力安装复核

综合动作检查覆盖 19 型、4,930 个姿态。密集机构检查另覆盖 97,428 帧，253 组接触均归入连接副。逐型核对了原始网格、烘焙场景、机构记录和起落架参数的 SHA‑256，避免混用修正前后的样本。

动力检查逐个计数排气通道和可调喷口，并检查固定喷口机型的风扇。当前机队的加力型动力单元各有一组活动喷口。轰‑6N 的 2 个 D‑30KP‑2 和 B‑52H 的 8 个 TF33 采用固定出口。安‑22 单独检查螺旋桨和变距动作。

B‑52H 的综合扫描还要求两侧的每块滚转扰流板都实际抬起，机翼没有另加副翼。该机的 281 个综合姿态通过。独立机构检查在 349 个采样时刻逐台核对 2,792 个风扇相位，分别验证扰流板和六组起落架。机队综合扫描与密集收放相交检查各自保留原始记录。

### 收轮后从机外能看到什么

先在无外挂、舱盖关闭、起落架完全收上时，从正侧、上下、前后和斜向十个方向作正交射线检查。初查中 19 型有 5 型出现内构或收起轮组的可见点。按点位回到机体坐标，分别处理下列部位。

| 机型 | 原因及处理 |
| --- | --- |
| F‑20 | 翼根门铰链处有一条空隙，前轮舱顶在尖鼻处过高。调整门边和舱顶坡度，让翼内梁缘随翼厚递减，补齐尾喷口外圈。 |
| F‑5A | 机翼内段的轮舱端壁没有延伸到外侧，反方向斜视能看到轮胎。补上前后端壁和对合边，让轮舱顶部的隆起在襟翼前收平。两型的腹鳍都补成有厚度的双面构件。 |
| 歼‑7G | 前舱外缘和左右主舱的内侧缺少回折边。补齐舱口，校准两扇门合拢时的间距，修正进气唇与内壁的朝向。 |
| 幻影 2000‑5 | 机体蒙皮已给弯曲进气道让位，内部环框仍跨过开口。让框架沿同一进气道剖面收口，补主轮内门密封。 |
| 737‑800 | 把前门外侧铰链和蒙皮包边留在前机身，深处内壁单独受检。主轮外侧盖板与轮口配合，接地压缩时让开轮胎肩部。尾锥椭圆截面经短过渡接入辅助动力装置出口。 |

737 的轮底保持敞开。沿两个轮心周围各取 36 条向上的射线，第一落点都在轮组。改从侧面取 276 条水平射线，第一落点均在轮组之外。压缩回归中，第一版加高的外缘碰到轮胎，重新收低转角后 4,746 帧仅余 10 组连接副。

标准 180 分辨率检查覆盖 19 型，另对表中五型加跑 360 分辨率。两组均无达到报告阈值的内构外露、异常轮组外露或舱门间隙。背面朝向候选仍单独列出，包含双面构件。这些是离散射线和离散姿态结果，无法证明任意距离与视角下的完整性。

把更密的采样扩展到其余机型后，经国号在翼根首个活动翼段站位露出了翼肋。旧模型把 3 mm 间距从前缘贯通到后缘。现在只在前缘装置和襟翼的内端保留活动余量，两段固定蒙皮共用同一肋位。首站前后合计 36 mm 的展向范围内，从上下两侧分别向左右翼取样，每面每翼 19 × 48 条射线。旧型第一组就有 144 条射线漏过，新型 3,648 条均命中对应蒙皮。另回看了吊点损坏、卸下副油箱和外翼脱落的 52 个样本与 9 次跳转。

歼‑12 和 F‑15C 各收窄了内外门之间的缝隙，复查开门顺序、低位压缩和返程。三型均通过 180 和 360 两档，密集机构检查分别保留经国号 4,803 帧、歼‑12 4,842 帧和 F‑15C 4,795 帧。

| 经国号翼根下侧 | 歼‑12 轮舱与舱门合缝 |
| --- | --- |
| ![经国号的固定翼根](media/dec30/ck1-root.webp)<br>*图 7　沿经国号翼根向外看，固定翼肋与活动段的开缝在不同位置结束。* | ![歼‑12 收轮后机腹](media/dec30/j12-belly.webp)<br>*图 8　歼‑12 轮舱关闭后沿机腹核对两扇门的对合线。* |

米格‑29A 的前轮舱与主轮舱沿固定舱壁增加回折边，避开内侧进气道。初次尝试把门片加宽，静止时看不到内部件，但在收放过渡中碰到机壳，因此保留原活动门片的活动间距。最终 6,941 帧只余 17 组连接副。再从维护台和综合动作中的收起状态分别检查，两档均通过。至此 19 型在综合动作的收起姿态下均复查了两档外壳。

![米格‑29A 收起起落架后，固定门框与活动门片在进气道内侧相接](media/dec30/mig-belly.webp)

*图 9　米格‑29A 的新回折边在固定舱壁上，活动门片仍沿原铰轴收放。*

[逐型检查表](airframe30-coverage.csv)记录 19 个已烘焙外模的 SHA-256、97,431 帧机构扫描、253 组连接副和 4,930 个综合姿态。180 和 360 两档采样都没有达到判定阈值的内构或轮舱外露。360 档另有 716 个背面朝向候选像素，包含双面构件。采样结果不保证任意姿态、距离和角度均无缺口。

### 机背和两侧边条的断面归属

F‑20 的整条机背整流罩原先随机头移动，F‑CK‑1A 从机翼延伸到座舱两侧的边条原先全归翼根。机身断开后，两者都会在断口上方留下细长的蒙皮。现在烘焙时按原机体截面切分固定蒙皮。两边共用切点、法线和纹理坐标，活动盖、轮组和断裂时机仍由原有机构与物理状态驱动。

在完整模型上，`tools/model_guard.py` 分别核对 F‑20 中、后机身交界的 73 个接缝样本，以及 F‑CK‑1A 前机身与左右边条交界的 243 个样本。同输入、同镜位的原生飞行复拍中，第 285 步的 F‑20 机背随中、后机身分离，第 6384 步的 F‑CK‑1A 前段边条随机头离开。再飞 270 步（540 Hz 下半秒），已独立的前轮组从机腹前方移到画面左下。两型各复查 281 个活动姿态，另扫过 4579、4804 帧机构行程。

## 复现

按[构建说明](build.md)在独立数据目录准备生成器、原生扩展和座舱。以下示例在仓库根目录执行，摄影命令需要图形设备。摄影记录写入忽略的构建目录，每一轮使用新名称。

```sh
node tools/bake.mjs Su-15TM Su-15TM.pit
python tools/skin.py --rays 96 Su-15TM Su-15TM.pit
godot --headless --path native -s res://bake.gd -- Su-15TM Su-15TM.pit
python tools/check_flagon.py
godot --headless --path native -s res://tests/flagon_motion.gd
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation Su-15TM
python tools/crossing.py Su-15TM articulation
python tools/test_articulation.py
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- sweep30 Su-15TM
node tools/bake.mjs J-8I J-8I.pit
python tools/skin.py --rays 96 J-8I J-8I.pit
godot --headless --path native -s res://bake.gd -- J-8I J-8I.pit
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation J-8I
python tools/crossing.py J-8I articulation
godot --headless --path native -s res://tests/shenyang_tape.gd
godot --path native --audio-driver Dummy -s res://tests/shenyang_review.gd -- --pit
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- hood30 J-8I
godot --headless --path native -s res://tests/carried_stores.gd
godot --headless --path native -s res://tests/lightning_motion.gd
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation Lightning-F6
python tools/crossing.py Lightning-F6 articulation
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- cheeks30 Lightning-F6
node tools/bake.mjs J-10A J-10A.pit
python tools/skin.py --rays 96 J-10A J-10A.pit
godot --headless --path native -s res://bake.gd -- J-10A J-10A.pit
godot --headless --path native -s res://tests/firebird_motion.gd
python tools/firebird_guard.py
godot --headless --path native -s res://tests/firebird_tape.gd
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation J-10A
python tools/crossing.py J-10A articulation
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- foreplane30 J-10A
node tools/bake.mjs J-7G J-7G.pit
python tools/skin.py --rays 96 J-7G J-7G.pit
godot --headless --path native -s res://bake.gd -- J-7G J-7G.pit
python tools/check_j7_hangers.py
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation J-7G
python tools/crossing.py J-7G articulation
godot --path native --audio-driver Dummy -s res://tests/detail_review.gd -- chengdu30 J-7G --loaded --views=front,sill,main,bearing,nose,open
godot --path native --audio-driver Dummy -s res://tests/wing_layers.gd -- surfaces30
godot --path native --audio-driver Dummy -s res://tests/panel_carrier.gd -- carrier30
godot --headless --path native -s res://tests/rig_cost.gd
godot --headless --path native -s res://tests/rig_layers.gd
godot --path native --audio-driver Dummy -s res://tests/rig_layers.gd -- cut30 F-CK-1A MiG-29A
godot --headless --path native -s res://tests/mirror_visibility.gd -- MiG-29A F-20 B737-800 F-15C B-52H Su-15TM F-CK-1A J-7G J-8I J-10A J-12 H-6N Lightning-F6 Mirage-2000-5
godot --path native --audio-driver Dummy -s res://tests/seat_sight.gd -- rear30 --check J-8I
godot --path native --audio-driver Dummy -s res://tests/seat_sight.gd -- wide30 --check --wide --crew
godot --path native --audio-driver Dummy -s res://tests/cockpit_feedback.gd
node tools/bake.mjs MiG-29A.pit F-20.pit J-7G.pit
python tools/skin.py --rays 96 MiG-29A.pit F-20.pit J-7G.pit
godot --headless --path native -s res://bake.gd -- MiG-29A.pit F-20.pit J-7G.pit
godot --headless --path native -s res://tests/glazing.gd
godot --path native --audio-driver Dummy -s res://tests/seat_sight.gd -- rain30 --rain --mask --check --wide --crew
node tools/bake.mjs B737-800 B737-800.pit
python tools/skin.py --rays 96 B737-800 B737-800.pit
godot --headless --path native -s res://bake.gd -- B737-800 B737-800.pit
python tools/boeing_guard.py
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation B737-800
python tools/crossing.py B737-800 articulation
godot --path native --audio-driver Dummy -s res://tests/boeing_tail.gd -- trim30
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- bow30 B737-800
node tools/bake.mjs B737-800 MiG-29A
python tools/skin.py --rays 96 B737-800 MiG-29A
godot --headless --path native -s res://bake.gd -- B737-800 MiG-29A
godot --headless --path native -s res://tests/livery_check.gd
godot --path native --audio-driver Dummy -s res://tests/livery_check.gd -- paint30
node tools/bake.mjs Mirage-2000-5 Mirage-2000-5.pit
python tools/skin.py --rays 96 Mirage-2000-5 Mirage-2000-5.pit
godot --headless --path native -s res://bake.gd -- Mirage-2000-5 Mirage-2000-5.pit
python tools/test_articulation.py
python tools/mirage_guard.py
godot --headless --path native -s res://tests/mirage_motion.gd
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation Mirage-2000-5
python tools/crossing.py Mirage-2000-5 articulation
godot --path native --audio-driver Dummy -s res://tests/mirage_views.gd -- delta30
godot --path native --audio-driver Dummy -s res://tests/mirage_deck.gd -- delta30pit
node tools/bake.mjs B-52H B-52H.pit
python tools/skin.py --rays 96 B-52H B-52H.pit
godot --headless --path native -s res://bake.gd -- B-52H B-52H.pit
python tools/strato_guard.py
godot --headless --path native -s res://tests/strato_motion.gd
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation B-52H
python tools/crossing.py B-52H articulation
godot --path native --audio-driver Dummy -s res://tests/strato_views.gd -- strato30
godot --path native --audio-driver Dummy -s res://tests/deck_survey.gd -- strato30pit B-52H
godot --path native --audio-driver Dummy -s res://tests/screen_wipers.gd -- wiper30
node tools/bake.mjs J-12 J-12.pit store-12 store-23
python tools/skin.py --rays 96 J-12 J-12.pit store-12 store-23
godot --headless --path native -s res://bake.gd -- J-12 J-12.pit store-12 store-23
python tools/nanchang_guard.py
godot --path native --audio-driver Dummy -s res://tests/movement.gd -- J-12
python tools/model_guard.py J-12
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation J-12
python tools/crossing.py J-12 articulation
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- nanchang30 J-12
godot --path native --audio-driver Dummy -s res://tests/seat_sight.gd -- nanchang30 --check --mask --rain J-12
node tools/bake.mjs F-15C
python tools/skin.py --rays 96 F-15C
godot --headless --path native -s res://bake.gd -- F-15C
godot --path native --audio-driver Dummy -s res://tests/movement.gd -- F-15C
python tools/model_guard.py F-15C
python tools/tail_roots.py F-15C
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- eagle30 F-15C
node tools/bake.mjs H-6N H-6N.pit
python tools/skin.py --rays 96 H-6N H-6N.pit
godot --headless --path native -s res://bake.gd -- H-6N H-6N.pit
python tools/test_articulation.py
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation H-6N
python tools/crossing.py H-6N articulation
godot --path native --audio-driver Dummy -s res://tests/seat_sight.gd -- badger30 --check --mask --rain H-6N
godot --path native --audio-driver Dummy -s res://tests/movement.gd -- F-5A H-6N B-52H An-22
godot --path native --audio-driver Dummy -s res://tests/movement.gd -- F-20 MiG-29A F-15C F-CK-1A
godot --path native --audio-driver Dummy -s res://tests/movement.gd -- B737-800 Trident-1E Tu-154 A340-313
godot --path native --audio-driver Dummy -s res://tests/movement.gd -- J-12 J-8I J-7G J-10A
godot --path native --audio-driver Dummy -s res://tests/movement.gd -- Su-15TM Lightning-F6 Mirage-2000-5
node tools/bake.mjs An-22
python tools/skin.py --rays 96 An-22
godot --headless --path native -s res://bake.gd -- An-22
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation An-22
python tools/crossing.py An-22 articulation
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- truck30 An-22 H-6N
node tools/bake.mjs F-5A MiG-29A MiG-29A.pit F-20 F-20.pit J-7G J-7G.pit
python tools/skin.py --rays 96 F-5A MiG-29A MiG-29A.pit F-20 F-20.pit J-7G J-7G.pit
godot --headless --path native -s res://bake.gd -- F-5A MiG-29A MiG-29A.pit F-20 F-20.pit J-7G J-7G.pit
godot --path native --audio-driver Dummy -s res://tests/movement.gd -- F-5A F-20 MiG-29A J-7G An-22
python tools/model_guard.py F-5A F-20 MiG-29A J-7G An-22
python tools/tail_roots.py F-15C MiG-29A
godot --headless --path native -s res://tests/canopy.gd -- F-20
godot --headless --path native -s res://tests/canopy.gd -- MiG-29A
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- hoods30 F-5A F-20 MiG-29A J-7G An-22
python tools/crew_guard.py
godot --headless --path native -s res://tests/canopy.gd -- J-12
godot --headless --path native -s res://tests/canopy.gd -- J-7G
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- crew30 F-20 MiG-29A J-7G J-12 F-5A
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- shell30 F-20 F-5A J-7G Mirage-2000-5 B737-800
godot --path native --audio-driver Dummy -s res://tests/airframe_review.gd -- joints30 F-CK-1A J-12 F-15C
godot --headless --path native -s res://tests/chingkuo_tape.gd
python tools/model_guard.py F-CK-1A J-12 F-15C
python tools/shell_audit.py F-5A H-6N B-52H An-22 F-20 MiG-29A F-15C F-CK-1A B737-800 Trident-1E Tu-154 A340-313 J-12 J-8I J-7G J-10A Su-15TM Lightning-F6 Mirage-2000-5 --res 360 --strict
python tools/shell_audit.py F-5A H-6N B-52H An-22 F-20 MiG-29A F-15C F-CK-1A B737-800 Trident-1E Tu-154 A340-313 J-12 J-8I J-7G J-10A Su-15TM Lightning-F6 Mirage-2000-5 --strict
```

| 歼‑12 轮地位置 | 翼下安装与载荷 |
| --- | --- |
| ![热机原地](media/dec30/J-12-hot-ground.webp)<br>*图 10　歼‑12 热机停放时检查主轮胎面与地面的接触。* | ![受载时导轨与挂架](media/dec30/J-12-station-12-load.webp)<br>*图 11　改变载荷后，导轨和挂架仍接在同一段机翼上。* |

| 米格‑29A 飞行员 | 歼‑12 飞行员 |
| --- | --- |
| ![米格‑29A 右侧近照](media/dec30/mig-crew.webp)<br>*图 12　右侧机位对照米格‑29A 的座椅位置、头盔和面罩。* | ![歼‑12 面罩与肩带](media/dec30/j12-crew.webp)<br>*图 13　狭窄座舱内的歼‑12 飞行员，肩带从座椅上部引出。* |

## 737‑800 的三段式主起落架舱门

主轮旁的三块门板有不同的支承。外门绕翼下铰链转动，中门跟着支柱运动，有圆弧缺口的内门则铰接在中门下缘。收起后仍能从机腹看到两边外侧轮面。旧模型将三块板装在同一根轴上，减震支柱一压缩，弧口就遮住了轮毂。现在各板按各自的连接位置和同一条收放行程运动。

| 实机主轮放下 | 同一涂装的模拟机 |
| --- | --- |
| ![福州航空 B-1348 在郑州新郑](../native/reference_aircraft/B737-800.webp)<br>*图 14　福州航空 B‑1348。此时主轮已离地，可看轮胎和门板的相对位置。* | ![福州航空涂装的 737 落地压缩状态](media/dec30/738-door-wide.webp)<br>*图 15　模拟机在地面承重，减震支柱比左图短。* |

实拍来自 [Windmemories 的郑州新郑机场照片](https://commons.wikimedia.org/wiki/File:20240420_Boeing_737-8AL%28WL%29_of_Fuzhou_Airlines_%28B-1348%29_at_CGO_01.jpg)，按 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) 使用。[照片来源和改动](aircraft-photographs.md)另有完整记录。对照图用于检查轮胎露出范围，单张照片不能量出机构行程。

| 旧版压缩状态 | 修改后同一状态 |
| --- | --- |
| ![旧版低垂的半圆门](media/dec30/738-door-before.webp)<br>*图 16　旧版弧口两角延伸至轮轴下方。* | ![修改后主轮门接地净空](media/dec30/738-door-loaded.webp)<br>*图 17　主轮承重时，胎肩与门板之间仍有间隙。* |

| 收轮途中 | 上锁后从下方观察 |
| --- | --- |
| ![三片门板与转动中的主轮](media/dec30/738-door-travel.webp)<br>*图 18　支柱和中门一起向内转，弧口让开外侧轮胎。* | ![轮面外露且支柱槽闭合](media/dec30/738-door-up.webp)<br>*图 19　左右支柱槽闭合，两侧外轮面保持可见。* |

![737 前轮与左右两块舱门](media/dec30/738-nose-loaded.webp)

*图 20　前轮放下，两片门板分居轮组两侧，注册号尾数在外侧门上。*

以金门尚义 06、75% 内油热机停放为例，540 Hz 下两根主支柱各压缩约 418 mm。早期版本是 226 mm，停放高度没有变，变的是全伸长的长度，图 24 为早期版本。模型测得门板下缘离地约 636 mm，圆弧顶部与轮胎上沿间距约 84 mm。这些数值来自游戏模型，内门连杆行程采用几何拟合。检查覆盖 4,747 帧机构运动和 224 个渲染姿态，并从下方检查轮面显露与支柱遮挡。原有驾驶舱保留。

## 737‑800 翼根与后壁的第二次复查

**对应 U1074、U1087–U1090、U1103。** 参考[天马航空 JA737N 收起主轮的斜下方实拍](https://commons.wikimedia.org/wiki/File:Skymark_B737-800%28JA737N%29_%284264640442%29.jpg)。用可见的两个轮毂、翼下襟翼滑轨和短舱确定观察方向。参考机与游戏机涂装不同，摄影机焦距及位置为近似值。下列图片全部在本项目内生成。

| 修改前 | 本轮同一机位 |
| --- | --- |
| ![轮舱外侧的独立鼓包](media/dec30/ng-belly-old.webp)<br>*图 21　旧曲面超出翼根取样范围后跳到机腹高度，肩部突起且有暗缝。* | ![新轮舱下方近照](media/dec30/ng-belly-new.webp)<br>*图 22　舱门上端贴近翼面，外肩与前后过渡沿翼身收拢。* |

![按照片观察方向复查机腹](media/dec30/ng-belly-photo-view.webp)

*图 23　两片外轮面可见。对照实拍，后端上缘的高光带和机腹前缘仍有轮廓差异。*

保持支柱、外门和机轮行程不变，靠机翼一侧取舱门外缘切线，其余截面沿机身收拢。横向宽度、底部高度与回接机身的弧线分别重算。用同一套机位逐轮复查，排除了先前过短的转折和明显的重叠边沿。以上是摄影外形拟合，不能推算制造尺寸。

| 主轮承重 | 收轮中途 |
| --- | --- |
| ![地面承重的主起落架](media/dec30/ng-belly-down.webp)<br>*图 24　支柱压缩约 226 mm 时门下缘离地约 656 mm，弧口与轮胎相距约 84 mm。* | ![主轮绕支点收起](media/dec30/ng-belly-cycle.webp)<br>*图 25　约一半行程时轮胎、弧口和门叶的相对位置。* |

2026.12.30.2 的模型共复查 4,747 帧动作与 224 个渲染姿态。相交扫描剩 10 个预期铰接。180 和 360 两档收轮检测的内构外露、收起机构穿出、舱门缝隙均为零。360 档仍有 249 个背面候选像素，动力舱 204 个，前机身 45 个。背面候选与机内物体外露分开统计。

| 左座 | 右座 |
| --- | --- |
| ![左座回望侧壁](media/dec30/ng-rear-left.webp)<br>*图 26　后壁延长到侧壁内侧，保留左侧窗。* | ![右座回望侧壁](media/dec30/ng-rear-right.webp)<br>*图 27　镜像视点检查右侧壁和顶棚的搭接。* |

| 油箱分段 | 吊架和短舱 |
| --- | --- |
| ![从上方查看结构油箱](media/dec30/ng-cells.webp)<br>*图 28　两侧翼箱按翼梁、翼肋和上反角分段，中央箱避开主轮舱。* | ![机翼和短舱的连接](media/dec30/ng-pylon.webp)<br>*图 29　吊架取自身翼站的位移和局部转角，整台发动机保持刚性。* |

[737 系列手册燃油系统图](https://toulouse747.com/wp-content/uploads/2018/12/Boeing-B737-700-800-900-Operations-Manual.pdf#page=1429)仅作布局参考。外翼油箱沿游戏翼盒定义展开，中央箱边界仍为近似。此次未重算燃油流量、有效容积与燃油重心。吊架复测对左侧单独施加 35 mm 上移和 15 mm 下移，再叠加扭转，右侧不跟动，重复播放同一帧不积累位移。翼梁的刚度、自由衰减和实机频谱仍需分别核对。
