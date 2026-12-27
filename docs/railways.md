# 福建铁路地景

在航图的图层中选「铁路网」。黄色为地面线路，青色为高架，紫色为地下路段。站名随缩放和画面空间显示。低空可从福州站一带查看成组站台、接触网、道床和桥面。站台、线路和桥梁未按实测竣工资料核准，不能用于导航。

![铁路航图及站名](media/pause-railway.webp)

| 福州站附近 | 高架区间 |
| --- | --- |
| ![多组站台和线路](media/rail-north.webp) | ![道床、轨面和接触网](media/rail-viaduct.webp) |
| ![桥下净空和支柱](media/rail-under.webp) | ![上空俯看铁路走廊](media/rail-urban.webp) |

## 生成与检查

本地区域取自 [Geofabrik 的福建数据](https://download.geofabrik.de/asia/china/fujian.html)，使用 `fujian-261225.osm.pbf`。线路、站名和站台数据 © [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)，派生数据库依 [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) 共享。见[数据说明](../data/city/NOTICE.txt)。高程来自现有地形缓存。

在 `local/cache` 准备上述 PBF 及地形烘焙所用高程页，再执行 `python tools/railways.py`。程序需要 osmium、NumPy 和 Shapely。按每股轨道累加，约 4063 km 位于地面，约 1602 km 位于桥上，另有 3490 km 地下段仅出现在航图。此次提取到 137 处可拟合站台轮廓、315 个具名站点。未包括列车运行和可进入的隧道。

- `railways.rls` 以 4 km 方格组织。每段的方向、两端标高、截面交接点、桥墩和电杆在 C++ 与 Godot 中使用同一条记录。桥梁坡道按沿连通线路到最近落地点的距离拟合。高度、桥型、杆距、天气和接地材质并非实测。近景采用钢轨和道床几何，枕木由程序着色。
- `railway-map.rlm` 保存航图线段与站名。地下段沿原线路显示，不在地面生成碰撞墙。
- `rail-clearance.json` 记录与线路冲突的 3966 栋程序补建楼（加入泉厦后）。绘制和碰撞都跳过这些记录，不改原始城市数据库。与站台重叠并有交通或屋盖标签的建筑，按既有屋顶轮廓和估算净空处理。实测建筑外框的碰撞仍以有向包围盒近似。重建城市数据后需同步重新生成。
- `tests/impact_checks.cpp` 检查轨道、桥梁、电杆、站台和桥下穿过的对照。运行 Godot 脚本 `res://tests/land.gd -- 2 rail` 留存机位。编辑器与发行包的离线检查包含铁路图层。
