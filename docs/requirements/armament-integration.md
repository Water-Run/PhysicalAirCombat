[项目首页](../../README.md)　/　[武备专项](armament-2027.01.01.md)　/　[前一轮接触检查](armament-contact.md)

# 蒙皮接触、飞行配弹与展台时间轴

本轮从 `c93db166` 继续。下列改动晚于 [2027.01.01.1 交付](delivery-2027.01.01.1.md)。沿用 U1081、U1173、U1178、U1183、U1203、U1263 和 U1268，按[根因 14](roots.md)复查。

## 蒙皮与承力框架

同一组 F‑20 机炮贯穿试验，540 Hz、GSh‑23、开启空气作用和预演，使用炮型参考初速。保持操纵、试件和机位规则不变，镜头对准各自的实测入射点。修正前的额外亮片在关闭烟尘时仍可见，关闭材料碎片层时消失。原来脱落的材料从简化碰撞盒出发，而画面把破口投到了实际蒙皮上。

| 原有简化接触面 | 改用外形截面 |
| --- | --- |
| ![原有亮片与破口](../media/armament/18-f20-old-skin.png)<br>*图 1　接触点与蒙皮投影相差约 163.6 mm。* | ![修正后的蒙皮接触](../media/armament/19-f20-facing.png)<br>*图 2　同一试验的偏差约 1.16 mm，碎片仍来自材料求解。* |

`168de81b` 在 19 型实装机中找到两型缺少独立机身接触截面。F‑20 与 F‑5A 现在用[模型截面表](../../data/shells)确定武备首先接触的位置。固定的横截面顶点可以复用，每次接触仍从机体读取支承、变形、缺失单元和既有破口。载荷与质量交回原结构。早期试验把外皮尺寸同时用作框架和浮力尺寸，导致轻着陆及迫降回归，已撤回该做法。未调整两项验收条件。

在各机身相邻站位的中段，每圈取 48 个方向。比较参考轮廓与同部件武备扫掠面的径向距离。下表误差只统计有命中的射线，未碰到本段的数量单列。

| 机型 | 样本数 | 未碰到本段 | 中位绝对偏差 | 95 百分位 |
| --- | ---: | ---: | ---: | ---: |
| F‑20 | 1,152 | 287 → 0 | 126.79 → 0.35 mm | 348.04 → 5.98 mm |
| F‑5A | 1,200 | 108 → 0 | 93.83 → 2.00 mm | 216.11 → 4.08 mm |

全表 26,688 次采样，未碰到本段的数量从 395 降至 0。这里比较的是名义机身轮廓，不能代替舱盖、进气道、轮舱开口、突出附件或全部变形状态的逐三角面检查。其余机型保留原来的截面，其中部分机身的同一部件还包括附加整流罩。数据不表示全机队和实物的尺寸误差。

同机复查仅缓存未变形顶点的前后差异。`armament_bench` 的完整轨迹逐字节一致。F‑20 构造接触网格的中位耗时由 169.6 降到 122.1 微秒，50 发整体步进的中位数由 727.3 变为 724.5 微秒，尾部耗时有波动。不能按网格耗时推算整体加速。

## 弹种、重放与时间

- `ebb40267` 将模拟弹种按供弹组存入计划、模板、编队成员和录像。固定双管或旋转多管只共用本门的弹仓。歼‑12 的 30 mm 和 23 mm 组分别选取，独立扣弹。外部挂载预设不覆盖弹带，换机时清除。弹丸总质量已计入备弹，不另加到外挂合计。
- 「随炮型」采用目录设定。其余选择用于比较材料响应，保持弹重、参考初速和数量不变。实际历史弹带、装药、引信和穿透能力仍未标定，不能把选择项当作某批次实际配弹清单。武备试验中的来弹独立于受试飞机的弹带。
- `2e3c484d` 分别记录释放后首个受力点、末次受力点和采样传播结束。最后一项还包括穿出后到达观测边界的路程。验算空气作用时保留原用例，另比较同一受力点和无遮挡全程，避免将不同终点的停止时间当作同程时延。战斗部展台拖动游标时，受力点与分部件做功同步增减，上方色条给出整次合计。
- [战斗部目录](../../src/stores.cpp)共 28 条，其中 PL‑12 和 AIM‑9P4 的分类待核。两件可做未起爆对照。其余 26 件在无空气和有空气条件下各运行一次，52 组均满足首次受力不晚于末次受力、末次受力不晚于传播结束。这里验证时序关系，不能据此认定实物毁伤能力。
- `5f67b28b` 让展台和飞行共用喷口变换与发动机燃烧时钟。25 种动力展品在两种气压下核对起动、工作、燃尽和倒序回看，共 250 次对照。旧录像保留原有画面时钟。尾焰几何和发光仍为显示拟合，传感器也仍采用简化的光信号与回波模型。

![机炮受击明细](../media/armament/20-gsh-ledger.png)

*图 3　合并步率更新后，Windows 导出包中同一试验的受击明细。右外翼新增破口为 0.35 cm²。下方还列出材料功、弹体变形、传热和三个传播时刻。*

合入 `5b3ddd96` 后按相同输入复测，两个平台的受击点与蒙皮投影均相差约 1.20 mm。图 2 中的 1.16 mm 是合并前的样本。两次测量的试件和炮型相同，物理步进版本有差别。

