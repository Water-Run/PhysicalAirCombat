# 深中通道的人工岛与进洞口

从海上俯瞰，立交桥下的两条地面路曾在水中中断。查回地图数据，[向西入海的公路](https://www.openstreetmap.org/way/1299456304)带有地下隧道标注。桥梁、路堑和地下通道要分别处理。[深圳市交通运输局的工程介绍](https://jtys.sz.gov.cn/gkmlpt/content/10/10662/mpost_10662561.html)也说明了东人工岛的主线与四条匝道隧道。

| 修订前 | 修订后 |
| --- | --- |
| ![地面道路尽头露在水上](media/coastal-entries/inlet-before.jpg)<br>*图 1　原地面路段在海面戛然而止。* | ![双向路面接上两座明洞和侧墙](media/coastal-entries/inlet-after.jpg)<br>*图 2　入口两侧恢复路堑和挡墙。* |
| ![匝道所在的岛面缺失](media/coastal-entries/island-before.jpg)<br>*图 3　海上匝道下方缺少岛面。* | ![人工岛、机场侧岸线和原有高架](media/coastal-entries/island-after.jpg)<br>*图 4　人工岛陆面承接原有桥路。* |

图为模拟器在相同机位、光照和画质下的两次实拍。图中填土高度、地表材质和洞门构造为游戏近似。只表现地面开口附近的短段，不模拟驶入隧道或地下交通。

## 地面与碰撞

- [东人工岛](https://www.openstreetmap.org/way/689375209)与陆地相接。原补岸工具主要寻找闭合岛线，遗漏了这一段，地形里六处出入口的原始高度仍在海面以下。沿连接的三段岸线核对机场侧低地，保留已有水域。只补负高程缺口及其窄过渡带。
- [西人工岛](https://www.openstreetmap.org/way/689375211)原来已有补岸面，但按露岩估出的岛面盖住了两处路面。两岛的低路堑现在以既有路面为准。模拟器的铺装层厚度为 66 毫米，路下补面占用该余量的下半部分。外侧填土逐渐抬升，局部补面最高 1.25 米。实际地面取已有地形与补面中较高者。这些值不是工程标高。
- 日常飞行和地面接触共用 SI01 三角网。两处概览与精细地形共用的采样点同步修正。补岸后重算了 172 个高架轨道端点的离地量和 67 个柱脚的埋深，轨道两端的绝对位置、轨距以及桥柱顶部不变。
- 两岛八处洞门分别具有侧翼、护墙、横梁、顶板和斜盖，共 136 个接触体。开口中央留空。地下段不铺设一条跨海的地面公路，也不添加虚构的连续桥面。

## 筛查与局限

[候选表](coastal-entries.csv)从原有交通提取记录中筛出 130 个未分配普通门架、原始高程非正的端点。其中 105 个能唯一对应同等级露天道路及地下道路。东、西岸线内分别处理 6 个与 2 个。其余 16 个已有正高程，81 个低位端点仍需核对岸线、下穿形式及地形。另有 20 个连接关系不唯一或不完整的端点和 5 个轨道候选，均未据此生成公路。表内的数量不等于道路缺失数。

[专项用例](../tests/test_coastal_entries.py)读取发布文件，核对 215 个路面中心、868 个边界顶点、10,050 处桥面采样和全部八座洞门。补岸后 SI01 有 371 页、466,648 个三角面，地标档共有 1,890 组与 66,079 个简化接触体。另做了 15,512 次原生局部查询。各指标反映本次游戏地图，不适用于导航。

## 数据来源与重建

© [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)，派生地理数据库按 [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) 提供。本次核对使用[校验表](../data/city/source.sha256)中的广东、福建、台湾和浙江提取资料。[出入口记录](../tools/coastal_entries.json)保留提取文件名、原始道路与岸线编号、方向和宽度。地形及影像另见[地形署名](../data/terrain/NOTICE.txt)和[地表署名](../data/surface/NOTICE.txt)。

[补岸脚本](../tools/coastal_entries.py)输入为修订前同一地图的完整城市目录，输出为独立暂存目录。保留原目录的其他文件，将六个输出文件配套使用。若同时复核来源，再传入同日 PBF 目录、交通提取中间文件和一个新建的本地参考文件路径。

```text
python -B tools/coastal_entries.py --city local/original/data/city --out local/review/data/city
python -B tools/coastal_entries.py --city local/original/data/city --cache local/cache --controls local/bake/transport/controls.json --reference local/review/shore.jsonl --survey local/review/candidates.csv --ledger local/review/entries.json
python -B tests/test_coastal_entries.py
python -B tests/test_transit.py
ctest --test-dir build-sim -R "strait_contacts|landmark_contacts" --output-on-failure
```
