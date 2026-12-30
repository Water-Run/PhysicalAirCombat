# 从航站楼到海峡两岸

手册中的机场主图来自模拟器，旁边的卫星图显示同一地点在 2021 年的样子。先沿跑道找航站楼，再对照河道、岛岸和城区。卫星图北向上，模型图采用斜视机位。旧场址、在建场地和已经改扩建的机场要分开看。

| 三明沙县 | 厦门翔安 |
| --- | --- |
| ![三明机场机坪与航站楼](../data/airfield-guide/ZSSM-model.jpg) | ![翔安航站楼、指廊和站前车道](../data/airfield-guide/XMAA-model.jpg) |
| ![三明场址 2021 年合成](../data/airfield-guide/ZSSM-satellite.jpg) | ![大嶝岛建设期 2021 年合成](../data/airfield-guide/XMAA-satellite.jpg) |

卫星图取自 [ESA WorldCover 年度合成](https://esa-worldcover.org/en/data-access)，含经处理的 2021 年 Copernicus Sentinel 数据，[署名和许可](../data/airfield-guide/NOTICE.md)。城市、道路和航站区地理资料包括 © [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)。图中可见的场坪、建筑高度、风格、车辆和灯光存在估算，不供导航。

## 跨区飞行

在地图上选深圳、香港、台北、南昌或福州上空。把视角从城市天际线移向沿江低空，可看到地标分层、屋面退台、庭院和沿街立面。图中建筑取自模拟器。依据公开建筑轮廓和高度记录，缺失的层高、内饰和建筑细节按对应类型估算。

| 深圳福田 | 台北信义 |
| --- | --- |
| ![平安金融中心和塔冠](media/dec30/district-pingan.webp) | ![台北 101 及附近街区](media/dec30/district-taipei101.webp) |
| **香港日间** | **维港入夜** |
| ![香港岛建筑群](media/dec30/district-hongkong.webp) | ![维多利亚港夜景](media/dec30/district-hk-evening.webp) |
| **南昌沿江** | **深圳中轴** |
| ![滕王阁与赣江](media/dec30/district-nanchang.webp) | ![福田片区](media/dec30/district-futian.webp) |
| **石厝教堂外部** | **室内陈设估算** |
| ![福州石厝教堂](media/dec30/district-stone-new.webp) | ![模拟屋架与彩窗](media/dec30/district-stone-nave.webp) |

九个场景分两档记录[道路与楼宇加载数据](scenery30-stream.csv)。全画质下各处首次加载的第 95 百分位帧耗时中位数从 12.82 降至 7.98 毫秒，精简画质从 7.88 降至 6.40 毫秒。分帧上传让单帧更平稳，全画质最慢场景等到全部就绪需要 282 帧，调整前为 235 帧。这里统计场景提交工作，实际飞行还包含物理、音频和渲染。

## 查一座机场

在手册中搜机场名、别名、场景编号或代码。目录把同一机场的各条跑道收在一起。点跑道行能切换，点主图或卫星图可放大，点右上方「查看航图」可对照跑道方向和周边地形。查阅不修改飞行计划。资料目录包括只有公开摘要的场址，未配置场景的记录没有起飞入口。

![泉州晋江，场景长度与资料长度相差一米，表内分列](media/dec30/guide-ZSQZ-03.webp)

| 厦门翔安，转场前预览 | 深圳宝安，多条场景跑道 |
| --- | --- |
| ![翔安](media/dec30/guide-XMAA-07.webp) | ![深圳宝安](media/dec30/guide-ZGSZ-15.webp) |

像启德这样的历史记录也可以按旧名和外文名搜索。香港启德民航站与同地的历史飞行场在资料名录中分列，两条都不会加入起飞列表。

![启德检索、别名、状态及原始出处](media/dec30/airport-history.webp)

## 机坪近景

香港、深圳的手册保留完整航站楼为主图和带年份的卫星图为副图。在跑道表下面可以点开机坪近景，观察空桥、机体左前门、地勤车辆和停机标线。场坪飞机为静态示意模型。

| 香港赤鱲角 | 深圳宝安 |
| --- | --- |
| ![左前门与登机桥](media/dec30/field-VHHH-07C-apron.webp) | ![宝安机场机坪](media/dec30/field-ZGSZ-15-apron.webp) |

建设、启用和改扩建分别登记，资料出处随场址存入 [places.json](../data/airfield-guide/places.json)。例如香港的[核心计划](https://www.hongkongairport.com/en/about-us/?section=future)与[场地工程](https://www.legco.gov.hk/yr11-12/english/brief/siclk12_20111024-e.pdf#page=42)属于不同时间节点。原设计等级、改造目标与已核准标准也分开标注。查不到可靠资料的栏位保留缺项。

## 机场内外

[三明沙县机场](https://www.smsxairport.com/pages_19/)在 2016 年 3 月通航。从自由飞行的机场列表选三明沙县，可以从跑道开始，也可以从进近开始。原有的「三明沙县机场上空」仍是空中选点。场景将两处机坪接到航站区，从车道到登机桥分别安排了楼体、遮棚和支柱。沿跑道每 8 米取五处接触样本，检查轮胎下的标高和水面分类。

[厦门翔安机场](https://jtyst.fj.gov.cn/zwgk/jtyw/mtsy/202612/t20261215_7267217.htm)与高崎分列。公告中的投用时间为 2027 年 1 月 21 日，游戏提供建成规模的提前预览。XMAA 是模拟器内部代号。北一和南一分别长 3,800 米、3,600 米。主楼三重檐和四向指廊参考[航站楼工程介绍](https://www.investxiamen.org.cn/detail/8832.html)，体量和结构做了简化。

![泉州晋江机场的起伏檐口和客运机坪](../data/airfield-guide/ZSQZ-model.jpg)

泉州晋江保留旧存档的 ZSQZ 标识。公开资料中跑道长 2,600 米，旧场景记录为 2,601 米。图鉴把这两项分开，并保留[场站资料](../data/airfield-guide/places.json)的出处。机场的开工、航站楼启用和民航开航可能分属不同年份。缺少依据的字段留空。

## 资料分级与复核

- 最初 15 个跑道索引保持不变，首批扩展后共有 39 个场址、44 条跑道。原 115° 至 125° 图幅内，既有 [OurAirports 公共数据](https://ourairports.com/data/)快照共有 178 条记录，包括直升机场、停用场址和其他设施。30 条标有定期服务的固定翼机场记录均能对应场景。该字段不能判定现时航班状态。
- 客运区优先使用有公开轮廓的楼体。没有独立轮廓的站房依据公开场坪估算。义序保留历史训练布局，军民合用机场只表现民用客运和游戏设施。福清等缺少公开民航起降依据的地点仍可用地图空中选点。没有把专用场地、已关闭旧址和直升机坪当作可起降的民用跑道。
- 在翔安，旧海面资料早于填筑工程。初测发现两条跑道标高一致，夹在中间的部分场坪却落在海面。修正了矩形内部的距离计算后，两跑道平行重叠段内的横向抽样最低为场景标高 7 米，跑道外保留海湾。候机楼、机坪和跑道都读取同一份修正地形。
- 进近灯架按地面重新取样。跨街道时留出间隔，遇水面或过陡边坡时停止。没有可靠海上支架资料的地点不向海上延展灯列。灯架、护栏和地面标线没有逐件碰撞面。城市地标接触以简化的外形包络计算，门窗及室内陈设不会单独阻挡飞机。

## 可重复检查

在独立的 Godot 配置中运行以下检查。卫星合成需要对应的公开影像缓存或网络连接，飞行时不访问该服务。

```text
python -B tools/airfield_lights.py --check
python -B tests/test_airfield_scenery.py
python -B tests/test_final_start.py build-sim/libaircombat_host.dll
ctest --test-dir build-sim -R "terrain_atlas|landmark_contacts" --output-on-failure
godot --headless --path native -s res://tests/approach_racks.gd
godot --path native -s res://tests/scenery_review.gd -- 2 gallery ZSSM ZSQZ XMAA
```

首轮 44 条跑道的游戏标高误差为 0 米，整度接缝采样最大差约 0.000014 米。88 个定距进近和 108 个跑道相对起始状态通过。88 端灯光配置包含 942 组支架和 3,722 枚灯具。场地接触回归覆盖 1,009 个模型组与 10,545 个局部包络样本。

这些结果验证了起始条件、数据一致性和部分几何。离岛短跑道可能不足以让某些重型飞机起降。完整起飞滑跑、逐型着陆距离和所有建筑内部尚未逐场验收。

## 机场外缘与夜间可见度

[两端余量表](scenery30-margins.csv)分别列出 55 条跑道、110 个方向的航图距离和地形余量。航图内最靠近图框的方向是衢州 06，约 5.09 公里。底层地形在西、北两侧继续延伸，按跑道方向量至地形边缘，最短的是南昌昌北 03，约 75.72 公里。外圈只为飞行过渡留出空间，不具备图内同等的建筑密度。自由选点仍要通过图框和前方航迹检查。

![模拟器中的台北市夜景](media/dec30/district-taipei-dusk.webp)

桥梁和道路灯光跟随云层遮蔽。[同机位对照](scenery30-lights.json)分别留有晴空和浓云条件。清理 399 处有地下或零地上楼层标记的地铁建筑轮廓后，地标和远近地景继续使用同一套地面接触数据。屋面设备和楼体在远近切换时一起移动。

## 河心岛和水岸建筑

原海峡小岛面保留，图内另复核 14 处河心岛和 3 处临水建筑基座。深圳市民中心、温州江心屿、高雄展览馆的原海陆遮罩与负高程会造成局部矛盾。基座修订只用于模拟地表和接触连续性，边缘标高为保守估计。复建入口为 [strait_islets.py](../tools/strait_islets.py) 和 [river_islets.py](../tools/river_islets.py)。
