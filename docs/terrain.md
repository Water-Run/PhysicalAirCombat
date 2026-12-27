# 台湾海峡地景

首批规划覆盖福建全境、台湾本岛和海峡，包含金门、马祖、澎湖、绿岛、兰屿、彭佳屿等离岛。[区域定义](../data/strait.json)采用 WGS84，经度范围为 `[115°E, 125°E)`，纬度为 `[21°N, 29°N)`。西、南边界计入，东、北边界排除。按整度向外留出余量，便于分包，邻近陆地和海面也会进入清单。

范围参考[福建省农业农村厅的地理概况](https://nynct.fj.gov.cn/zjnyt/fjny/)与[国土测绘中心的 WGS84 坐标表，第 2 页](https://ws.moi.gov.tw/Download.ashx?icon=..pdf&n=QlIyMTIyNzYucGRm&u=LzAwMS9VcGxvYWQvT2xkRmlsZV9OTFNDL3VwbG9hZGZpbGUvQlIyMTIyNzYucGRm#page=2)。七星岩和小兰屿都在北纬 22° 以南，裁到 22° 会漏掉南端。

## 生成离线清单

在仓库根目录用 Python 3.7 或更高版本运行，无需安装 FlightGear 或第三方库。

```sh
python tools/plan_terrain.py
python tools/plan_terrain.py --output build/strait-manifest.json
python -B tests/test_plan_terrain.py
```

第一条命令打印摘要，第二条导出 JSON。工具只计算索引，不下载地景，也不判断哪些瓦片含有陆地。用 `--region` 可指定同格式的整度矩形，当前支持东经 0° 至 180°、北纬 0° 至 62°。

| 层级 | 首批数量 | 用法 |
| --- | ---: | --- |
| 10° × 10° 目录 | 2 | `e110n20`、`e120n20`，只选各目录中与区域相交的块 |
| 1° × 1° 块 | 80 | `chunks_1deg` 按纬度、经度升序排列，`base_path` 为相对目录 |
| SimGear bucket | 2,880 | `bucket_ids` 给出传统 STG 地景的瓦片编号，块内从西南开始逐行向北 |

每个 bucket 高 1/8°。在本区域，北纬 22° 以南每个 1° 块有 8 列 × 8 行，往北改为 4 列 × 8 行。编号仍为列号保留 3 位，因此在 4 列区相邻两行的编号有空隙。总数为 `10 × 64 + 70 × 32 = 2880`。测试会反解所有编号，逐格验证 5,120 个 1/8° 方格恰好各覆盖一次。算法依据 SimGear 的 [SGBucket 索引定义](https://github.com/FlightGear/simgear/blob/next/simgear/bucket/newbucket.hxx)和[目录、跨度实现](https://github.com/FlightGear/simgear/blob/next/simgear/bucket/newbucket.cxx)。

例如在东经 120°、北纬 22° 开始的块，首个候选路径为 `Terrain/e120n20/e120n22/4922368.stg`。导入时先匹配实际文件索引，再收集 STG 引用的地形、模型和材质，同时核对 `Objects`、`Models` 与 `Airports` 的依赖。海面块可能没有独立文件，只有经水陆掩膜确认的纯海面才可自动补水。缺失的陆地数据应在制作时标记。其他格式如 VPB 要用对应索引。参见 [FlightGear 地景目录说明](https://wiki.flightgear.org/Installing_Scenery)与 [TerraSync 文件索引](https://wiki.flightgear.org/Terrasync)。

## 离线高程包

[随仓高程包](../data/terrain/strait.acd)来自 [AWS 的 Mapzen Terrain Tiles](https://registry.opendata.aws/terrain-tiles/)，采用 [Skadi](https://github.com/tilezen/joerd/blob/master/docs/formats.md) 的 80 个 3,601 × 3,601 高程块。[原始数据的校验清单](../data/terrain/source.sha256)记录每个文件的 SHA-256。机场数据按 [OurAirports 的公开数据](https://ourairports.com/data/)整理，15 条场景跑道记录分布于 12 座机场。展示采用设计标高与平整后的跑道，花莲两条相邻跑道共享标高。仅用于游戏。

重建时在独立 Python 环境安装 NumPy，执行 `python tools/bake_terrain.py`。工具从公共数据源拉取缺少的原始块并缓存在 `local/cache/`，检验哈希后才重建。若修改[机场数据](../data/airfields.json)，还应执行 `python tools/aircraft.py` 以同步 C++ 跑道定义。

ACD1 存储每度 900 个区间，约 110–123 米间距。对原始样点低通后抽取，相邻块共享边缘，海底深度裁到 −6 米，海面碰撞高度为零。平整跑道和过渡带后保留整米高程。每个点相对前点存储有符号差值，海面与大差值使用三字节编码。另附每度 75 个区间的总览层。C++ 物理端按需解压并最多保留四个细节块。地形数据不会随渲染帧率改变。

回归抽检所有整度边界、玉山、武夷山区、澎湖、兰屿、海峡水面与跑道。每条跑道沿长度取 21 个截面，检查中心线与两侧共 882 个点。校验目标是接触面与设计标高一致。采样间距以下的小礁石、岸堤和构筑物仍需补充精细模型。

### 数据署名

Mapzen Terrain Tiles. Global ETOPO1 terrain data from the U.S. National Oceanic and Atmospheric Administration. Global GMTED2010 and SRTM terrain data courtesy of the U.S. Geological Survey. 另见 [Mapzen 各地区的数据来源与署名](https://github.com/tilezen/joerd/blob/master/docs/attribution.md)。机场位置与跑道来自 OurAirports，公有领域。

## 后续增强方案

### 估算安装体积

若每个 1° 块存 1,201 × 1,201 个 16 位高程样本，全区原始高度层约 220 MiB。提高到 3,601 × 3,601 后约 1.93 GiB。两者均未计纹理、建筑、网格、压缩或海面去重。先分别制作山地、城市海岸、纯海面样块，实测下载、安装与峰值内存，再确定各层预算。

### 分包与离线使用

基础包覆盖全区的低精度地表、海岸线和水陆掩膜。增强包按 1° 块拆分，共享材质和模型按内容去重。记录每批数据的来源、许可、版本、大小和校验值。下载完成后校验并原子替换，断网时保留基础包和已安装增强包。

### 细节层次和地面接触

用视距和屏幕误差选择网格精度，优先预读飞行方向及跑道附近的瓦片。相邻网格共用边界采样，北纬 22° 处验证一对二拼接。地面接触查询使用统一高程及垂直基准，避免随渲染精度切换而跳动。地理坐标保留双精度，提交 GPU 前转换到相机附近的局部坐标。

### 在设备上验收

从闽西山区经沿海、海峡、澎湖到台湾东岸连续飞行，另沿南端跨越北纬 22°，检查裂缝、海岸线、离岛、缓存回收与断网回退。当前自动测试只证明索引覆盖，实景质量和设备性能仍需导入素材后验证。

## 福州城市补景

2026.12.26.1 包含 69 个分区。已有轮廓和程序补建分开记账。数据索引与道路、桥面、桥墩、护栏、灯杆和机场设施使用同一套地理参考。近处的碰撞查询不依赖当前画面是否绘制该栋楼。

1. `tools/municipal.py` 将地表分类计数转换为有符号整数，再计算补建概率。未建成样本不会因无符号减一而得到最大值。
2. `tools/filter_estates.py` 使用邻近建成像元比例、坡度、局部高差和遥感植被指数区分环境。林地、水域、耕地、草地等不会被当成空置的住宅地块。城市分区内部的山脊同样适用山地约束，稀疏区域的估算楼高更低。
3. 原始建筑轮廓与桥梁数据保留。渲染层次和空间碰撞索引由 `tools/metro_batches.py` 重建。已筛选的分区会记录模型版本，重复执行筛选不会再次删减。
4. 在包含 NumPy 的 Python 环境运行 `python tests/test_settlements.py` 检查打包索引。带有地形制作缓存和 SciPy 时，第二项检查会按原始分类、地形及植被重复验证选址。

| 已有建筑轮廓 | 连片城区补建 | 郊区补建 | 村镇补建 | 山地补建 |
| ---: | ---: | ---: | ---: | ---: |
| 29,496 | 180,747 | 66,111 | 2,480 | 2,227 |

上述数值是游戏地景内的对象统计，不能代替实际人口、楼高或城市建筑普查。

## 闽东和莆田沿海扩展

这次合入已有的宁德、三都澳、霞浦、嵛山岛、莆田、秀屿、湄洲岛和南日岛数据。该阶段全图共 118 个碰撞和绘制分区，20 个城镇影像页，另有福州主城。用 `tools/coast_municipal.py` 生成，输入的 OSM 和遥感数据分别见[城市许可](../data/city/NOTICE.txt)与[地表许可](../data/surface/NOTICE.txt)。以下统计包含福州，程序补建和有轮廓记录的建筑分列。

| 有轮廓记录 | 连片城区补建 | 郊区补建 | 村镇补建 | 山地补建 |
| ---: | ---: | ---: | ---: | ---: |
| 34,050 | 360,723 | 157,122 | 4,940 | 3,424 |

水面接触和地表着色现在共用 `metro.water` 的 WT01 文件头。西北角、经纬度采样率和行列数决定覆盖范围。着色器用的 `metro.grid` 每个像素来自 2×2 个接触格，数值为湿格数乘 63。远景仍会按距离滤波，河岸有约一个显示像素的混合区。NL01 灯光图的旧版和扩展版分别按各自的地理范围投影，压缩画质不改变边界。

运行 `python -B tests/test_settlements.py` 可逐格复核水域、城镇遮罩分页、分区原点、连续碰撞索引与补建统计。最后一项补建重算需要本机地类缓存。自动检查不能证实每座桥的高度，也不能替代低空日夜飞越。

## 厦门湾、泉州与金门

厦门岛、高崎与集美、海沧、翔安、同安、金城与烈屿、金湖与金沙、泉州老城、洛江、晋江、石狮和水头共新增 12 页。另有 21 块周边分区衔接道路和桥梁。全图共 151 个分区、32 个城镇页和福州主城。33 个新增分区合计 19,656 个轮廓建筑、470,132 个估算建筑，另重建泉州湾北侧两个旧分区。统计为铁路净空剔除之前的数值。全图场景按记录跳过与轨道相交的 3,966 栋补楼。

| 鼓浪屿与厦门岛 | 金门 |
| --- | --- |
| ![鼓浪屿上空](media/bay-island.webp) | ![金门西部](media/bay-kinmen.webp) |
| ![厦门湾白天](media/bay-harbor.webp) | ![厦门湾灯光](media/bay-harbor-night.webp) |
| ![泉州沿江](media/bay-river.webp) | ![金门大桥附近](media/bay-strait.webp) |
| ![厦门高崎](media/bay-ZSAM.webp) | ![晋江跑道反向进近](media/bay-ZSQZ-opposite.webp) |

[福建](https://download.geofabrik.de/asia/china/fujian.html)和[台湾](https://download.geofabrik.de/asia/taiwan.html)取自 Geofabrik 2026-12-25 同日提取。两份数据互补，金门使用后者。只提取游戏需要的公开地物。相同记录去重，按已建分区和跑道预留道路与建筑空间。按游戏跑道轴线、横向偏移、楼体包围半径和地面标高限制自动推测的楼高，保留标注的楼高与楼层。倾斜面仅是场景补建规则。楼层、岸线、桥墩、灯光密度和低空接触仍受数据分辨率限制，地景不能用于导航。

岛间海面在原始高程中有几米的正值，导致水面和接触属性同时出错。利用 [ESA WorldCover 2021](https://esa-worldcover.org/en/data-access) 的地类概览，在覆盖块里查找同时连到东边和南边的最大水域。仅在厦门湾及附近的校正范围将这些格位写入高程的海面编码，再按跑道标高整平。306,608 个采样点覆盖这片海面，包含已有负值。公开的 `bay.sea` 供离线烘焙，`strait.acd` 中的负值只表示海水，绝对值无水深意义。90 至 120 米量级的高程网格仍会简化窄水道、小岛和堤岸。内河掩膜与灯图覆盖经度 117.75 至 120.75、纬度 24.125 至 27.125。原水域掩膜重叠区域逐字节相同。

离线重建使用 NumPy、SciPy、rasterio、tifffile、osmium 和 Shapely。备好原城市生成的 `local/bake/metro/public.jsonl`、哈希清单对应的地形、地类缓存和两份 PBF 后，按顺序执行以下命令。更换海岸遮罩时重跑第一行。仅重新生成高程时可直接使用库内的 `bay.sea`。

```sh
python tools/bay_water.py
python tools/bake_terrain.py
python tools/bay_municipal.py --refresh
```

候选在 `local/bake/bay-ready`。复核 `manifest.json` 后，按清单将 `towns.webp` 放到 `data/surface`，其余文件放到 `data/city`。再运行 `tests/test_settlements.py` 与 `terrain_atlas`。用 `native/tests/land.gd` 依次传入 `-- 2 bay ZSAM`、`-- 2 bay ZSQZ`、`-- 2 bay RCBS` 复拍三座机场正反两端、岛间水面和夜景。

## 远景桥面和轮渡水道

`BR01` 以福州附近为存储原点，顶点跨越不同纬度。渲染时先线性平移到当前观察原点，再逐顶点做经线收敛修正。只修正福州原点会让厦门一带的远景桥面向西漂移约 800 米。当地道路、桥墩、碰撞与渡轮线路无需改道。

运行 `native/tests/land.gd -- 2 gulangyu`，在厦门、福州、泉州三处核对桥面落点，复拍鼓浪屿、鹭江水道、夜景及演武大桥。远景桥面与地理坐标的水平投影误差上限为 0.15 米，另核对水道上有无重复桥面。渡轮航线不生成路面、灯带或碰撞。

## 台湾海峡全域航图

`python tools/strait_satellite.py` 从已生成的 52 个陆地素材格和 WorldCover 原分类格构建 `data/surface/strait.webp`。底层使用 NASA GIBS 的 [Blue Marble 带地形和水深晕渲图](https://science.nasa.gov/earth/earth-observatory/blue-marble-next-generation/base-topography-bathymetry/)，补足海面和缺测区域。全球底图在本区的请求窗口为 2400 × 1920 像素，合成成果为 5000 × 4000 像素，覆盖 10 × 8 个经纬格。陆地样本来自 [ESA WorldCover](https://esa-worldcover.org/en/data-access) 的 2021 年 Sentinel-2 合成反射率。海面含水深晕渲，各层成像日期不同。

旧版只有本机旁的 3 × 3 经度纬度块覆盖粗地形。远海无值黑色被画到了航图上，近海浑浊水面还会显出遥感分块的边界。现在先按独立水体分类计算面积比例，再合成全图。缩近后叠加周边高分辨率页，空像素保留全图颜色。复查 `--qa --offline --chart-qa`，包括大比例尺的福州机场和缩小后的福建海岸。