两端录像依次记录了 3 960、190、240 和 35 mm² 的新增破口，分部件做功合计均为 39 659.81 J。旧界面把合计格式化到一位小数，恰好在舍入边界，两端分别显示 44.3 和 44.2 cm²。`831efbae` 让暂停页、交战记录和回放按原有平方毫米精度显示小破口，合计为 44.25 cm²。`deef5d3a` 对照测试目录中本次录像，核实面积、各部件做功之和和传播时序。修改只作用于读数，未回写物理量。

![歼‑12 的两组机炮和余弹合计](../media/armament/21-j12-ammunition.png)

*图 4　Windows 导出包中，歼‑12 两组机炮分别装入 80 发和 120 发，弹丸合计 41.80 kg。右下方的 150.0 kg 是外挂质量。*

`9ec6465f` 用字体实际宽度检查简体、繁体和另外七种语言。对照 320 与 405 像素宽的面板，长选项移到炮型下方，余弹与弹丸总质量按需分行。弹种菜单保留完整选项。对照项覆盖 F‑20 的默认弹种与破片燃烧，以及歼‑12 与歼‑10A 在配置页换机后的实际数值。

## 型号与年代

`93f39e93` 与 `01cf241c` 按使用方、年份、型号和来源核对手册。米格‑29A 的两条 R‑27R 记录引用同一页面，仍须区分使用方。

- [制造方的闪电型谱](https://www.baesystems.com/heritage/page/english-electric-lightning)记载 F.6 于 1965 年首飞，列出 Red Top，并注明后期炮位在机腹。[保管团体的 XR728 记录](https://lightningpreservationgroup.co.uk/the-lpg-story/)记载 1988 年移交。以退役前最后一个完整年份 1987 作为展台参照，未据此推定单架飞机某天的实装。Red Top 训练件不能替代历史实弹。
- [苏‑15TM 馆藏资料](https://victorymuseum.ru/encyclopedia/technic/voenno-vozdushnye-sily/samolet-istrebitel-perekhvatchik-su-15tm-sssr/)区分机炮吊舱与导弹。[型号照片记录](https://www.16va.be/page_taran_r98.html)可核对两种 R‑98M 的类别。两型仍缺独立几何和挂架验收，未开放。吊舱弹药也未计入机身弹仓。
- [天剑二型资料](https://www.ncsist.org.tw/csistdup/products/product.aspx?catalog=29&product_Id=88)只支持基型说明。[2021 年测评报道](https://www.cna.com.tw/news/aipl/202108030183.aspx)和[后续挂飞报道](https://news.ebc.net.tw/news/living/414045)分别记录测评、生产和出现时间。TC‑2C 不纳入 1999 年的经国号构型。

## 成包和复测结果

以 `23f15c32` 的独立 Windows 开发验证包核对。后续 `deef5d3a` 加强外部复验脚本，未改游戏文件。已交付版本保持原样。

| 检查 | 结果和范围 |
| --- | --- |
| 合并主线 | 同步步率、窗口和云层改动后，完整 CTest 110/110 通过。再同步 `940785da` 的日照改动并修正小破口读数后，完整 CTest 111/111 通过。 |
| Windows 原生扩展 | `breakup`、`encounters`、`cabin`、`time_steps`、`store_flight`、`store_body` 和 `armament_service` 全部通过。另测编队 8 项、接口与装机 23 项。 |
| 导出程序 | 共 12 条路径。实装 19 型，7 个驾驶席，162 条挂点与挂载对应关系。复查独立复位、机炮和外挂，标准与紧凑界面分别检查 42 件展品及编队编辑。 |
| 回放 | 普通机炮、GSh‑23、三组弹体试验和 F‑5A 对照均为 540 Hz，各保存并核对 151 帧，合计 906 帧。修正小数显示前后六组事件顺序、时刻和部件编号相同。两个平台另对照 GSh‑23 的部件明细和蒙皮投影。 |

本轮覆盖上述构型及输入。真实弹带的内部配比、连续受击下的热响应、突出附件与变形蒙皮的逐面误差仍待核对。不能由一组录像推断实物威力或整机的断裂概率。

## 复验入口

在已生成本机数据的开发工作树执行。基础配置与实装清单见[上轮记录](armament-2027.01.01.md)。原始轨迹、分层图片只保存在本机。

```sh
python tools/aircraft.py --check
cmake --build build-sim --target armament_bench impact_checks store_flight store_body armament_checks time_steps
build-sim/armament_bench . --transport
python tools/armament_survey.py --sections build-sim/armament_bench --save local/receiver-skin.json
ctest --test-dir build-sim --output-on-failure -R "^(breakup|encounters|cabin|store_flight|store_body|armament_service|time_steps)$"
godot --headless --path native -s res://tests/loadout_ui.gd -- --qa
godot --headless --path native -s res://tests/carried_stores.gd -- --gear-motion --every-tick
godot --path native -- --qa --offline --trial-qa=3 --step-qa --metal-qa --gsh-qa
godot --path native -- --qa --offline --armament-qa
```

`701c873c` 增加独立的 `trial-gsh` 检查。将参数中的文件换为待测包的主程序。结果保存在每次新建的测试目录里，包含配弹画面、同帧的烟尘和材料分层、回放明细及蒙皮偏差。

```sh
python tools/verify_trial.py --exe out/windows/PhysicalAirCombat.exe --case armament --case controls --case trial-gsh --case exhibits --case missions
```
