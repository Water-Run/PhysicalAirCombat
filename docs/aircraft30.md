# 机体接缝、机构与受载复核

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
```
