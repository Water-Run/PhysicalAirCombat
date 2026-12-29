# 台湾海峡道路、桥隧和快速公交

在航图选择「高速公路」「快速路与干线」或「快速公交 BRT」。地面为黄色，高架和桥梁为青色，地下为紫色。高速公路包含互通匝道。快速路与干线包含公开数据中的 trunk、trunk_link 和标明 motorroad 或 expressway 的路段。普通公交线路与轮渡航线不会变成高架公路。

数据来自[福建](https://download.geofabrik.de/asia/china/fujian.html)与[台湾](https://download.geofabrik.de/asia/taiwan.html)两份同日提取。道路、公交线路及站名 © [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)，派生数据库按 [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) 共享。见[许可](../data/city/NOTICE.txt)、[源文件校验值](../data/city/source.sha256)和[本次生成统计](../data/city/transport.json)。估算用于游戏，不能用于导航或工程决策。

## 接续和净空

以前先裁切分区再建桥。在真实高架还没有落地时，裁切处会出现两个人造桥头。现在先按公开中心线的共同端点合并相容线路，再沿整条高架网络找到落地点。只有完成采样、横截面和桥面高度计算后，才按每段中点分配到 756 个分区。真实路口保留分支。过渡段取相邻路宽并共享终端法向。桥梁层级来自公开标注，首层抬升上限按 7.6 米、后续级差按 5.6 米拟合，坡长按 155 米拟合。路面线形、局部车道数和桥梁结构没有逐座实测。

本批有 16,714,892 个可绘路面段。另有 28,514 段命中机场或来源排除区，未放入场景。近景路网与远景的 832,107 个桥面接触段共用端部截面。桥墩候选与下层道路、轨道对照后初选保留 162,547 处，省略 29,202 处有干涉风险的候选。[主桥复核](roads-review29.md)分两批移除 405 和 404 处主跨、锚碇和实桥跨径覆盖范围内的通用支墩，最终保留 161,738 处，合计省略 30,011 处。没有求解实际桥梁承载能力或复原所有跨距。8 栋与交通构件相交的估算楼移除，原始建筑轮廓保留。此后重新生成[轨道和站台净空](railways.md)与夜间灯图。

## 地下段和站点

道路隧道与铁路隧道分别沿原线路保留在航图上。按相接的地下段扣除中间连接点，在符合地表、机场和地物条件的端点装配 10,441 个道路洞口与 3,680 个铁路洞口框架。数字按端点计，双洞和平行线分别计入。侧墙、翼墙和顶部横梁参与碰撞。入口中心没有额外的实心挡板。基础地形仍是一张高度场，没有凿出可供飞机或相机通行的整条地下空间。

按公交关系和道路本身的通行标记分别判断线路与专用路面。混行路段只叠加公交航图，专用路面另绘边缘带和分道线。88 个有名称的站点进入图层，51 个站台与专用道匹配，其中 28 个抬升。站台、立柱和站棚使用同一组可绘制和接触的实体。顶棚和车站样式为近似，未模拟公交车辆或发车时刻。

## 重建和验证

使用[全图地景](terrain.md)和[铁路](railways.md)所需的本机公开缓存。保留当前 `data/city` 作为输入。更换原提取或工艺后使用新的 `local/bake/transport` 候选目录，不复用旧的完成标记。

```sh
python -B tools/transport_source.py
python -B tools/road_network.py
python -B tools/transport_bake.py --geometry
python -B tools/verify_road_joins.py --city local/bake/transport/ready
python -B tools/transport_bake.py --indexes
python -B tools/transport_bake.py --install
python -B tests/test_transit.py
python -B tests/test_settlements.py
ctest --test-dir build-sim -R "strait_contacts|terrain_atlas|breakup"
```

`verify_road_joins.py` 用分配前的站位恢复所有 15,884 处跨区连接，在两边实际压缩网格里找回对应端边。15,029 处地面接缝、829 处桥面接缝可对照，含 5 处公交专用道，最大边缘间距约 1.231 毫米。另外 26 处至少一侧落入排除区。此项只测同一条连续道路跨区的转接，不代表原始地图中任意两个路口都相连。

无窗口客户端 `res://tests/strait.gd` 检查 1,555 个道路航图页，按 12 处观察位置轮换加载。道路、建筑与远景桥面都在顶点处校正经线收敛。C++ 在同一个站台的地板、净空和棚顶三个高度取样，又对两座洞口的顶部与中间取样。能检出整块实心站台和洞口。GPU 最终画面、极限视角和实地外观仍待视窗试飞复核。
