[机队](simulation/fleet.md)　/　[飞行手册](README.md)　/　[结构和活动件](model-verification.md)

# 苏-15TM 的驾驶席与吹气襟翼

这架飞机有两个容易认出的地方。先看座舱下面，长前支柱的末端并排安装两只轮子。再看机翼，前缘从根部向后倾斜，到了外段，后掠角变小。外段前缘向下偏转，翼面上还有分段的翼刀。

在模拟器中，红 16 号使用 `Su-15TM` 标识。它有独立驾驶席和两台 R-13-300。单侧进气调节、襟翼引气、双轮前支柱与主轮收放各有自己的状态。本页记录开发和试飞工作。已发行版本的机队以对应安装包为准。

## 红 16 号的参照

[乌克兰国家航空博物馆](https://aviamuseum.com.ua/ua/exposition/exposition/kb-suhogo/152-su-15tm)和[国家博物馆藏品目录](https://museum.mincult.gov.ua/en/collections/litak-su-15tm)均将基辅展机标为苏-15TM。[RussianPlanes 的照片记录](https://russianplanes.net/id283184)与[Aerial Visuals 的机体档案](https://aerialvisuals.ca/AirframeDossier.php?Serial=102472)列出的制造号相同，均为 0915346。两份目录互相核对编号，不能代替原厂出厂记录。

手册实拍采用 [Geromat 在 2011 年 9 月 16 日拍摄的红 16 号](https://commons.wikimedia.org/wiki/File:Su-15_Flagen-F.jpg)。这张照片按 [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) 取得，保留原图比例，缩小后转为 WebP。[照片清单](aircraft-photographs.md)给出作者、标题、尺寸和许可。游戏中撤去展机停放时的进气口堵盖，保留机头、舷号、黑黄隔板、银灰蒙皮与红星。机翼上表面的标识位置按同型资料补足。

- [法国实拍图集](https://aviationsmilitaires.net/v3/galleries/125/)和[希腊摄影者的红 16 号侧面照片](https://www.redstar.gr/en/russian-aerial-means/aircraft/sukhoi/su-15tm-fighter-interceptor.html)用于比对侧窗、机背高度、进气口和后机身的过渡。
- [《模型设计师》的结构图和仪表板图](https://modelist-konstruktor.com/aviacziya/pilotiruemaya-raketa)与[《航空角》的三视图](https://www.airwar.ru/image/idop/fighter/su15tm/su15tm-1.gif)用于取点。另对照[中文双三角翼介绍](https://k.sina.com.cn/article_1403915120_53ae0b7001900zoct.html)和[法语系列沿革](https://aviationsmilitaires.net/v3/kb/aircraft/show/1672/sukhoi-su-15-otan-flagon)。中文页面上转载的相同图纸只计一次。
- [马尔科夫斯基和普里霍琴科 2015 年的俄语专著](https://ru.djvu.online/file/2CJHCaQXwyfst)区分了出厂和返修时的变化。中后期逐步改用弧形雷达罩。ТС-27АМШ 后视装置在第 13 批列入生产，较早出厂的飞机也有返修加装的情况。第 14 批又改过进气口上唇。模型采用较早的唇口轮廓，后视结构作为同型改装近似。未核实红 16 号的完整改装记录。
- [莫斯科胜利博物馆对座舱盖、机翼和尾翼的说明](https://victorymuseum.ru/encyclopedia/technic/voenno-vozdushnye-sily/samolet-istrebitel-perekhvatchik-su-15tm-sssr/)与[多架展机的近照](https://www.flankers-site.co.uk/Su-15.htm)用来核对收放方向和细部。后一个图集中还包含试验机、双座教练机和地面支撑架，不能把它们视为红 16 号的飞行构型。

## 尺寸与质量

不同出版物的数字有出入。以下数据来自同一张 TM 型参数表，避免把早期单轮前架、机身加长的双座教练型与改进单座型混用。

| 项目 | 模型采用值 | 取舍 |
| --- | --- | --- |
| 总长 | 22.03 m | 按俄语专著和基辅博物馆的带空速管尺寸。专著给出去除空速管后 19.66 m，另有资料列 19.56 m。 |
| 翼展与面积 | 9.34 m，36.6 m² | 基辅博物馆网页标为 9.43 m。国家藏品目录、俄语专著和[胜利博物馆的展牌数据](https://victorymuseum.ru/external-navigation/ploshchadka-2-4/38101/)一致采用 9.34 m。 |
| 停放高度 | 4.843 m | 以停放姿态为目标。带载高度会随燃油量、压缩和俯仰改变。 |
| 装备空重 | 10,874 kg | 采用俄语专著的 TM 栏。胜利博物馆和部分三视图所附简表记作 10,760 kg。 |
| 内部燃油 | 5,010 kg | 按专著中不带副油箱的质量记录。公升级数和千克分开。此前同一标识下的参数表为 6,690 kg，未找到支持这一内油质量的同批次出处。 |
| 机体寿命参照 | 2,300 h | 专著转述 1979 年的机种规定，同时有 3,700 次飞行限制。游戏按等效小时计算，未把该数值当作单机维护记录。 |

[机身站位](../data/shells/Su-15TM.json)和[机翼数据](../data/planforms.json)共同生成可见网格、结构截面和气动力参考面。按两幅俯视图分别量取襟翼与副翼的分缝、翼刀和前缘折点。换算到 9.34 m 翼展后，分缝约在离中心线 2.58 m 处，前缘在翼刀附近约 3.07 m 处改变后掠角。内外段前缘后掠角分别按 60° 和 45° 拟合，机翼下反角约 2°。保持面积 36.6 m² 积分得到平均气动弦长 4.770 m。左右主支柱各以一条承力通路连到同侧翼根。机鼻、机身中段和后段各自承受载荷，机内的两台发动机由中段支撑。

## 驾驶舱

[驾驶席实拍](https://aviadejavu.ru/Site/Arts/Art67554.htm)和仪表图给出圆形遮光筒、起落架手柄、信号灯组与右侧舱盖手柄的相对位置。按照片中的仪表排列，主飞行仪表位于中央偏左，右上方保留带软遮光筒的圆形显示器，另一侧是飞行与电气控制组。上方小块反射玻璃显示通电分划。传感器采用模拟器已有通用显示，刻度、航电接线和准确批次均有拟合。

[表盘表](../tools/modeler/flagon_dials.ts)把刻度与位置分开登记。双针转速表分别显示同一台发动机的两根轴。2ТВГ-4 式双针排温表则用两根针分别表示左、右发动机。空速表以百千米每小时为单位，高度表区分百米和千米。主仪表板下方三条配平指示分别对应俯仰、横滚和航向配平。

固定风挡留在前机身，活动罩沿两根导轨后移。驾驶员视图和外部模型从同一组玻璃站位生成。后视镜随活动罩运动，折叠时镜面转离眼位。抛盖与座椅离机采用游戏中的分离和导轨受力过程。KS-4 外形、质量与时间参数采用同型资料和项目拟合，不能用于现实救生判断。

## 吹气襟翼

R-13-300 为双轴加力涡喷。[发动机资料表](https://www.k204.ru/books/vrd/wiki2/PDF/TMKB.pdf#page=8)列出长度 4.60 m、直径 0.907 m、干重 1,134.6 kg、空气流量 66 kg/s 和压比 8.9。每台发动机的干重已从装备空重中分出，机体结构不会重复计入这部分质量。[基辅馆的机型资料](https://aviamuseum.com.ua/ua/exposition/exposition/kb-suhogo/152-su-15tm)给出每台最大非加力推力 4,100 kgf 和加力推力 6,600 kgf。模型约为 40.21 与 64.72 kN。发动机展台标出低压、高压压气机、引气汇管和后部喷管，剖面中的叶片尺寸与附件布置属于展示近似。

[兹列洛夫的发动机系列资料](https://djvu.online/file/r5aNfPPnV6szz)另列为 TM 研制的 Р13Ф2-300，不能据此断定每架 TM 的装机批次。这里采用与红 16 号旁展牌一致的 R-13-300。飞行时分别对低压和高压轴积分相位。未核实这台发动机的完整转速表，视觉与声音使用同一套转速标度近似。

1. 进气道。侧面进气口有隔板、三段活动斜板和辅助进气门。模拟的斜板受液压和动压影响。辅助进气门在压差、弹簧和阻尼作用下运动。侧滑造成的两侧来流变化分别影响可用推力。
2. 引气管路。当襟翼伸出且动力状态允许时，压气机向同侧翼面供气。[管路求解](../src/systems.cpp)以核心转速、压力、温度、活门位置和外界气压计算质量流量和喷出速度。可用流量受入口供气和声速限制。两台发动机分别扣除引气损失。
3. 翼面。机翼的基础升力表只含收起襟翼的机翼，机械偏转的增升[按几何计算](physical-world.md#襟翼和前缘增升)。吹气先让大偏角下分离的气流重新附着，多余的动量再增加环量。[翼段求解](../src/sections.cpp)把气流动量、实际襟翼偏角、附着状态和剩余材料换成局部增升，再汇总为法向力、俯仰力矩和滚转力矩。只关闭一条供气管路时，同侧的这部分增升随之降低。
4. 余量。俄语[结构资料](https://wofmd.com/2018/08/02/suxoj-su-15/)和[专著的着陆试验注记](https://ru.djvu.online/file/2CJHCaQXwyfst)共同支持 45° 的最大襟翼角与 18.5° 副翼行程。原厂引气阀面积、全包线风洞曲线和压力恢复数据仍有缺口。流量、效率、增升和作动速度均为模拟拟合。

## 起落架和减速板

双轮前支柱向前收。左右主轮分别向内转入翼根。两只前轮各为 620 × 180 mm，主轮各为 880 × 230 mm。四条轮胎各有接地点，前轮力再合到同一支柱。[收放数据](../data/gear/Su-15TM.json)同时用于离线网格和运行时运动学。

伸长的前支柱使前后轮接触点在机身坐标中存在高差。初始停放姿态从三条支柱的轮轴和轮胎半径计算。之后由轮胎、缓冲支柱和载荷形成的力矩决定姿态。四片减速板各有一对液压筒与活塞。每次检查以当前两个铰点的距离求搭接量，并在中途反向时复查。

## 怎样判断外形是否接近实机

俯视图中，翼刀、前缘的折点和襟翼外端并不重合。若沿同一条线切分，两段机翼仍能满足总面积和翼展指标，外翼前缘却会偏移约 30 cm。侧视图中，平尾和机背的投影也会盖住两条喷管中间的隔热板。这里分别按两幅结构图和展机斜侧照片校对。垂尾尖决定总长，隔热板只延伸到喷口附近。

[三视图取点](../tools/flagon_planes.json)记录 53 道截面、106 个边缘位置。按[外形复核方法](airframe-planes.md)，用实际烘焙的三角网格逐点求交。一次开发构建的绝对偏差如下，原图分辨率与手工取点都会限制结果。

| 观察方向及范围 | 截面数 | 中位偏差 | 最大偏差 |
| --- | ---: | ---: | ---: |
| 俯视，主翼前后缘 | 14 | 4.46 cm | 9.85 cm |
| 侧视，机身与垂尾 | 25 | 1.91 cm | 9.69 cm |
| 正视，进气唇口 | 6 | 3.37 cm | 6.20 cm |
| 正视，风挡与座舱罩 | 8 | 2.02 cm | 7.77 cm |

座舱内外使用同一条滑轨、前后两只滑靴和同一组告警灯位置。舱顶后视装置用物镜与目镜的中心距转移虚拟视点，近似反映机背与垂尾的遮挡。棱镜畸变、视场边缘暗角和光学透射率未做实测。内侧主轮舱门在起落架放下锁定后再次合拢。外侧盖板留在支柱旁，轮轴小护板随支柱压缩。

## 复验

按[构建说明](build.md)配置原生构建目录，重新生成并安装动态库。下列命令在单独的试验数据目录执行。Windows MinGW 的共享库名如例所示。

```powershell
npm run check
python -B tools/aircraft.py --check
python -B tools/gear.py --check
python -B tools/performance.py --check
cmake --build build-sim --parallel 3
ctest --test-dir build-sim --output-on-failure
./build-sim/flagon_test.exe .
./build-sim/ground_sweep.exe . Su-15TM
python -B tests/test_flagon.py build-sim/libaircombat_host.dll
Copy-Item build-sim/libaircombat_native.dll native/bin/aircombat.dll -Force
node tools/bake.mjs Su-15TM Su-15TM.pit
python -B tools/skin.py --rays 96 Su-15TM Su-15TM.pit
godot --headless --path native --import
godot --headless --path native -s res://bake.gd -- Su-15TM Su-15TM.pit
godot --headless --path native -s res://tests/gear_sweep.gd -- --articulation Su-15TM
python -B tools/crossing.py Su-15TM articulation
godot --path native -s res://tests/movement.gd -- Su-15TM
godot --headless --path native -s res://tests/flagon_motion.gd
python -B tools/airframe_planes.py tools/flagon_planes.json --csv local/flagon-planes.csv
python -B tools/model_guard.py Su-15TM
python -B tools/actuator_audit.py Su-15TM
python -B tools/clearance.py Su-15TM
python -B tools/shell_audit.py --res 1024 --strict Su-15TM
godot --path native -s res://tests/flagon_views.gd -- flagon-body
godot --path native -s res://tests/flagon_deck.gd -- flagon-panel
$trials = (Resolve-Path tools/flagon_trials.json).Path
foreach ($scene in @("flagon-brakes","flagon-wheel","flagon-hood")) {
    godot --path native -s res://tests/flight_stills.gd -- $trials $scene flagon-proof 1280 3 6
}
python -B tools/check_flagon.py --series flagon-proof
```

收放与开盖扫描取样 5,025 次。另查 486 个受载姿态、48 帧连续输入重算和 8 次回放定位。离散扫描会漏掉两次采样之间的短暂相交。极端撞地试验还存在局部接触压入。以 480 Hz、初始离地 42 m、俯角 25°、下沉速度 68 m/s 的一组试验为例，机鼻接触点的最大压入约为 0.54 m，机体基准点的额外垂直漂移小于 1 cm。该工况不能用来验证真实结构的压溃深度。

静态展台用于观察机构。动态受力、油耗和故障以实际试飞或受控台架求解为准。[机体与驾驶席检查](../native/tests/flagon_deck.gd)、[运动和回放](../native/tests/flagon_motion.gd)、[结构与能量检查](../tests/flagon.cpp)和[主机试验](../tests/test_flagon.py)各自保存可复核的条件。
