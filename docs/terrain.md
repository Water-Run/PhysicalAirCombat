# 台湾海峡地景

首批规划覆盖福建全境、台湾本岛和海峡，包含金门、马祖、澎湖、绿岛、兰屿、彭佳屿等离岛。[区域定义](../data/strait.json)采用 WGS84，经度范围为 `[115°E, 125°E)`，纬度为 `[21°N, 29°N)`。西、南边界计入，东、北边界排除。按整度向外留出余量，便于分包，邻近陆地和海面也会进入清单。

最新交通层、道路分段方法及复查见[高速、快速路、公交和桥隧](transport.md)与[铁路、地铁和轻轨](railways.md)。下文的分区数、里程和桥面段数按当时的烘焙批次保留。

澎湖、台海及外围近岸的共同高程与碰撞校验见[海域与岸上基础](coast.md)。原厦门湾专用遮罩仍随全图一起生效。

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
| ![鼓浪屿上空](media/bay-island.webp)<br>*图 1　鼓浪屿周围的水道与厦门岛岸线。* | ![金门西部](media/bay-kinmen.webp)<br>*图 2　从金门西部向海面观察低矮岸坡。* |
| ![厦门湾白天](media/bay-harbor.webp)<br>*图 3　白天的厦门湾，近处港区和远岸同时可见。* | ![厦门湾灯光](media/bay-harbor-night.webp)<br>*图 4　入夜后，沿岸灯光勾出港区与道路。* |
| ![泉州沿江](media/bay-river.webp)<br>*图 5　泉州沿江城区，桥面跨过主河道。* | ![金门大桥附近](media/bay-strait.webp)<br>*图 6　金门大桥附近，跨海桥面与两端的陆地相接。* |
| ![厦门高崎](media/bay-ZSAM.webp)<br>*图 7　高崎机场，沿跑道向海湾辨认起降方向。* | ![晋江跑道反向进近](media/bay-ZSQZ-opposite.webp)<br>*图 8　从反方向接近晋江机场，跑道两端的视野不同。* |

