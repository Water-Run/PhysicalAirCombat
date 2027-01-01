# 高加索地景与路网

开发提交 `044d7155`、`f2271d0b`，共用工具 `0fc0a204`。对应 U1278、U1279，延续 U365、U1014。可在开发环境的 **组件 → 地图 → 高加索** 中打开。滚轮缩放，拖动平移，单击地标进入街区，双击图内其他地点查看区域地形。三维视图支持拖动环视、滚轮变焦和返回原航图。

![组件页的高加索全图](media/caucasus/overview.png)

*图 1　组件页中的高加索全图。*

## 范围

采用 [pydcs 的公开外框](https://github.com/pydcs/dcs/blob/c6e16c862faf8063daff190a2495f3d3f60ad11e/dcs/terrain/caucasus/caucasus.py#L26-L32)，按[坐标轴顺序](https://github.com/pydcs/dcs/blob/c6e16c862faf8063daff190a2495f3d3f60ad11e/dcs/mapping.py#L199-L215)和[横轴墨卡托参数](https://github.com/pydcs/dcs/blob/c6e16c862faf8063daff190a2495f3d3f60ad11e/dcs/terrain/caucasus/projection.py)换算。东西 −560 至 +1,130 公里，南北 −600 至 +380 公里。**1,690 × 980 公里**是投影平面尺寸。四角是换算值，未拿到当前游戏版本的官方四至。[官方产品介绍](https://www.digitalcombatsimulator.com/en/products/terrains/caucasus_terrain/)给出了主要场景和尺寸下限。

| 图角 | 经度 E | 纬度 N |
| --- | ---: | ---: |
| 西北 | 26.77874 | 48.38766 |
| 东北 | 49.30979 | 47.38222 |
| 西南 | 27.63733 | 39.60893 |
| 东南 | 47.14231 | 38.86511 |

按后续更正，西侧也按同一标准生成。乌克兰按框内范围取材，保留敖德萨、第聂伯罗、克里米亚及亚速海。初稿曾取乌克兰全境和里海西岸，落在投影框外的基辅、利沃夫、哈尔科夫、布加勒斯特与巴库均已移出。具体地点、尺寸、方位角和出处见[地标表](../data/development/caucasus/sites.json)。

## 组件地图资料

U1284 覆盖高加索、台湾海峡和另行安装的地图。组件页与启动器地景详情共用面积、气候和地形资料。切换地图不改变任务天气。航图内的水域计入覆盖面积，图外用于取样的余量不计入。

| 地图 | 含水域面积 | 计算方法 |
| --- | ---: | --- |
| [台湾海峡](media/caucasus/strait.png) | 约 100.56 万 km² | 按公开航图东经 113.75° 至 125°、北纬 21° 至 29° 的范围，在 WGS 84 椭球上积分。 |
| [高加索](media/caucasus/overview.png) | 约 164.20 万 km² | 沿投影框四边每 5 公里取一点，反投影后计算椭球多边形面积。右侧与台湾海峡一样，显示实际图界的经纬度范围。 |

U1287、U1288 沿用台湾海峡的布局，统一机场、跑道、地景分区、列表和巡游入口。地图和机型显示各自的组件版本。普通组件取自当前装入的清单，高加索首次单独登记为 `2027.01.01.0`。详见[机型行](media/caucasus/aircraft.png)。

面积取整前按单位制换算，数字每三位用英文逗号分组。英制采用平方英里，每英里等于 1.609344 公里。跟随机型时沿用信息条的机型单位选择，独立查看地图而未选机型时默认公制。切换单位不会改动地景和飞行坐标。

| 地图 | 公制 | 英制 |
| --- | ---: | ---: |
| 台湾海峡 | 1,005,617 km² | 388,271 mi² |
| 高加索 | 1,642,009 km² | [633,983 mi²](media/caucasus/imperial.png) |

气候为区域概况。台湾海峡依据[福建省农业农村厅](https://nynct.fujian.gov.cn/zjnyt/fjny/)和[台湾气象部门的季风与台风说明](https://pweb.cwa.gov.tw/PopularScience/wt/wt_4.html)。黑海与高加索参照[黑海气候资料](https://www.encyclopediaofukraine.com/pages/B/L/BlackSea.htm)和[格鲁吉亚各地气候](https://georgia.travel/weather-and-climate/weather-and-seasons)。

另装地图可在图幅描述中提供 `geography.climate` 和 `geography.terrain`，支持字符串或按语言代码索引的文字。没有地区资料时显示“暂无资料”。自定义边界可以提供 `area_km2`，常规经纬图幅自动计算。见[启动器实拍](media/caucasus/launcher.png)。

## 首轮结果与边界

| 图层 | 实际内容 | 限制 |
| --- | --- | --- |
| 地形与水面 | 3,381 × 1,961 点，图上间隔 500 米。航图与区域三维共用投影、岸线和高程。用连通水域区分黑海与里海。 | 地貌分层设色。对低于本区最低海面 12 米以上的 327 个异常采样使用邻域中位数修补。局部高程、岸坡和河宽仍有概化。 |
| 基础路网 | 56 个 2° 分片内有 459 页，951,160 段，按中心线累计约 30.15 万公里。区域层有 310 个较大聚落的候选标注。 | 双幅道路和匝道分别计量。无渡轮、跑道、铁路。概化数据以高速、主干和次干为主，等级不明的保留 0。不能据此推断通行、路面承载、桥涵净空或全网可导航。 |
| 地标街区 | 按投影中线划分，西侧 12 处、东侧 9 处。每处约 3.1 公里见方，另取街道和建筑。共 22,955 个周边楼体，街道约 2,761 公里。 | 街区与区域路网重叠，里程不相加。15,051 个楼体缺少可用高度，按底面积估为 7 或 13 米。地标为初步外形拟合，未逐栋实测。 |
| 机场资料 | 图内 60 处机场、78 条有两端坐标的跑道，列出中文简称和 ICAO 代码。单击定位，选择「巡游地图」查看[场址上空](media/caucasus/airport.png)。地标列表从「三维地标」进入。 | 选取有 ICAO、IATA 代码的机场记录，过滤明确标注为停用或军用的名称和关闭的跑道。两端都须在图内，长度取 500 至 6,500 米。只绘制资料线，不能起降。 |
| 入口与隔离 | 独立航图、独立三维世界与相机，不切换飞行场景。区域视图以点击位置附近 80 公里见方地形为窗口。 | 局部街区单独载入，尚未做连续飞越。机场实体、导航、可碰撞地面和任务飞行待后续接入。试玩数据打包排除开发目录。 |

| 西侧 · 敖德萨歌剧院 | 东侧 · 第比利斯圣三一主教座堂 |
| --- | --- |
| ![歌剧院](media/caucasus/odesa.png)<br>*图 2　西侧的敖德萨歌剧院。* | ![主教座堂](media/caucasus/tbilisi.png)<br>*图 3　东侧的第比利斯圣三一主教座堂。* |
| [克里米亚 · 燕子堡](media/caucasus/yalta.png) | [第比利斯周边分级路网](media/caucasus/roads.png) |

原始资料点有时只落在街区内。敖德萨与格罗兹尼按主体轮廓分别修正约 37 米和 54 米。燕子堡在抽稀后的岸线附近缺少完整轮廓，初拟底面约 7.4% 越过水陆边界。按岸线向西约 12 米、向北约 4 米拟合。复核 21 处地标的旋转包围矩形，街区水域栅格中均无底面入水。悬崖、实物基座和承力未验证。

## 数据与复建

[图幅定义](../data/development/caucasus/map.json)中的 `bounds_deg` 供现有 `plan_terrain` 做整度取样，最终范围由 `frame_m` 限定。投影只在离线处理。运行时读坐标查找表，航图与三维共用米制坐标。项目原有道路等级和断面计算已从城市加载依赖中拆出，由两张地图共用。街区路宽取共用断面的拟合值。沿用 `tools/shards.py` 和 `native/shards.gd`，新增折线批次描述。一个视图最多打开 4 个分片，保留最近读入的 64 页。

开发包已含离线数据。查看无需重新取材。使用 Godot 4.8 按[构建说明](build.md)导入原生项目后，也可不启动飞机场景，直接执行以下命令。

```sh
godot --path native -s res://survey/preview.gd -- caucasus
```

仅当更新资料或重建地景时才运行下列命令。使用 Python 3.12，首次下载约 58 MB 的分块资料及约 17 MB 的机场原始目录。分块资料按[清单](../data/development/caucasus/sources.sha256)核验。上游如更换源文件，核实后用 `--update` 更新快照。资料版本与许可见[数据说明](../data/development/caucasus/NOTICE.md)。

```sh
python -m pip install -r tools/caucasus/requirements.txt
python tools/caucasus/sources.py
python tools/caucasus/region.py
python tools/caucasus/districts.py
python tools/caucasus/airports.py
```

## 复验

```sh
python tests/test_caucasus.py
python tools/shards.py check --city data/development/caucasus/region
python tests/test_plan_terrain.py
python tests/test_road_tiers.py
godot --path native --headless -s res://tests/survey.gd -- caucasus
godot --path native -s res://tests/survey.gd -- caucasus
godot --path native -- --qa --offline --component-maps-qa
godot --path native --headless -s res://tests/landmark_stream.gd
```

- 数据读回验证四角、四边路网、跨页端点、黑海开阔水面、街区地基与模型。4,479 个端点在两个或更多道路页中同坐标出现。此项不能证明每条路都连通。
- Windows 无头与 macOS Metal 原生视图加载所有道路页及 21 处街区。原生界面使用 F‑20、F‑15C 两型测试资源，核对海峡机场选点、切到高加索、回到海峡、进入和退出巡游，飞行计划不变。另查海峡 1,909 处地标的近远层切换，57,457 次载入无错误。
- 截图为开发环境实拍。未做 Windows 独显帧时或正式导出包验收。组件资料另核对九种界面语言、跨日期变更线样例、自定义气候文字和资料缺失回退。
