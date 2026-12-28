# 台湾海峡铁路地景

在航图的图层中选「铁路网」，另可单看「地铁与轻轨」和「高速铁路」。黄色为地面线路，青色为高架，紫色为地下路段，灰色为层位待核。站名随缩放和画面空间显示。低空可从福州站一带查看成组站台、接触网、道床和桥面。站台、线路和桥梁未按实测竣工资料核准，不能用于导航。

![铁路航图及站名](media/pause-railway.webp)

*图 1　铁路航图。线路颜色区分地面、高架和地下区间。*

| 福州站附近 | 高架区间 |
| --- | --- |
| ![多组站台和线路](media/rail-north.webp)<br>*图 2　福州站附近，站台分布在成组的轨道之间。* | ![道床、轨面和接触网](media/rail-viaduct.webp)<br>*图 3　高架段的轨面、道床与接触网分别建模。* |
| ![桥下净空和支柱](media/rail-under.webp)<br>*图 4　从桥下检查支柱是否挡住下层通道。* | ![上空俯看铁路走廊](media/rail-urban.webp)<br>*图 5　俯视城市铁路走廊，检查沿线建筑退让空间。* |

## 生成与检查

本地区域取自 Geofabrik 同日提取的[福建数据](https://download.geofabrik.de/asia/china/fujian.html)和[台湾数据](https://download.geofabrik.de/asia/taiwan.html)。线路、站名和站台数据 © [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)，派生数据库依 [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) 共享。见[数据说明](../data/city/NOTICE.txt)。高程来自现有地形缓存。

在 `local/cache` 准备[清单](../data/city/source.sha256)对应的两份 PBF 和高程页。执行 `python -B tools/railways.py` 后重跑 `python -B tools/night_atlas.py` 同步补建楼净空。程序需要 osmium、NumPy、SciPy 和 Shapely。按每股轨道累加，约 6,117 km 位于地面，约 2,906 km 位于桥上，含约 486 km 城轨地面和高架段。按高速标记统计的可见线路约 2,820 km。平行线路分开计入，同一线路的地面、高架和地下段也分别计长。沿线实景仍需核对。

共 4,297 km 地下线路与 167 km 层位不明确的地铁线路只绘在航图。共读取 1,090 个具名站点。在 867 个通过尺寸和形状筛选的站台中，720 个匹配到附近同向轨道，其中 248 个有明显抬升。147 个未匹配的轮廓保留待核。详见[生成统计](../data/city/railways.json)。没有模拟列车运行。

- `railways.rls` 以 4 km 方格组织。每段的方向、两端标高、截面交接点、桥墩和电杆在 C++ 与 Godot 中使用同一条记录。桥梁坡道按沿连通线路到最近落地点的距离拟合。层数差转换为高差时按每层 5.6 米估计。高度、桥型、杆距和接地材质并非实测。近景采用钢轨和道床几何，枕木由程序着色。
- RR02 按 545、762、1,067、1,435 和 1,880 毫米分组，另有 762 与 1,067 毫米共轨。共轨按一条钢轨共用的形式拟合。无轨距标注时沿同类连通轨道查最近标注，约 1,041 km 由此推断，仍未匹配的约 98 km 使用类型默认值。车轮、导向机构和钢轨截面的差异还有简化。
- `railway-map.rlm` 保存航图线段与站名。地下段沿原线路显示，不在地面生成碰撞墙。
- `rail-clearance.json` 记录与线路冲突的程序补建楼。全图道路统一之前为 9,698 栋，重算后为 9,693 栋。绘制、灯图和碰撞都跳过这些记录，原始建筑轮廓保留。与站台重叠并有交通或屋盖标签的建筑，按既有屋顶轮廓和估算净空处理。轮廓建筑外框的碰撞仍以有向包围盒近似。重建城市数据后需同步重新生成。
- 福州上藤站原先误将站台放在街面。[一股轨道](https://www.openstreetmap.org/way/627506223)与[另一股轨道](https://www.openstreetmap.org/way/682099621)在源提取中均标明隧道和相对层级 −2。[站台本身](https://www.openstreetmap.org/way/1056598230)有地铁标签，缺高度值。回归现分别检查上藤站上方街面没有站台碰撞、福州站地面站台有碰撞，并保留轨道、桥梁、电杆和桥下穿过的对照。
- 用 `python -B tests/test_transit.py` 核对轨距、生成长度、站名分层与补建剔除。用 `ctest --test-dir build-sim -R "breakup|strait_contacts"` 检查实际接触。原生脚本 `res://tests/strait.gd` 读取铁路网格，逐组核对轨头位置。
