# 逐型数据总表

U1190、U1193 要求每个逐型数值都能查到来源。这里每个主题一张 CSV，写明数值、出处和程序在哪里读取它。根因见[根因总表](../../docs/requirements/roots.md)第 1、2 类。

表头固定为：

`aircraft,system,item,value,unit,kind,source,used_by,note`

| 列 | 写法 |
| --- | --- |
| `aircraft` | `data/fleet.json` 的机型编号。导弹、炮和座椅可写自己的编号 |
| `system`、`item` | 小写英文，同一含义在各型用同一个名称 |
| `value`、`unit` | 国际单位。没有数据时 `value` 留空 |
| `kind` | 见下表 |
| `source` | 能复查的出处：书名和页码、报告号或网址。`fitted`、`shared` 写推算依据 |
| `used_by` | 程序读取处，多处用 `; ` 分开。源码写 `文件#标识`，标识是函数名或那一处独有的一小段代码，不含分号，检查会确认它还在文件里。JSON 写 `文件#字段`，检查会比对两边数值；只指某个条目、不比对数值时写 `文件#"条目名"`。不写行号 |

| `kind` | 含义 |
| --- | --- |
| `published` | 同型号的公开资料 |
| `photo` | 从同型号实拍量取 |
| `fitted` | 按本型条件拟合或估算 |
| `shared` | 多型共用的默认值，等待逐型核对 |
| `unsourced` | 程序里有数值，但没有记录出处 |
| `missing` | 还没有数据 |

`new-types.csv` 是已排入制作、还没有完整外形的机型的待查表。缺的照片角度也按 `missing` 登记，`system` 写 `photo`。

## 轮位

`gear.csv` 给每型登记四项公开值：`wheelbase`（前后轮距）、`wheel_track`（主轮距，取支柱中心，不是最外侧机轮的总宽）、`nose_to_main`（机头到主轮）和 `parked_height`（停机总高）。查不到的写 `missing`。

`surfaces.csv` 另登记 `nose_to_tip_leading`（机头到翼尖前缘）。没有网格的机型，机翼站位由面积和后掠角估算，与公开位置最多差 5.27 米（A380），录入公开翼面时改正。

前三项和机翼这一项由 `tools/wheel_stations.py` 与 `data/fleet.json` 比较。差值超过 0.06 米就登记在 `wheel_stations.json`，只减不增。`python3 tools/wheel_stations.py report` 逐型列出公开值、现值和差值。

`nose_static_drop`、`main_static_drop` 是从支柱全伸、轮胎刚触地到停机时机身下降的距离，含轮胎下沉，取自手册的顶升表和地坑图。`nose_strut_shortening`、`main_strut_shortening` 由同一架飞机的滑行与进近照片量出，只含支柱。

四型客机的实测支持主起在参考重量（空重加 75% 油）下静载压到全行程 84%。其他重量和重心由气体曲线按实际载荷算出，不固定在 84%。前起的 84% 定在哪个载荷上待裁定，因为前轮承重随重心变化很大。有公开行程的机型用公开值，目前只有 A320（前 0.43 米，主 0.4699 米）。

`nose_static_share` 是前轮承重比例，来自 `data/fleet.csv` 的 `nose_load` 列，它决定重心在前后轮之间的位置。美军道面设计表给的主轮承重通常取重心最靠后的情况；手册给出允许范围时取中点。

## 油箱

`fuel.csv` 登记内油、左右翼与机身的份额、耗油顺序、查到的分箱容积和装不下的升数。程序读的几何在 `data/fuel-tanks.json`：每翼的油箱舱、归机身油箱的翼根舱和机身方格。JSBSim 油箱、重心、惯量、晃动、破口漏油、受损范围和模型里的油箱都由这一份算出，不另存中心或盒子。

没有公开分箱数据的机型，由 `tools/tank_bays.py fit` 在机体的可用空间里拟合，避开座舱、发动机、进气道、轮舱、起落架行程和其他设备。没有网格的机型用圆截面机身和按推力估的发动机代替，只够检查量级。`short` 是可用空间装不下的升数，只减不增。它表示登记内油、翼厚或机身截面至少有一项要核对。

改机体外形或油箱后，烘焙模型，用 `native/tests/movement.gd` 录一次收起落架的姿态，再运行 `tools/tank_bays.py check`。结果写入 `data/validation/tank-fit.json`，`tests/test_tank_tables.py` 核对它是否对应当前油箱，任何一项相交超过 2% 就报错。油箱壁还要从外面逐点看不见：机身格向外放大 12 mm（大型机 30 mm，留给蒙皮和框），翼内舱取自身的上下壁，沿 14 个方向射线，有一点露出就报错。

## 进气道截面

`inlet_sections.json` 记录模型进气道的净截面，由 `tools/inlet_sections.py write` 在烘焙后的模型上量得。`check` 不需要模型：喉道通不过发动机额定流量，或与模型入口段相差超过 3% 就报错。`short` 列出模型管道过窄的机型，只减不增。

## 检查

`python3 tools/traits.py check` 检查格式、出处、读取处和数值一致性，并统计两型以上数值相同又没有公开或实拍依据的项目。统计结果不得超过 `limits.json`。修好一批后运行 `python3 tools/traits.py tighten`，把上限降到当前值，之后不能再回升。

`python3 tools/traits.py report` 列出全部共用值和涉及的机型。

共用值只说明需要核对，不等于数值错误。同系列机型确实相同时，写明公开出处即可通过。

## 设备露出与飞行中的接触

这两份清单要先烘焙模型，再运行工具，不在 CTest 里自动比对。

- `equipment_skin.json`：机载设备盒伸出外皮的比例，由 `tools/equipment_skin.py` 检查。
- `transit_contacts.json`：只在飞行中出现、确有相对运动的接触，由 `tools/transit_contacts.py` 检查。先跑 `native/tests/gear_sweep.gd` 和 `gear_transit.gd`，再对 `sweep`、`transit`、`straight` 各跑一次 `tools/crossing.py`。挂架装在机翼上的座面，以及随机翼弯曲的部件与不弯的翼皮相比产生的假接触，工具会分开，不记入清单。

## 现役武器表

`armament-` 开头的四张表用自己的表头，不经过 `tools/traits.py`，由 `tests/armament_checks.cpp` 检查。只收型号、年代、外形尺寸和制导类别。`armament-era.csv` 写明每型默认挂载代表的年份和使用方。没有服役的机型，每种弹都要写明是试射过还是按年代推断。同一个检查还核对 `guns.csv` 的备弹与程序是否一致。

- `armament-service.csv`：机型、使用方、型号、开始与停止服役的年份、可信度、出处。年份查不到写“未查到”，型号只有原型机、试飞中用过写“试飞”，只试验或只有计划写“未服役”，后者不参加比对。可信度“高”指官方或专业刊物写明了机型与年份，“中”指年份取自该弹本身或百科条目，“低”指只有名单或年份不明。
- `armament-types.csv`：每个型号的制导类别与尺寸，`store` 一列是程序里对应的挂载名，空着表示还没有。
- `armament-gaps.csv`：服役表里有而 `src/stores.cpp` 不提供的逐项清单。程序补上一项就要删掉对应一行，原来能挂的变成不能挂会报错。加新机型后用 `armament_checks . --list` 重写这张表。

只由电脑驾驶的机型目前只列空空弹，空地武器没有列。歼-8I 和歼-8II 和平典范没有查到可引用的挂载记录，还没有条目。
