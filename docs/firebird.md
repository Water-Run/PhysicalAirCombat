# 歼-10A 单座机的外形、机构与受载复核

本机以单座 50655 的外观为主要参照，沿用项目的 AL-31FN 和飞行配置。发动机、鸭翼、机身、仪表和起落架均有独立形体。机库与驾驶席的开发安装实测分别载入 265 个外模网格和 149 个座舱网格。专用导出、全量构建和交付包是三次独立检查。下文记录专用导出的结果。全机队导出与单机检查共用同一建模入口，分别生成机身、座舱和俯视缩略图。救生试验沿用国产零零座椅的拟合曲线，按本机位置和运动计算。

## 实拍和尺寸

| 对照项 | 依据 | 使用范围 |
| --- | --- | --- |
| 侧视与轮位 | [Li Pang 的 50655 滑跑照](https://commons.wikimedia.org/wiki/File:China_-_Air_Force_Chengdu_J-10A.jpg)，CC BY-SA 3.0 | 对照雷达罩、舱盖、风挡前框、前后轮距、尾喷管和垂尾号。实拍有透视和轮胎压缩。 |
| 下侧与后视 | [50654 飞行照](https://commons.wikimedia.org/wiki/File:PLAAF_J-10A_-_1.jpg)，图页列有开放授权说明。[mxiong 的展示机](https://commons.wikimedia.org/wiki/File:Chengdu_10.jpg)，CC BY 2.0。[Doomych 的表演机](https://commons.wikimedia.org/wiki/File:Chengdu_J-10_at_the_MAKS-2013_%2805%29.jpg)，公有领域 | 核对进气道、隔板支撑、鸭翼、三角翼、机腹和两片腹鳍。表演机与现役批次的标志和涂装分开处理。 |
| 同比例轮廓 | [Kaboldy 的歼-10系列三视图](https://commons.wikimedia.org/wiki/File:Chengdu_J-10.svg)，CC BY-SA 3.0。[展示机尺寸报道](https://news.ifeng.com/mil/2/200903/0316_340_1062229.shtml) | 按机长 16.43 米统一标尺，把探管顶端、纵轴和机尾作为参照。两侧各 36 毫米的翼端留量计入总展。 |
| 机构 | [机型识别图](https://www.aircraftrecognitionguide.com/chengdu-j-10)、[减速板与尾段资料](https://news.ifeng.com/mil/special/weapon/phase4/200909/0926_7823_1365652.shtml) | 前轮双胎向后收，单胎主轮向前收，收放联动旋转。四片曲面减速板各有伸缩作动筒。 |
| 座舱 | [座舱显示布局](https://www.icswb.com/newspaper_article-detail-1786992.html)、[不同批次座舱对照](https://mil.sina.cn/zm/2020-12-10/detail-iiznezxs6159594.d.html?wm=3049_0015) | 单平显、三块主显示器、告警区和后备指针。资料有批次差异。使用公制中文界面，仪表分页和操纵台细部是模拟近似。 |

[战雷型号页](https://wiki.warthunder.com/unit/j_10a)列出的长、展口径与本项目不同。[DCS 社区文件页](https://files.digitalcombatsimulator.com/en/files/1938096/)和[商业三维模型展示](https://3dmodels.org/3d-models/chengdu-j-10a/)只能辅助辨认形状，未据此确认真实机构的动作角度。没有找到能核实为该批次实机扫描的资料，也没有可逐帧验证本型完整收放时序的公开原始测量。所有几何、纹理和运动代码在项目内制作。图页、缩略图、外部游戏资源和飞行记录均未写入模型。

## 复测口径

外模以米为单位，右、上、后为正。全伸、无压缩、无外挂时轴向包围盒为 16.42988 × 9.750 × 5.430 米，最前端包括探管。这个结果仅确认模型遵照所选尺寸。停机时起落架压缩会改变机高。与机族示意图对照的纵向采样点共 917 个，侧视外包络交并比 95.37%，俯视 95.22%。上缘、下缘和半展的绝对差中位数分别为 18、53 和 71 毫米，95 分位分别为 53、141 和 168 毫米。喷管后缘与鸭翼后缘所在的纵切线有跳变，最大片间差分别达 1.36 米和 1.28 米。该统计比较纵向同站的最外轮廓，不能推算实机表面精度。机腹横截面另在主轮舱中心 z = 0.178 米提取。

- 起落架双向扫过 1,129 个连续状态，轮心按真实层级与轴向校验。另取 317 个操纵姿态，含 64 个无辅助受载姿态和 48 个地面滑行姿态。前轮转角实测覆盖 ±0.433 弧度。冷机无液压时同一组脚蹬输入未使前轮转向。
- 空油、75% 和满油停机时主支柱压缩量约 228、260、269 毫米。静止位置按轮胎下沉加 84% 行程推算，对战斗机是外推。单轮转向、收放角和缓冲行程均来自运行时状态。前支柱、主支柱和舱门的角度行程是几何拟合，具体时序尚待同型实测。
- 受载样本范围为 −3.54 至 +6.13 g，翼端前缘竖向位移为 −107 至 +183 毫米。每侧 11 个站位各核对前后两条边的位移输入。襟翼、副翼、前缘和喷口实际依赖着色器，刚体节点位移不能覆盖这些动作。目视另保留受载侧视、翼后视和进气道近景。
- 机身、轮舱、腹鳍、座舱盖和气流通道共检查 9,409 条指定射线，并在十个方向各投射 860 × 860 格。收轮净构型未报内构外露、轮架外露、门缝异常和反面候选。双向边面相交检查仍记录轴套、销轴、密封条、喷口搭接和舵轴附近的接触。按实际位置和行程复核，不能用相交条目总数代表穿模数量。
- 对左右鸭翼分别施加同强度结构故障时，受损侧升力与抬头响应均降低，滚转扰动反向。另一次故障记录中左鸭翼脱离，碎片质量 136.5 千克，与扣除耗油后的机体减重相符。39 帧记录覆盖 312 个物理步，跨脱离时刻往返 8 次，检查 98 个活动件和驾驶操作变换。重新解算时逐帧比较飞行状态、结构成员、碎片和蒙皮变形。还核对抛盖先于弹射以及回看时座椅与乘员恢复。
- 进气调节根据动压、迎角、转子和液压状态变化。现有发动机表保留进气损失估算。飞控、液压、燃油、弹射和声音仍使用项目的共用系统，未取得本型实机控制律或精确仪表布线。尚不能据此认定完整航电、音色和实机性能均已验收。

## 独立复现

先按项目说明构建原生运行库及离线工具。以下命令从源码根目录运行。测试需要原生项目中已安装相同构建的扩展。最后一条试飞命令可按本机目录替换运行库路径。

```sh
npm run check
node --test tests/foil.test.mjs tests/panels.test.mjs
python -B tools/aircraft.py --check
python -B tools/gear.py --check
node tools/bake_firebird.mjs
python -B tools/route_models.py J-10A
python -B tools/skin.py --rays 96 J-10A J-10A.pit
godot --headless --audio-driver Dummy --path native -s res://bake.gd -- J-10A J-10A.pit
godot --headless --audio-driver Dummy --path native -s res://tests/firebird_motion.gd
godot --headless --audio-driver Dummy --path native -s res://tests/firebird_tape.gd
python -B tools/firebird_guard.py
python -B tools/actuator_audit.py J-10A
python -B tools/shell_audit.py --res 860 --strict J-10A
python -B tools/crossing.py J-10A sweep --only "gear swing,oleo,wheel,inner leaf,hinged door,runway lens"
python -B tools/crossing.py J-10A controls --only "stabilator,dorsal brake,brake cylinder,brake piston,rudder,canopy hinge,inlet cowl,variable nozzle,front fan"
python -B tests/test_firebird.py build/libaircombat_host.dll
```

`firebird_guard.py` 可选 `--drawing` 读取上列 Kaboldy 图的 1280 × 858 本地预览，`--profile-svg` 输出附署名和许可的本地曲线叠图，`--output` 输出量测 JSON。核心检查不需要第三方图片。另在隔离的图形测试环境运行 `native/tests/firebird_views.gd`，共生成 81 个实渲机位和动作画面。无图形设备时该脚本主动失败，避免把空帧当作实渲。
