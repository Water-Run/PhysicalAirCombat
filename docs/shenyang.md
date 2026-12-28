# 歼-8I 的外形、座舱和机构复核

**歼-8I 是早期全天候型，项目编号为 `J-8I`。** 机头中央有绿色整流锥，气流从锥体周围进入，两条通道分别通向并排的发动机。机身下方有两片外倾腹鳍。机库使用 72063 号机的白色涂装。当前席位由计算机控制，座舱用于检查仪表和保存后续驾驶席基础。

打开手册，在机型栏输入 `歼8`、`J-8I` 或 `Finback`，进入机体条目。先看机头下缘的空速管，再旋至机尾，沿两台发动机的轴线查看喷口。切到内构视图可以检查支座和机体隔框。下图在放轮状态下从机腹方向取景，可以比较前轮单侧舱门、主轮的内外门和中线箱之间的相对位置。

![本项目原生机库的歼-8I，放轮、四个翼下训练挂载和机腹副油箱](media/shenyang-loaded.png)

## 核对的是哪一批飞机

[中国航空报的研制回顾](https://www.thepaper.cn/newsDetail_forward_26951948)记载歼-8I 于 1981 年 4 月首飞。[早期型号回顾和侧照](https://sinodefence.wordpress.com/2016/11/28/shenyang-j8/)可以辨认后铰舱盖和三片式固定风挡。文章间的首飞年份有差别，沿革采用中方研制回顾，照片用于识别外形。后来的侧进气改型在本项目中另列。

| 检查位置 | 对照依据 | 对模型的影响 |
| --- | --- | --- |
| 机头和进气口 | 沈飞航空博览园 69705 的[斜前方](https://commons.wikimedia.org/wiki/File:J-8I_at_SAC_Aviation_Expo_Park_20260401123215.jpg)和[入口近照](https://commons.wikimedia.org/wiki/File:Air_intake_of_J-8I_at_SAC_Aviation_Expo_Park_20260401122946.jpg) | 入口有向内翻转的唇口。支撑片位于整流锥上、下方，空速管从机鼻下方伸出。 |
| 机背、舱盖与主轮 | [72063 号机侧照](https://sinodefence.wordpress.com/2016/11/28/shenyang-j8/)与[同系列馆藏侧后照](https://commons.wikimedia.org/wiki/File:J-8I_at_SAC_Aviation_Expo_Park_20260401123039.jpg) | 逐项核对固定风挡和活动罩的界面、机背连续曲线、单轮和轮门。馆藏机的编号、涂装与展示架不移植到 72063。 |
| 喷口及腹鳍 | [早期机头进气型尾部](https://commons.wikimedia.org/wiki/File:Shenyang_J-8_(Finback-A)_-_2.jpg) | 后机身分成两道圆肩，喷口之间保留尾锥。两片腹鳍位于机身中心线两侧，平尾根部绕开尾喷管。 |
| 模拟器参照 | [《战争雷霆》歼-8B 资料](https://wiki.warthunder.com/unit/j_8b)与 [DCS 产品目录](https://www.digitalcombatsimulator.com/en/products/) | 未找到可用来确定歼-8I 轮架和进气机构的同批次动作。模型、纹理和铰链轨迹在项目内独立制作。 |

下图按侧照的开舱、放轮和带中线箱状态复拍。尺寸比较另用收轮、关罩、空挂的标准姿态。

![原生机库同侧视角，72063 号机后铰舱盖完全开启](media/shenyang-open.png)

## 如何读三向对照图

[辽宁省公开机型资料](https://rfb.ln.gov.cn/rfb/rfzs/A11060D9304544EE9A881BA71145F0D5/index.shtml)列出总长 21.52 米、翼展 9.34 米和机高 5.41 米。[成都航空职业技术大学的介绍](https://www.cap.edu.cn/chkpjd/info/1171/1721.htm)用于交叉核对早期机型。当前几何含探管及翼尖灯，网格包围盒长 21.537 米、宽 9.358 米。未压缩状态含顶端附件高 5.547 米。公开机高的停放条件和是否计入细小凸起待核。

[原始三视示意](https://www.aviastar.org/air/china/shenyang_j-8.php)属于第一代机头进气构型。各视图原始比例不同，按总长或翼展分别换算成米，再以每米 59 像素投影。图中红线连接[手工登记的关键点](../tools/projections/J-8I.json)，蓝色是项目模型的实际投影。参考线省略外挂与起落架。舱盖、探管、天线、垂尾顶端和排气口仍有可见差异。

![歼-8I 收轮净构型的侧视、俯视和正视投影](media/shenyang-orthographic.png)

在同一参考线上，调整翼根位置、翼尖和腹鳍后，轮廓交集与并集之比有下列变化。这个值受参考点密度和图纸批次影响，仅用来定位后续复查区域。

| 视图 | 早期稿 | 复查稿 |
| --- | ---: | ---: |
| 侧视 | 0.831 | 0.832 |
| 俯视 | 0.817 | 0.901 |
| 正视 | 0.674 | 0.775 |

## 收放、受载和能源账

- **轮舱和门。** 放轮时外门先离开弧形接缝，液压行程到 1.6% 时内门开始动作，两扇门让开轮胎后主架才转动。主架向内折，轮叉反向转动使轮胎保持直立。收轮时动作逆序。原先同程开启会在行程约 1% 到 3% 时互穿。复测九种释放位置后保留错开的轨迹，内衬向中线退 28 毫米。内门开启 100° 和轮轴曲线均为本项目拟合。
- **接地。** 同一条跑道，初始高度 4 米、速度 25 米/秒、下沉 1.7 米/秒、发动机关闭，在 480 Hz 下计算 1,392 步。内油为 25%、75%、100% 时，左右主减震器平均压缩约 80、99、108 毫米，机体参考点离地约 1.885、1.866、1.856 米。试验比较触地后稳定的位置，起始下沉速度与实际接地速度不同。
- **受载。** 从同一高度和速度出发，只把初始俯仰角从 −8° 改成 +8°，第 36 步的法向过载从 −2.452 变为 +3.174，左翼根弯矩从 −226 变为 +293 千牛米。另在 360 Hz 刚性夹持台上逐步加载。内油从 25% 增至满载，正向断裂时的载荷系数从 12.83 降至 9.13，断裂弯矩均约为 1.034 兆牛米。该结果只描述游戏结构模型。
- **动力。** [早期歼-8 发动机沿革](https://military.people.com.cn/n/2014/0623/c1011-25184596.html)提供双发系列背景。游戏沿用两台 `WP7B` 的参数表，型号和装机曲线仍有拟合。两侧辅助进气门按本侧转子吸力、动压、损伤、弹簧力矩和阻尼独立运动。既有装机推力曲线已包含进气损失，未叠加第二次折减。
- **挂架与油量。** 根据[早期挂载报道](https://mil.news.sina.com.cn/2004-08-02/1607214446.html?from=wap)，四个翼下站使用游戏现有的 PL-2 训练模型。[1985 年 4 月《Air Force Magazine》第 133 页](https://www.airandspaceforces.com/app/uploads/1985/04/April1985.pdf#page=133)给出早期飞机的外箱估计。本项目仅实现中线 800 升副油箱。按 0.79 千克/升换算，充填 75% 为 474 千克，加 59 千克拟合箱壳和四件各 75 千克的训练挂载，总质量 833 千克。通用规则见[外挂与副油箱](external-stores.md)。
- **改变一个条件。** 在相同初始高度和充填量下运行 0.6 秒。35 米/秒热车时两扇辅助门各开约 0.068 弧度，外油转入内箱约 0.798 千克。只改为 180 米/秒，两门关闭，转油约 0.867 千克。在原低速下关闭发动机，辅助进气门保持关闭，外油转输为零。内箱增量、外箱扣减和实际耗油分别结算。

## 座舱和回放

![原生座舱台架，公制仪表、双发通道、雷达和配平指示](media/shenyang-board.png)

同批次的完整座舱照片、接线图和仪表手册尚未找到。仪表布局、光学符号和中文铭牌是时期风格的模拟。平显按千米/小时和米显示。机械表盘另标倍率，油压从运行时的磅力/平方英寸换算。座舱台架检查 16 根指针、三个圆形显示窗口和 23 个操纵部件。维修台锁定油门，分动油门和单边脚刹的方向检查使用明确给定的显示输入。

一次单独的回放检查先注入左发动机故障，再损坏中线支座。左右辅助门出现不同响应。脱离件质量 564.5 千克，其中余油约 473.35 千克。扣掉同一时段发动机耗油，机体减重约 564.53 千克。49 个归档帧覆盖 392 个物理步，跨两次故障往返定位九次，核对 105 个变换。重新解算时逐帧核对飞行状态、部件、残件和蒙皮形变。

## 复验

先用同一提交生成模型、挂载、扩展和飞行数据。以下命令在源码根目录执行。图形检查需要独立可渲染环境，回放和姿态扫描可无窗口运行。

```sh
npm run check
python -B tools/aircraft.py --check
python -B tools/gear.py --check
godot --no-focus --path native -s res://tests/movement.gd -- J-8I
godot --no-focus --path native -s res://tests/shenyang_review.gd -- J-8I
godot --headless --path native -s res://tests/gear_sweep.gd -- J-8I
godot --headless --path native -s res://tests/shenyang_tape.gd
godot --headless --path native -s res://tests/carried_stores.gd -- --gear-motion --every-tick
python -B tools/check_external_stores.py J-8I
python -B tools/shell_audit.py --strict J-8I
python -B tools/shenyang_check.py
python -B tools/actuator_audit.py J-8I
python -B tools/orthographic.py J-8I --out build/pictures/shenyang/profile.json
node tools/outline_chart.mjs build/pictures/shenyang/profile.json build/pictures/shenyang/outline.png
```

241 个动作状态与 1,129 个收放姿态共用原生变换记录。另用 1,130 个带载姿态检查四个翼下挂载和中线箱的网格。专项检查覆盖舱盖、翼根、舱门间隙、内衬和支柱，轮胎隐藏时仍参与检测。离散采样对完全包容、步间极值和纯着色器形变有局限。轴承、喷管搭接、支座和轮毂的相邻接触需要结合装配位置复读，不能把相交候选数直接当成穿模数量。