[福建](https://download.geofabrik.de/asia/china/fujian.html)和[台湾](https://download.geofabrik.de/asia/taiwan.html)取自 Geofabrik 2026-12-25 同日提取。两份数据互补，金门使用后者。只提取游戏需要的公开地物。相同记录去重，按已建分区和跑道预留道路与建筑空间。按游戏跑道轴线、横向偏移、楼体包围半径和地面标高限制自动推测的楼高，保留标注的楼高与楼层。倾斜面仅是场景补建规则。楼层、岸线、桥墩、灯光密度和低空接触仍受数据分辨率限制，地景不能用于导航。

岛间海面在原始高程中有几米的正值，导致水面和接触属性同时出错。利用 [ESA WorldCover 2021](https://esa-worldcover.org/en/data-access) 的地类概览，在覆盖块里查找同时连到东边和南边的最大水域。仅在厦门湾及附近的校正范围将这些格位写入高程的海面编码，再按跑道标高整平。306,608 个采样点覆盖这片海面，包含已有负值。公开的 `bay.sea` 供离线烘焙，`strait.acd` 中的负值只表示海水，绝对值无水深意义。90 至 120 米量级的高程网格仍会简化窄水道、小岛和堤岸。内河掩膜与灯图覆盖经度 117.75 至 120.75、纬度 24.125 至 27.125。原水域掩膜重叠区域逐字节相同。

离线重建使用 NumPy、SciPy、rasterio、tifffile、osmium 和 Shapely。备好原城市生成的 `local/bake/metro/public.jsonl`、哈希清单对应的地形、地类缓存和两份 PBF 后，按顺序执行以下命令。更换厦门湾遮罩时重跑第一行。仅重新生成高程时可直接使用库内的 `bay.sea`、`strait.sea` 和 `shore-foundations.json`。更换全图遮罩的顺序见[近岸重建](coast.md)。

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

## 台湾岛地景开发记录

在原有 151 区上接入台湾岛网格 233 区。台北、高雄和台中附近细分为半边长分区。新增 569,957 栋有平面轮廓的建筑，其中 71,303 条含楼高或层数标签。另有 493,958 栋按邻域筛选的补建楼。公路表面按实际生成的中心线累加约 66,122 km，高架和桥面约 4,250 km。平行车道和交叉口分别计长，不能当作实地里程。233 区不包括澎湖群岛及所有外围小岛。

道路、墙面和远景桥梁只在接近时读入。桥梁远景按 12 km 方格建立目录，桥面顶点仍取自物理接触截面。碰撞按查询位置独立筛选分区，不依赖画面是否完成加载。旧版 32 页城镇高分辨率影像继续使用。台湾岛地表目前读取全图的一度遥感页，已有的分区地类掩膜与后续近景细化分开验收。

### 内陆水域与夜景

两个 Geofabrik 提取的复制时间均为 2026-12-25 21:21:35 UTC，摘要见[校验清单](../data/city/source.sha256)，使用许可见[城市数据说明](../data/city/NOTICE.txt)。从两份同日提取生成 9,226,554 个内陆水体格。每度 6,144 个格，水面总览每个像素仍取相邻 2 × 2 个格子的湿格数乘 63。

- `metro.water` 保留原西北角、宽高和每度采样数。WT02 逐行存储湿区间的开始列和结束列，左闭右开，行目录中记录端点序号。物理查询按行二分检索。支持读取 WT01 位图。
- `metro.grid` 与 `night.atlas` 分别用 WG02、NL02 存储一度影像。每个格子独立压缩。当前 3 × 3 度窗口与卫星和高度页同时切换。夜间两通道来自可见建筑和路面密度，已按几何记录跳过补建楼净空剔除项。灯光为显示估算。
- 水域边界受地物精度和格子大小限制。溪流、桥下地物和道路转接还需逐段复查。海面沿用高程网格及厦门湾校正。

### 离线复现

使用已校验的福建、台湾公开 PBF、高程、WorldCover 与 Sentinel 缓存。将源文件放入 `local/cache`。Python 另需 NumPy、SciPy、rasterio、tifffile、osmium 与 Shapely。没有原始缓存时，可以直接验证随仓数据。重新生成前保留旧目录，更新来源后使用空的候选输出目录，避免沿用上次烘焙的完成标记。

```sh
python -B tools/taiwan_municipal.py --extract --partition --bake
python -B tools/strait_municipal.py --install local/bake/tw-ready/island.json
python -B tools/strait_municipal.py --extract
python -B tools/strait_water.py
python -B tools/night_atlas.py
```

复查 `python -B tests/test_settlements.py`、`ctest --test-dir build-sim -R "terrain_atlas|strait_contacts"`。打包地景数据后可用以下命令检查部署目录，最后两条分别检查标准和紧凑档。将示例的绝对路径替换为实际部署目录。

```sh
python -B tools/package_data.py windows
python -B tools/verify_strait.py --data out/windows/data --compare
godot --headless --path native -s res://tests/strait.gd -- /absolute/path/out/windows/data
godot --headless --path native -s res://tests/strait.gd -- /absolute/path/out/windows/data compact
```

首批 384 区已核对 15,628 个道路页、8,083 个建筑外墙页和 645,374 个远景桥面段。C++ 按含对应物件的区域各抽一个样本，复查轮廓建筑 363 区、补建楼 316 区、桥墩 312 区、桥面 341 区。无窗口客户端在台北、高雄、台中、厦门、福州间切换后返回台北，复查时读取了原生网格、分区与夜间数据。上述检查没有测量 GPU 画面、实际飞行帧时间或各地物与实拍的误差。

## 厦漳泉、三明、龙岩和其余地区的补区

在上述 384 个分区以外，按两份民用地物清单逐区补上 372 片。原有厦门、泉州、金门、福州及沿海分区继续使用。外圈按福州原烘焙边界确定归属，避免把早期只生成一部分的矩形当成已覆盖地区。首轮检查在最西侧找到一条未接完的干道，向外保留了 3,891 米的原始延伸段。新增分区包含澎湖、马祖和福建内陆。合计 756 片。

| 对象 | 本次补区 | 全图登记 |
| --- | ---: | ---: |
| 有平面轮廓的建筑 | 19,889 | 643,550 |
| 程序补建楼，铁路净空剔除前 | 445,036 | 1,935,512 |
| 桥面段 | 189,336 | 834,710 |

### 如何判断还有没有空白地区

`tools/strait_coverage.py` 对照两份校验过的 PBF。具名城市 102、城镇 1,176、村庄 7,117、小聚落 16,799 个标签点均在已建分区内。逐条核对适用道路的节点和建筑平面包围框中心，共 5,555,184 个样本，其中 43 个在地物排除区内，其余均有分区。标签按公开数据的类型计数，不对应行政单位普查。

这个检查回答的是地景分区的覆盖。建筑轮廓仍受录入范围、地表水、场地坡度和机场净空等限制。村镇标签旁可能缺楼，山地不会按城市密度补建。相邻分区间的立交、铁路净空和桥隧分层还要另查。地图边缘的邻省陆地只提供遥感和高程底图，不作本批民用地物覆盖承诺。

近景使用 `streets.grid`，将分区的 4 米道路、绿地掩膜重采样为 1,138 个 1/8 度页。像素间距约 12 至 14 米，每次按观察位置读入 3 × 3 页，跨街区不必重读整度高程。水体用同一份 WT02 数据。原有 32 页城镇细图和福州中心高分辨率图继续叠加。此处的绿地是地表着色，后续仍需校核树种及植被分布。

### 可复现的核对

按上节准备全岛地景和两份校验通过的源数据。重建外圈还需原福州烘焙保留的 `local/bake/metro/boundary.geojson`。街道重采样另用 Pillow。运行以下命令时，先核对候选清单再执行安装。

```sh
python -B tools/strait_municipal.py --partition --bake
python -B tools/strait_municipal.py --install local/bake/strait-ready/strait.json
python -B tools/strait_streets.py
python -B tools/night_atlas.py
python -B tools/strait_coverage.py
python -B tools/verify_strait.py --sources
```

独立数据目录逐文件和全部网格解压复查通过。C++ 检查 607 个含轮廓建筑的分区、656 个含补建楼的分区、579 个含桥墩的分区和 661 个含桥面的分区。原生无窗口测试在标准和紧凑档连续切换台北、高雄、台中、澎湖、厦门、漳州、泉州、三明、龙岩、南平、福州，再回到台北。检查了 31,993 个道路页、9,853 个墙面页、51,443 组实例索引及道路和灯光页切换。

## 海拔采样点之间的岛礁

从两份公开地物提取中读取闭合海岸轮廓，多段海岸只在真实端点相接时闭合。按游戏使用的高程网格和双线性插值复查。原来轮廓内没有采样点的岛屿，有一部分在插值后仍高于海平面。这些地物沿用原地形，不重复加高。

余下 1,464 个闭合小轮廓补充独立地表。269 个有原始 1 角秒 Skadi 正高程样点，按距离插值并在岸边收至海面。其余 1,195 个以距岸距离估算低矮露岩，最高 6 米。轮廓来自 OSM，估高不反映实测海拔和潮汐。没有闭合轮廓或只有地名标记的礁石不凭空增加陆地。记录的投影面积不作海岛统计。

可用 `python -B tools/strait_islets.py --extract` 重建。SI01 保存 138 组共 110,160 个三角面。飞行核心根据查询位置选择相邻面片，在三角形内插值地表高度。地面和水面接触都读取这项高度。图像按区域接近时加载同一组面片，沿用远景桥面的经线收敛校正。C++ 检查每个三角形中心的高度，另对照七星岩的干地与旁边水面。无窗口客户端在北纬 22° 以南和福建近海分别复核 72 和 48 个面片，投影偏差峰值约 2.2 厘米。

## 住宅与院落

城市中的组团住宅与估算街坊分开处理。先用公开地图的楼体轮廓、车站、道路和地标占地保留净空。补建部分再按局部、相邻街区和整个城镇的建成区比例估算层数，降低孤立山谷中不合比例的高楼。闽东的连排灰瓦、闽南的红瓦与浅色墙砖、海岛的混合平顶都是区域外观估计。对照资料包括[嵩口老街](https://news.fznews.com.cn/yongtai/20230822/5J3C4064bx.shtml)、[永泰县城](https://www.yongtai.gov.cn/xjwz/zwgk/gzdt/bdyw/202301/t20230129_4528234.htm)和[南安洪梅](https://zrzyt.fujian.gov.cn/ztzl/sxzygwzxsqzx/202410/t20241011_6541565.htm)。这些照片仅供风貌复核。

从同一宗地沿街添加相邻住宅，前后可留巷道和附房。逐栋检查四角高差、机场、道路、公园、水域、铁路、地标和其他楼体。BL01 原始楼号保持不变。BH01 用一个字节记录补建楼的限高和四个邻接位置，未修改的楼位保持为零。接触与实例显示共用 `include/aircombat/housing.hpp`。坡屋面保留屋脊顶高，物理包围盒按屋脊最高点估计，檐口上方仍可能提前接触。地表覆盖和地形精度有限，群落间距、层数和屋面颜色需要继续逐地实拍复核，不能当作逐户调查。

桥梁、铁路和地标的索引更新后，运行 `python -B tools/housing.py`，用 `--check` 对照完整归档。地景回归会从各区实际估算楼层和邻居屋面取样，核查接触高度与楼号。按 `native/tests/landscape_views.gd` 相同天气与机位比较永泰、闽侯、福清、长乐、晋江、平潭、彰化和嵩口。
