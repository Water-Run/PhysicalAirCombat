# 海峡两岸、香港与河源

从河源市区沿东江向南飞，能看到沿江街区、桥面与山地之间的过渡。现在的航图覆盖东经 112° 至 125°、北纬 21° 至 29°，向西加入了广州、珠海、澳门和湘江谷地。广东、江西、湖南、浙江等省份只取图幅内的区域。飞到省界时，道路、铁路和聚落继续沿同一组地理坐标加载。

![河源城区与东江，下午侧光](media/scenery30/heyuan-light.jpg)

*图 1　东江边的河源市区。午后斜光使楼顶与沿街立面容易分辨。*

| 同一位置的阵雨 | 龟峰塔和河源市博物馆 |
| --- | --- |
| ![河源同一机位在降雨时的能见度变化](media/scenery30/heyuan-rain.jpg)<br>*图 2　同一机位改成阵雨，远山的轮廓先被雨幕遮住。* | ![河源塔院和博物馆的市区位置](media/scenery30/guifeng.jpg)<br>*图 3　龟峰塔和市博物馆在东江沿岸的相对位置。* |

[逐区核查表](scenery30-sectors.csv)列出 1,963 个分区的原始提取源、经纬度、覆盖尺寸、房屋、屋顶组团、墙面、道路和桥跨。[公开地图数据与归属](../data/city/NOTICE.txt)包含十一份截至 2026 年 12 月 25 日 21 时 21 分 35 秒（UTC）的 OpenStreetMap 提取文件，校验值见 [source.sha256](../data/city/source.sha256)。© [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)，地理数据库采用 [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/)。

[补充地名](../data/city/place-supplement.json)按四级比例尺补入 1,433 处岛、礁、群岛和本地行政地名。岛名优先采用同名陆地轮廓，县名优先采用公开标注点。金门本岛与烈屿的显示位置依据地形另选，名称参考[烈屿乡公所](https://lieyu.kinmen.gov.tw/cp.aspx?Create=1&n=286CA93BF7AB1C6F)。地名锚点用于文字避让，不代表法定行政边界。

## 沿路看城市

| 深圳福田 | 维多利亚港 |
| --- | --- |
| ![福田高楼、平安金融中心和周边道路](media/scenery30/pingan.jpg)<br>*图 4　从福田中轴辨认平安金融中心的竖肋与塔冠。* | ![傍晚从九龙望香港岛](media/scenery30/hk-evening.jpg)<br>*图 5　从九龙望向傍晚的香港岛，远处是山脊。* |
| ![市民中心的长翼屋面和中央广场](media/scenery30/futian.jpg)<br>*图 6　深圳市民中心，起伏的长屋顶跨过中央广场。* | ![中银大厦的三角棱面和外框架](media/scenery30/hk-key.jpg)<br>*图 7　中银大厦上部逐段收窄，白色框架标出斜面。* |
| ![夜间的六座灯光塔](media/scenery30/futian-dusk.jpg)<br>*图 8　深圳市民中心前的六座灯光塔，入夜后发光。* | ![九龙半岛和维港两侧](media/scenery30/kowloon.jpg)<br>*图 9　从港岛方向辨认九龙半岛的岸线。* |

深圳平安金融中心的外侧竖肋从主体连续收至塔冠，市民中心的长屋顶横跨两翼。[平安金融中心建筑介绍](https://www.kpf.com/news/kpf-completes-landmark-office-tower-in-shenzhen)和[深圳市地名资料](https://pnr.sz.gov.cn/attachment/1/1285/1285348/10537364.pdf#page=198)用于核对体量和位置。维港两岸可见[国际金融中心与环球贸易广场](https://www.shkp.com/Content/Uploads/SHKPQuarterly/2020q3/sc/ebook/9/)。[中银大厦](https://www.bochk.com/tc/aboutus/corpprofile/boctower.html)的折面和顶杆分开建模。

深圳市民中心前方的六座玻璃构筑物是灯光塔。[深圳市地名志](https://pnr.sz.gov.cn/attachment/1/1285/1285348/10537364.pdf#page=199)记载广场东西两侧各有三座，高 25 米。地图原标注为 20 米。保留原位置和原始标注，按志书记载的高度制作玻璃发光面、金属框架与接触体。市民中心中央门廊下方的高程网格存在孤立低点。两翼共用场地边缘采样的中位高程，墙基和柱脚下延至较低地面。广场两侧的步道围成环路。市民中心背后的莲花山公园在高程网格上按公园边界补植，树冠密度、分布和树形均为模拟估计。

| 福田会展中心 | 莲花山公园 |
| --- | --- |
| ![主展馆的连续屋盖、南北展厅与入口](media/scenery30/futian-expo.jpg)<br>*图 10　福田会展中心的拱顶展厅与高架连廊。* | ![湖边和坡地植被](media/scenery30/lianhua.jpg)<br>*图 11　莲花山一带的草地、树冠和城市边缘。* |

[深圳会展中心](https://www.szcec.com/szcec/cn-brief/about/)的一层九个展厅呈 U 形。普通楼体提取原先跳过了这处超过 14 万平方米的外轮廓。新的展馆保留地图所列的 35 米主体记录，中央屋面最高点按场馆介绍和 [60 米屋顶分部](https://www.openstreetmap.org/way/780197214)制作。两个北侧入口的装卸门分别接到原有道路末端。门前只移除估算住宅，保留道路与水面。

| 台北信义区 | 高雄港 |
| --- | --- |
| ![101 大楼层叠的八组塔身](media/scenery30/taipei101.jpg)<br>*图 12　台北 101 八组退台与下方裙楼的衔接。* | ![85 大楼的下部双翼和中央开口](media/scenery30/kaohsiung.jpg)<br>*图 13　高雄 85 大楼下部两翼在中段汇合。* |
| ![大巨蛋穹顶及周边街区](media/scenery30/dome.jpg)<br>*图 14　大巨蛋的穹顶在密集街区中形成清晰轮廓。* | ![高雄展览馆和港区朝向](media/scenery30/kaohsiung-pier.jpg)<br>*图 15　高雄展览馆靠港一侧与临水道路。* |

[台北 101](https://www.taipei-101.com.tw/tw/concept/structure)的裙楼和上部塔身采用不同的平面方向。近处能看到塔身退台，远处保留主要轮廓。附近的[台北大巨蛋](https://www.farglorydome.com.tw/park-detail/Introduction__1/)使用独立的屋盖分段。[高雄 85 大楼](https://south.taiwan.net.tw/pwa/zh-tw/attraction/1066/)下方的缺口在碰撞几何中同样保留。台南的[赤崁楼](https://www.twtainan.net/zh-tw/attractions/detail/802/)区分文昌阁和海神庙两处主体。

南昌的[滕王阁](https://www.eco.gov.cn/news_info/40348.html)、[红谷滩双塔](https://hgt.nc.gov.cn/hgtqrmzf/hgtfm/202604/e790f46d8a8341b58b45cd0441473bcb.shtml)、温州的[世贸中心](https://news.66wz.com/system/2021/01/05/105337064.shtml)和河源的[龟峰塔](https://www.heyuan.gov.cn/bmjy/hysdfzbgs/tzgg/content/post_630658.html)均保留位置与高度来源。[建筑清单](../tools/public_architecture.json)中的 `height_source` 区分公开介绍、地图标签和估计。灯光、门窗分格、台阶、塔刹和室内布置均含创作性简化。

| 南昌赣江东岸 | 温州城区 |
| --- | --- |
| ![滕王阁沿江的檐口和基座](media/scenery30/nanchang-near.jpg)<br>*图 16　滕王阁的多重檐口与赣江边的基座。* | ![温州世贸中心与周边街区](media/scenery30/wz-centre.jpg)<br>*图 17　温州世贸中心的椭圆形楼体与周边街道。* |

### 街道、住宅和室内

地图包含 1,395,742 个有地图轮廓的楼体和 7,424,515 个按聚落估算的楼体，均为替换前统计。有轮廓的楼体仍可能缺少层数资料。16,971 个住宅组团分布在 475 个分区，原始估算和组团重排的数量分列在 `retired_infill`、`estate_roofs`。39 个分区没有楼体，35 个分区没有独立道路页。逐区检查覆盖 13,741 个文件。建筑的内部细节按用途模拟。

分区按实际读取的地图提取文件分组。一个分区若合并相邻地区的数据，只在最后一行统计一次。广东提取包括香港，湖南和九州只覆盖图幅内的小部分。表格反映地图原料和页面归属，不能据此推算行政区内的真实建筑总量。

| 提取文件 | 分区 | 有轮廓的楼体 | 估算楼体 | 道路页 |
| --- | ---: | ---: | ---: | ---: |
| 广东 | 378 | 509,941 | 3,171,101 | 30,004 |
| 福建 | 371 | 47,772 | 802,034 | 18,408 |
| 江西 | 331 | 60,037 | 924,619 | 20,780 |
| 台湾 | 248 | 573,950 | 496,319 | 8,608 |
| 湖南 | 197 | 98,898 | 582,984 | 13,920 |
| 浙江 | 142 | 42,393 | 671,491 | 8,042 |
| 九州 | 16 | 27,134 | 647 | 225 |
| 多份合并 | 280 | 35,617 | 775,320 | 16,324 |

- `mapped_window_sites` 和 `infill_window_candidates` 分别记录可使用窗内视差的楼体和估算候选，按区域排除标记筛选。靠近有窗的立面时，根据观察方向求出室内侧墙、地板与后壁的位置，绘制窗帘、桌面和照明。估算窗景没有逐户可进入的空间。
- 普通住宅、办公楼和公共场所使用不同的每日点灯曲线。光照同时受当地太阳高度影响。视距增加后，近景逐窗灯光逐渐过渡到城市光密度，坡地、林地与海边的光晕单独衰减。
- [旧仓山烟台山](https://glq.fuzhou.gov.cn/zwgk/gzdt/rcyw/202610/t20261008_5378705.htm)的石厝教堂、周围旧楼与[泛船浦天主教堂](https://zx.fuzhou.gov.cn/zz/gzwh/wszlhxxxcwyh/fzws/201505/P020171013361263014904.pdf#page=45)用于近距离核对。几何室内保留了中间过道，侧墙、屋架、长椅、窗格与门扇可从不同视角查看。室内为模拟器自制示意，不能据此推断建筑内部实况或开放条件。

| 坡地庭院 | 估算的室内陈设 |
| --- | --- |
| ![石厝教堂外墙的灰石砌缝与庭院](media/scenery30/stone-new.jpg)<br>*图 18　从院内看石厝教堂的山墙、门窗和石砌立面。* | ![侧窗、座椅和木屋架在黄昏的室内效果](media/scenery30/stone-vespers.jpg)<br>*图 19　黄昏的室内光线透过侧窗。屋架和长椅位置按建筑类型估算。* |

| 同一立面，傍晚七点 | 同一立面，凌晨两点半 |
| --- | --- |
| ![办公楼日落后的分层窗光](media/scenery30/tower-pane-evening.jpg)<br>*图 20　日落后，办公楼的不同楼层开始出现窗光。* | ![相同机位深夜剩余的局部照明](media/scenery30/tower-pane-night.jpg)<br>*图 21　保持观察位置，到深夜只剩局部照明。* |

### 工业区的估算厂房

工业用地里的估算楼体原先共用一种灰蓝墙板，背光时成片发蓝，进近时像一片蓝色方块。现在每栋按自身的固定编号分别选取屋顶和墙面颜色，编号存在楼体记录里，与距离、分页和画质无关。低楼也有窗带，长边底层有卷帘门。楼体的位置、大小、高度和碰撞都没有变。

屋顶颜色取自 [Esri World Imagery](https://www.arcgis.com/home/item.html?id=10df2279f9684e4a9f6a7f08febac2a9) 2026 年 12 月 31 日所见的 17 级影像。在长乐、昌北和厦门各选两处 1.3 千米见方的厂区，逐个屋顶取一点，共 198 个，再按固定的色相和明度界限归类。影像只作统计，不进入仓库。

| 屋顶 | 长乐 75 个 | 昌北 69 个 | 厦门 54 个 | 合计 | 游戏内份额 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 灰和浅灰蓝 | 32% | 22% | 61% | 36% | 36% |
| 白和米白 | 25% | 16% | 26% | 22% | 22% |
| 蓝 | 11% | 36% | 2% | 17% | 17% |
| 深灰或光伏板 | 20% | 14% | 6% | 14% | 14% |
| 红、锈色和土黄 | 12% | 12% | 6% | 10% | 11% |

表中按屋顶个数计，没有按面积加权。厦门不少屋顶是很淡的蓝，按界限归在灰色里。三地差别明显，游戏目前全图共用合计份额。影像经过调色，屋顶反照率由画面颜色压低后拟合，没有实测。

墙面依据较少。长乐漳港两家纺织厂的[拍卖实拍](https://m.163.com/dy/article/IAVHLD7L0538RZKQ.html)都是灰白或米白外墙、分格深色窗，二层下沿有浅色腰线。[海沧航拍](https://commons.wikimedia.org/wiki/File:Xiamen_Aerial-1.jpg)里的厂房也以白、灰、米色为主。没有找到能确认地点的昌北近景。因此墙面取灰白 46%、米白 24%、浅灰 20%、浅灰蓝 10%，这组比例是按上述照片估计的，不是统计。

窗带、卷帘门和板缝按像素覆盖面积计算，远到画不出时收敛为平均色。[复拍脚本](../native/tests/works_views.gd)在长乐 21 号和 03 号进近、昌北、厦门、内陆工业区和街面机位出图，并记录 GPU 时间和掠过时的闪动。在 1536 × 864、TAA 下以 80 米每秒掠过，约 2 千米外的闪动像素改后为 0.006% 至 0.065%，改前为 0.005% 至 0.100%。近处为 0.2% 至 1.8%，改前为 0.1% 至 1.8%，多出的是真实窗格掠过像素，与住宅区相当。五个机位的 GPU 中位时间相差 −0.6 至 +0.2 毫秒，在测量波动之内。测量时同机还有其他渲染任务，绝对值不可引用。夜间、雾天和 Windows 显卡没有复测。

`works_finish.gd` 核对同一栋楼在不同分页和画质下编号不变，`roof_coupling.gd` 核对样式编码。

尚未处理的几点：

- 40.2 万栋估算厂房里有七成多占地不足 400 平方米，比真实厂房小得多。改大需要重新生成补建楼和碰撞数据。
- 有实测轮廓的大型厂房多数仍用住宅立面。福建占地超过 3,000 平方米、高度低于 26 米的实测楼有 4,981 栋，3,379 栋是住宅立面，其中 2,320 栋在 OSM 里只标了 `building=yes`，482 栋落在工业用地内。以后重写分区时只按工业用地修正这 482 栋。
- 背阳面整体偏蓝来自环境光，与墙面颜色无关，住宅也一样。后来改用[地面反射光](terrain.md#陆地上空的环境光)，城区背阳面的蓝红比由 2.4 降到 1.8。

### 台南旧城的窄面住宅

![赤崁楼两处主体和相邻的住宅](media/scenery30/chihkan.jpg)

*图 22　赤崁楼两阁和周边街巷。新估高只应用于有同类样本的窄面住宅。*

[赤崁文化园区](https://www.twtainan.net/zh-tw/attractions/detail/802/)周边原有一些不足 70 平方米的民居轮廓被推算成 25 层。[台南历史街区资料](https://oldisgood.tainan.gov.tw/index.php?i=1&id=9&lang=cht&option=module&task=dfile#page=75)说明了赤崁楼附近的街道尺度。楼层拟合只使用同日 OpenStreetMap 中有明确层数的住宅，未把景观规划当成实际房高。

[样本表](../tools/tainan_homes.json)列出 132 个住宅轮廓，来自 128 个地图对象。取两阁中点外 300 至 1,650 米的标注样本，按 80 米网格每格选一个长宽相近的轮廓。每座参与估算的住宅有九个不同来源的邻近样本。按长宽差加权，修订中点 230 米内的 112 个旧估值。旧值为 11 至 25 层，修订后为 3 至 5 层，仍属估计。保留有高度或层数标签、来源不唯一、不同用途和较宽的楼体。庙后的狭长商铺及路口两座零售建筑仍用旧估高，不能据此判定实景中有同高楼房。

[全图筛查表](scenery30-height-screen.csv)列出本次调整后 234 个分区的 58,720 个未核实候选。筛查条件为外接矩形面积不足 150 平方米、短边不足 9 米、高度至少 35 米且大于短边的 4.5 倍，数值符合旧估高公式。部分有标签的楼房也会命中，不能整表修改。只有台南这批核对过原始标签的目标进入修订。墙面和屋顶共检查 1,663 个顶点，112 栋建筑完成 448 次垂直接触查询。北纬 23° 两侧仅有 63 个夜光采样值变化，道路通道不变。

用 [residential_screen.py](../tools/residential_screen.py) 的 `--city data/city --screen <输出表>` 重新统计。重建这批估值时，以修订前同一版地图为输入，指定 `--extract` 为校验表中的台湾提取文件、`--reference` 为本地中间文件、`--out` 为独立完整地图的城市目录、`--manifest` 为核对表。再从输出地图运行 [night_atlas.py](../tools/night_atlas.py)。照片机位为北纬 22.99743761°、东经 120.20312221°、高程 42 米，视场角 38°，模拟时刻为当地 10.74 小时。

### 体量和接触修正

河源早期画面中，近处一块黑色矩形经投影核对对应华达·广晟城市广场的屋面。飞行高程与河道掩膜都指向干地。原有 WL01 三角化生成的平屋顶在双面渲染时被翻转法线。恢复朝上的表面法线后，同机位同一屋顶采样区域的 8 位亮度中值由 55.45 升至 145.08。

图内筛查了高度超过 35 米，且跨度超过 220 米或外接矩形大于 32,000 平方米的楼体，共有 112 处。其中 24 处有原始高度或层数，88 处由旧生成器估高。保留现有专门建模和有依据的高度，对符合条件的楼体与几处商场共 [90 个轮廓](../tools/public_complexes.json)重建屋面和首层接触面。向西扩图时又按同一标准用 [large_lots.py](../tools/large_lots.py) 补了 84 个，清单现有 174 个。凹角和内院按实际多边形划分，住宅裙楼上的分栋高度仍是估计。公共交通站厅单独检查地下位置和地上层数，防止地下轮廓在广场上生成整层建筑。

早期的估算程序以楼体轮廓推断层数，遗漏了部分地铁站注明的地下位置。深圳市民中心站一个标为零地上层数的站厅因此伸出广场 13.96 米。[站厅清单](../tools/below_grade_stations.json)另列地下位置或零地上层数的公共站厅，400 个候选中有 399 个地上楼体被排除，另 1 个已标定的轨道顶盖保留。实际交通线和站名沿用各自的原始资料。

屋顶设备在远近切换时需要跟随宿主建筑同步下降。过去设备用自己的高度计算消隐，个别视距上会与主楼分离。现在从原生渲染数据读取主楼和地基的总高度，两者使用同一个垂直位移。[过渡测试](../native/tests/roof_coupling.gd)在固定机位扫描 21,816 组参数，并用真实着色器比较两个版本。合成对照场景中的最大可见空隙从 112 像素降至 0。

## 机场和图鉴

[资料索引](../data/airfield-guide/catalog.json)共 140 条，81 条连到游戏场景，另有 59 条仅供查阅或仍待核实。来源包括 [OurAirports](https://ourairports.com/data/) 公共快照，其中图幅内有 406 条记录。索引收入 114 条大、中、小型机场记录与 21 条非直升机类的停用记录，另有 3 条只见于公开地图。尚未写条目的场址列在[待补清单](../tools/airfield_scope.json)。龙潭、新社在名录中归为直升机场，因有跑道场景另行收入。原始的停用、定期服务和起降点类别有时滞，需要逐条核对。例如[屏东航空站](https://www.caa.gov.tw/YearEvents.aspx?%3Blang=1&a=180&p=183)已停止民航运营。[中国民航局公布的汕头外砂转场](https://www.caac.gov.cn/XWZX/MHYW/201112/t20111219_13076.html)与揭阳潮汕分列，香港[启德旧址](https://www.yearbook.gov.hk/1998/ewww/14/1413/middle-middle.htm)与现今的赤鱲角分列。

97 条场景跑道保留前 15 个选择索引以兼容旧存档。50 个客运场景、7 个通用航空场景、1 个转场预览、1 个历史训练场景和 22 个跑道场景由[机场详情](../data/airfield-guide/places.json)标注。军民合用机场仅描绘民用客运区。缺少可靠资料的场址保留名称、地区和核查状态。在手册中查到场址名称并不能据此选择跑道起飞。

### 只有跑道的场景

共 22 处、24 条跑道标为「跑道场景」。跑道的位置、方向和长度取自[开放街图](https://www.openstreetmap.org/copyright)（ODbL 1.0）和 [OurAirports](https://ourairports.com/data/)（公有领域）。有公布长宽时用公布值并在图上跑道居中。新竹、屏东南和龙潭的图上长度比公布值短 11 至 17 米，长度用图上值，宽度用公布值。没有公布值的用图上长度，宽度按 45 米或 30 米估计。卫星图裁自 [ESA WorldCover 2021](https://esa-worldcover.org/en/data-access)（CC BY 4.0），模型图是游戏内截图。沿革参考维基百科条目（CC BY-SA 4.0）自行撰写。

| 机场 | 跑道 | 长 × 宽（米） | 场景标高（米） | 长宽依据 | 地图编号 | 沿革来源 |
| --- | --- | --- | ---: | --- | --- | --- |
| 新竹 RCPO | 05/23 | 3631 × 45 | 7 | 公布 | [92375412](https://www.openstreetmap.org/way/92375412) | [条目](https://zh.wikipedia.org/wiki/%E6%96%B0%E7%AB%B9%E6%A9%9F%E5%A0%B4) |
| 台东志航 RCQS | 04/22 | 3370 × 45 | 24 | 公布 | [29196996](https://www.openstreetmap.org/way/29196996) | [条目](https://zh.wikipedia.org/wiki/%E5%BF%97%E8%88%AA%E5%9F%BA%E5%9C%B0) |
| 冈山 RCAY | 36L/18R、36R/18L | 2444 × 44、2266 × 44 | 10 | 公布 | [31963542](https://www.openstreetmap.org/way/31963542)、[421595406](https://www.openstreetmap.org/way/421595406) | [条目](https://zh.wikipedia.org/wiki/%E7%A9%BA%E8%BB%8D%E5%B2%A1%E5%B1%B1%E5%9F%BA%E5%9C%B0) |
| 屏东南 RCDC | 09/27 | 2369 × 45 | 22 | 公布 | [132951737](https://www.openstreetmap.org/way/132951737) | [条目](https://zh.wikipedia.org/wiki/%E5%B1%8F%E6%9D%B1%E6%A9%9F%E5%A0%B4) |
| 屏东北 RCSQ | 08/26 | 2442 × 45 | 27 | 公布 | [116853122](https://www.openstreetmap.org/way/116853122) | [条目](https://zh.wikipedia.org/wiki/%E5%B1%8F%E6%9D%B1%E6%A9%9F%E5%A0%B4) |
| 龙潭 RCDI | 04/22 | 983 × 30 | 237 | 公布 | [132864665](https://www.openstreetmap.org/way/132864665) | 无 |
| 左营 XTZY | 36L/18R、36R/18L | 1076 × 30、1202 × 30 | 5 | 地图 | [329864460](https://www.openstreetmap.org/way/329864460)、[329864461](https://www.openstreetmap.org/way/329864461) | 无 |
| 新社 RCWK | 17/35 | 794 × 30 | 460 | 地图 | [197935236](https://www.openstreetmap.org/way/197935236) | 无 |
| 归仁 RCXY | 18/36 | 984 × 30 | 20 | 地图 | [119334030](https://www.openstreetmap.org/way/119334030) | 无 |
| 兴宁 ZGXN | 15/33 | 2563 × 45 | 121 | 地图 | [54683705](https://www.openstreetmap.org/way/54683705) | [条目](https://zh.wikipedia.org/wiki/%E5%85%B4%E5%AE%81%E6%9C%BA%E5%9C%BA) |
| 南昌向塘 XJXT | 01/19 | 2503 × 45 | 24 | 地图 | [1466353813](https://www.openstreetmap.org/way/1466353813) | [条目](https://zh.wikipedia.org/wiki/%E5%8D%97%E6%98%8C%E5%90%91%E5%A1%98%E6%A9%9F%E5%A0%B4) |
| 樟树 XJZS | 06/24 | 3672 × 45 | 29 | 地图 | [165618187](https://www.openstreetmap.org/way/165618187) | 无 |
| 大余新城 XJXC | 06/24 | 2208 × 45 | 144 | 地图 | [50115990](https://www.openstreetmap.org/way/50115990) | 无 |
| 惠安 XFHA | 04/22 | 2505 × 45 | 23 | 地图 | [151874313](https://www.openstreetmap.org/way/151874313) | [条目](https://zh.wikipedia.org/wiki/%E6%83%A0%E5%AE%89%E6%9C%BA%E5%9C%BA) |
| 漳州龙溪 XFLX | 09/27 | 3065 × 45 | 13 | 地图 | [51808054](https://www.openstreetmap.org/way/51808054) | 无 |
| 福清龙田 XFLT | 04/22 | 2394 × 45 | 6 | 地图 | [51845175](https://www.openstreetmap.org/way/51845175) | [条目](https://zh.wikipedia.org/wiki/%E7%A6%8F%E6%B8%85%E9%BE%99%E7%94%B0%E6%9C%BA%E5%9C%BA) |
| 香港石岗 VHSK | 11/29 | 1884 × 34 | 13 | 公布 | [160073854](https://www.openstreetmap.org/way/160073854) | [条目](https://zh.wikipedia.org/wiki/%E7%9F%B3%E5%B4%97%E6%A9%9F%E5%A0%B4) |
| 霞浦水门 XFSM | 11/29 | 2602 × 45 | 365 | 地图 | [205204308](https://www.openstreetmap.org/way/205204308) | [条目](https://zh.wikipedia.org/wiki/%E6%B0%B4%E9%97%A8%E6%9C%BA%E5%9C%BA) |
| 漳浦 XFZP | 07/25 | 1617 × 30 | 34 | 地图 | [919099959](https://www.openstreetmap.org/way/919099959) | 无 |
| 广州岑村 XGCC | 14/32 | 1795 × 45 | 13 | 地图 | [49214452](https://www.openstreetmap.org/way/49214452) | 无 |
| 三水范湖 XGFH | 01/19 | 794 × 30 | 5 | 地图 | [356956821](https://www.openstreetmap.org/way/356956821) | 无 |
| 耒阳 XHLY | 04/22 | 2969 × 45 | 92 | 地图 | [50308691](https://www.openstreetmap.org/way/50308691) | 无 |

霞浦水门没有公开标高。随仓高程早于建场，改用建成后的[哥白尼 30 米高程模型](https://registry.opendata.aws/copernicus-dem/)读取：道面由西端约 357 米升到东端约 372 米，平均 365 米，场景按 365 米整平。漳浦名录记 26 米，同一模型测于建场之前，跑道沿线地面 19 至 42 米，平均约 35 米，场景取 34 米。漳浦建成后的标高和宽度没有公开资料，两项都是估计。高程模型只用来读这两处标高，数据没有收进仓库。© DLR e.V. 2010–2014，© Airbus Defence and Space GmbH 2014–2018，由欧盟和欧空局通过哥白尼计划提供。

- 平行滑行道、机坪、小型建筑、灯杆和塔台由 [service_fields.py](../tools/service_fields.py) 按同一种布局生成，用来滑行和停放。它们不对应现场，也没有画真实的滑行道、机库、掩体或驻场单位。
- 每条跑道取一个设计标高，按现有地形拟合。与名录标高的差别在 4 米以内，樟树低 6 米，志航名录取高端标高。归仁、兴宁、大余新城和漳州龙溪没有名录标高。志航两端实际相差约 24 米，石岗约 12 米，场景都取平。
- X 开头的代号是游戏内码，这些场址没有公开的国际代号。

厦门高崎、澎湖、台中和台东四条跑道的中线原来偏离道面 25 至 48 米，已移到公开地图和 10 米卫星影像上的位置。航站楼留在地图轮廓处，滑行道、站坪和进近灯随跑道重做。逐条差别见 [runway-notes.json](../data/gazetteer/runway-notes.json)。

#### 增加或移动一条跑道

先改 `data/airfields.json`、`tools/airfield_plans.json` 和 `data/airfield-guide` 下的 `places.json`、`places-en.json`、`photos.json`、`catalog.json`，再按顺序运行。新场只追加在 `airfields.json` 末尾，旧存档按序号找跑道。

```sh
cp data/terrain/strait.acd before.acd
python tools/bake_terrain.py --tiles N24E118            # 跑道及其外 7 公里涉及的全部分块
python tools/city_regrade.py --before before.acd --refit
python tools/city_regrade.py --check --runways ZSAM
python tools/airfield_lights.py && python tools/aircraft.py
python tools/landmarks.py
python tools/tree_clearance.py --around 118.114706 24.534941
python tools/housing.py && python tools/neighbourhoods.py --reseat
python tools/wind_cones.py && python tools/runway_signs.py   # 风向袋和距离牌的位置，读上面做好的场区
python tools/airfield_atlas.py --fill-gaps ZSAM         # 卫星图
godot --path native -s res://tests/scenery_review.gd -- 2 gallery ZSAM   # 模型图
python tools/airfield_views.py views.json ZSAM-05       # 改前改后对照机位
python tools/airfield_strips.py --airports airports.csv --runways runways.csv --osm osm_runways.json --write
python tools/gazetteer_check.py --runways && python tools/region_survey.py --write
```

检查报出道路或路灯与地面不符时，运行 `python tools/city_regrade.py --reseat ZSAM`，按现在的地面重新落座，可以重复运行。改过地形后再跑 `python tools/water_body.py --cache 缓存目录` 更新水体。

`city_regrade.py --before` 对同一份改动只能运行一次。中途失败时先恢复 `data/city` 与旧的 `strait.acd` 再重来。

### 查一座机场

在手册中搜机场名、别名、场景编号或代码。目录把同一机场的各条跑道收在一起。点跑道行能切换，点主图或卫星图可放大，点右上方「查看航图」可对照跑道方向和周边地形。查阅不修改飞行计划。资料目录包括只有公开摘要的场址，未配置场景的记录没有起飞入口。

![泉州晋江，场景长度与资料长度相差一米，表内分列](media/dec30/guide-ZSQZ-03.webp)

*图 23　晋江机场的 03/21 跑道。公开长度与模拟长度分列。*

| 厦门翔安，转场前预览 | 深圳宝安，多条场景跑道 |
| --- | --- |
| ![翔安](media/dec30/guide-XMAA-07.webp)<br>*图 24　厦门翔安按转场前状态展示，卫星图的年份早于场景。* | ![深圳宝安](media/dec30/guide-ZGSZ-15.webp)<br>*图 25　深圳宝安按机场归组，切换跑道时保留机场资料。* |

像启德这样的历史记录也可以按旧名和外文名搜索。香港启德民航站与同地的历史飞行场在资料名录中分列，两条都不会加入起飞列表。

![启德检索、别名、状态及原始出处](media/dec30/airport-history.webp)

*图 26　搜索历史场名启德，结果可查看出处和场址状态。*

建设、启用和改扩建分别登记，资料出处随场址存入 [places.json](../data/airfield-guide/places.json)。例如香港的[核心计划](https://www.hongkongairport.com/en/about-us/?section=future)与[场地工程](https://www.legco.gov.hk/yr11-12/english/brief/siclk12_20111024-e.pdf#page=42)属于不同时间节点。原设计等级、改造目标与已核准标准也分开标注。查不到可靠资料的栏位保留缺项。

| 三明沙县 | 厦门翔安 |
| --- | --- |
| ![三明机场机坪、廊桥及航站楼](../data/airfield-guide/ZSSM-model.jpg)<br>*图 27　三明沙县机场，航站楼、廊桥与机坪的模拟位置。* | ![翔安航站楼、指廊及车库](../data/airfield-guide/XMAA-model.jpg)<br>*图 28　厦门翔安，三重檐屋顶下展开多条指廊。* |
| ![三明场址年度合成](../data/airfield-guide/ZSSM-satellite.jpg)<br>*图 29　三明场址的北向年度合成影像。* | ![大嶝岛在转场前的样子](../data/airfield-guide/XMAA-satellite.jpg)<br>*图 30　大嶝岛在机场建成前的岸线与地表。* |

[三明沙县机场](https://www.smsxairport.com/pages_19/)在 2016 年 3 月通航，原有的上空参考点与跑道入口分别保留。泉州晋江沿用旧存档的 ZSQZ 标记，详情分列公布长度 2,600 米和游戏长度 2,601 米。[厦门翔安机场](https://jtyst.fj.gov.cn/zwgk/jtyw/mtsy/202612/t20261215_7267217.htm)按 2027 年 1 月 21 日转场前的预览处理，XMAA 为内部代号。两条场景跑道分别长 3,800 米和 3,600 米，三重檐与四向指廊参考[航站楼工程介绍](https://www.investxiamen.org.cn/detail/8832.html)。修复两跑道之间的旧海面穿过站坪问题后，平行重叠段内横断面取样最低 7 米。

### 到机坪近看

点击跑道表下方的机坪近景，能放大查看客机左前门、登机桥和地勤车辆。

| [深圳宝安](https://www.szairport.com/szairport/kgxw/202603/26c482e167dc4bfba4197086f72a9319.shtml) | [香港国际机场](https://www.hongkongairport.com/en/about-us/) |
| --- | --- |
| ![宝安机场主楼和十字指廊](../data/airfield-guide/ZGSZ-model.jpg)<br>*图 31　宝安 T3 主楼和十字指廊同框。* | ![赤鱲角一号和二号客运大楼](../data/airfield-guide/VHHH-model.jpg)<br>*图 32　赤鱲角的一号和二号客运大楼。* |
| ![深圳宝安前左舱门、伸缩廊桥和地勤车](../data/airfield-guide/ZGSZ-apron.jpg)<br>*图 33　宝安机坪近景，登机桥末端与机身左前门相接。* | ![赤鱲角廊桥和摆渡车](../data/airfield-guide/VHHH-apron.jpg)<br>*图 34　香港机坪的摆渡车、地勤人员和登机桥支座。* |

两场各有三条跑道。主图将香港一号和二号客运大楼、深圳宝安 T3 主体分别完整纳入画面，近景从登机桥一侧俯视。站坪位置由客运楼外缘和硬化地面限定，避开端部车道。香港和深圳各有 22 架静态客机。登机桥从航站楼向前左舱门下降，转接头前方的软连接随舱门定位。机身和机翼之间留出的机位空间逐块检查，桥头和支座不得穿入机身、发动机或机翼。软连接、地勤人员和部分车轮仅供观察。

[站坪模型检查](../tests/test_apron_mesh.py)读取实际压缩网格，比对 264 条飞机轮胎、304 条地勤车轮胎、240 条行李车轮胎和 176 只工作鞋。以机坪高程和网格设计偏移为基准，最低点的最大绝对偏差约 5 毫米。这个数值只表示模型与游戏地表的一致性，不表示航测精度。

全图 12 个客运场景共有 60 架静态民航客机，跟可驾驶机队分别统计。机身、机翼和轮组使用各自的接触包络。标线、泊机数量、车辆、任务状态与登机桥布置均为场景设计。进近灯架按地面取样，跨道路时留空，遇水面或过陡坡面时截断。灯具、标线和装饰栏杆没有逐件碰撞体。

卫星副图与模型使用同一场址，卫星图北向上。主要来源为 [ESA WorldCover 年度合成](https://esa-worldcover.org/en/data-access)，包含经处理的 Copernicus Sentinel-2 数据。2021 年合成早于部分场站建设。在五幅图的四波段缺测位置使用相同网格的 2020 年有效观测。[来源与许可](../data/airfield-guide/NOTICE.md)及[逐图元数据](../data/airfield-guide/photos.json)记录年份、网格范围和模型复拍机位。

在翔安，旧海面资料早于填筑工程。初测发现两条跑道标高一致，夹在中间的部分场坪却落在海面。修正了矩形内部的距离计算后，两跑道平行重叠段内的横向抽样最低为场景标高 7 米，跑道外保留海湾。候机楼、机坪和跑道都读取同一份修正地形。

### 跑道边缘余量

[逐方向距离表](scenery30-margins.csv)从场景跑道末端沿轴线外推，同时计算航图边缘和实际加载的地形边缘。两者用途不同。航图以 112° 为西界。底层高程西到 109°，北到 30°，再向北另有 456 行接近地形。衢州 06 跑道距航图边缘约 5.1 公里，距地形边缘约 195.7 公里。194 个方向中，距地形边缘最短的是新石垣 04，约 129.2 公里，其次是南昌昌北 03，约 135.2 公里。余量带只用于保持进近、起飞和远景的地形连续，不计入同级城市和路网覆盖。距离为游戏地图的轴线量测，未计实际转弯、障碍物和气象。

## 岛岸和交通接缝

下列数值为 2026.12.30.0 的验收记录。之后的深中通道与机场侧补岸另见[人工岛、桥面和隧道入口复测](coastal-entries.md)，含同机位前后画面及更新后的地标和接触体数量。

金门、马祖、澎湖、绿岛、兰屿和西南诸岛的旧楼体存在无依据的十几层塔楼。用轮廓位置、长宽及来源标签重新配对，跳过有高度、层数或匹配不唯一的轮廓。38 个区域的 15,231 个估算屋顶完成下调，301,291 个对应顶点与碰撞外形和剔除高度同步检查。

| 绿岛 | 江心屿 |
| --- | --- |
| ![绿岛沿海聚落与机场](media/scenery30/green.jpg)<br>*图 35　绿岛海岸的低层聚落和跑道。* | ![温州江心屿与瓯江两岸](media/scenery30/jiangxin.jpg)<br>*图 36　江心屿与瓯江两岸，岛上建筑由局部地基支承。* |

高程网格可能漏掉窄岛或河心岛的局部岸线。补充的 SI01 地表按原轮廓和可用高程恢复，缺少正高程采样时使用保守的估计。共 535,406 个三角面分布在 464 页，保留原有 110,160 个面。温州江心屿在内的 14 处干地缺口和 3 处公共建筑基座单列，后者只在公开轮廓以内提供薄支承。接触、图像与海岸资料仍存在分辨率差异。

[全区加载检查](../native/tests/strait.gd)读取 85,803 个道路页和 17,190 个墙面页。轨道截面由对应的轨距表校验，共有 8 种组合，含不同轨距共用线路的情况。航图和地景分别保存线路显示资料与接触数据。

公路接触检查遍历 347,196 根桥柱，脚部与地面的最大正间隙约 0.87 毫米。铁路有 209,399 个支承基点和 1,532,316 个端点样本。河谷桥面测得 97 个跨区接点、11,002 个端头，接点最大缝隙约 0.94 毫米。另按[道路复测方法](roads-review29.md)检查 40,324,893 个路面四边形、11 组视角。低空的 2 个下穿采样均在地形遮挡处，最大下穿 0.203 米。这组有限采样不能排除其他视角的缺口。

## 云层下的路灯和桥灯

原画面把带透明光晕的路灯和桥缆排在云层之后绘制。现在先绘制地面的灯具，再按视线上的云层消光。用[十二个对照机位](scenery30-lights.json)复拍。以洪塘大桥为例，在云层内俯视时，满足红通道大于 99、同时大于绿通道的 1.067 倍和蓝通道的 1.32 倍的像素由 512 降至 0。晴天低空对照为 20,143 和 20,136。这个指标仅用于发现孤立暖色漏光，不等同于灯具数量或能见度。

![模拟器中的台北市夜景](media/dec30/district-taipei-dusk.webp)

*图 37　台北入夜后的道路与楼宇灯光。*

## 支承、碰撞和飞行复核

场景中共有 2,738 组地标和公共设施，地标碰撞由 82,242 个简化接触体构成。以下核对数目来自河源版。专项核对了 67 个手工场址、90 个大轮廓的首层碰撞投影、4 座教堂的中间过道以及地铁站地上部分的排除标记。原生接触检查完成 15,376 次局部查询。近景和远景使用相同的建筑原点。[地标切换检查](../native/tests/landmark_stream.gd)逐一到达每个场址，切换两档细节并反复跨区。一次完整复测装入 56,309 组网格，未发现残留或解码失败。地标可能共用一组场地，场址数不等于独立建筑数量。

西侧机场在图幅内使用与其余地区相同的四分之一度分区索引。大型场址的接触块按文件顺序每 24 个编为一组，先用整组包围盒排除远处的物件，再逐块检查。这个步骤保留接触次序和表面几何。[原生对照测试](../tests/landmark_checks.cpp)把分组查询和逐块扫描对照，另在西缘比较邻区查询和整图查询。独立前后对照覆盖 21,222 次查询和 480,994 个返回值，逐字段与顺序一致。

- 读取原生 96 个高程块，当时的 55 条跑道中心和边缘抽样的最大标高误差为 0 米，整度接缝误差约 0.000014 米。110 个跑道端共计 1,208 组支架、4,800 枚灯具。独立主机完成 110 次进近及共 130 个跑道相对起始状态检查，737-800 测试时主轮离地 0.5479 米。测试使用开发用配置，运行次数不能换算为试玩版的机型数量。起始检查不能代替逐机型完整着陆测试。
- 河源行政范围在图幅内。按公开市域轮廓每 10 公里取样，网格和边界共 262 处。另在 26 处按六种天气复测，包括河源、源城、东源、龙川、和平、连平、紫金、深圳、香港、衢州、台湾地区和离岛。418 次均用 F-15C、初始离地 1,350 米、速度 184 米/秒，各运行 120 个 480 Hz 物理步。首帧与计划位置最大水平差 0.40 米，最大高度差 0.008 米。
- 同一机位对照原生物理天气与渲染侧天气。156 组采样的云底、云顶最大误差分别为 0.0033 和 0.0216 米，雨强最大差小于 0.00009 毫米/小时。测量采用同一观察高度。地表湿度、空中降水、夜间灯火与云的可见度分别计算。
- [九个机位的分页测量](scenery30-stream.csv)使用同一组原始地图，比较场景线程提交时间。全画质下，各地冷加载 P95 的中位值由 12.82 降至 7.98 毫秒，低画质由 7.88 降至 6.40 毫秒。全画质下最慢一次全部驻留需要 282 帧，原为 235 帧。已驻留后的移动耗时均值由 0.88 变为 0.92 毫秒。九处统计的道路页数分别保持在 1,404 和 324。测量没有计入整机物理、GPU 绘制或跨区地形准备时间。机器负载也会影响结果。

### 实拍与视口开销

以下为同一台 Windows 电脑、Godot 4.8 Forward+、NVIDIA GeForce RTX 4060 Laptop GPU 的实拍结果。每个机位等待地标、道路和地图目录读取完毕，再收集画面。GPU 和渲染提交时间先在每个机位取指定分位数，再取各机位的中位数。显存取整轮峰值。两组采用不同镜头，不能仅凭两行时间推算分辨率的加速比。

| 视口 | 机位数 | 计时帧 | GPU 中位数（毫秒） | GPU P95（毫秒） | 提交 P95（毫秒） | 显存峰值（MiB） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1920 × 1080，全画质 | 30 | 1,350 | 6.99 | 8.01 | 2.96 | 2,441 |
| 960 × 540，低画质 | 14 | 1,260 | 1.69 | 2.56 | 1.20 | 686 |

[全画质明细](scenery30-render.csv)和[小视口明细](scenery30-compact.csv)另外记录了地形准备时间、预热后的额外等待帧数及各机位的帧耗时。小视口检查覆盖两场的登机桥、航站楼、进近和高空远景，以及福田、莲花山、旧仓山、台北、维港与河源。它使用桌面显卡的低画质设置，不能代替手机实机测试。计时仅涵盖该场景视口，未计入完整机队物理、网络和飞行界面。

### 复拍和复测

场景照片由 Windows 原生 Godot 渲染器拍摄。用同一配置的原生插件和整套地图执行以下命令。图鉴复拍的相机与 [photos.json](../data/airfield-guide/photos.json) 相同。详见[全画质机位](scenery30-views.json)和[小视口机位](scenery30-compact.json)。游戏运行不读取开发缓存或在线资料。

```text
python -B tools/scenery_audit.py --deep
python -B tools/airfield_lights.py --check
python -B tests/test_airfield_scenery.py
python -B tests/test_apron_mesh.py
python -B tests/test_regional_architecture.py
python -B tests/test_residential_screen.py
python -B tests/test_place_supplement.py
python -B tests/test_final_start.py build-sim/libaircombat_host.dll
python -B tests/airspace_scenery.py build-sim/libaircombat_host.dll --weather-out local/columns.json
godot --headless --path native -s res://tests/civic_bases.gd
godot --headless --path native -s res://tests/landmark_stream.gd
godot --headless --path native -s res://tests/strait.gd
godot --path native -s res://tests/roof_coupling.gd -- render
ctest --test-dir build-sim -R "terrain_atlas|landmark_contacts|strait_contacts" --output-on-failure
godot --headless --path native -s res://tests/airspace_weather.gd -- res://../local/columns.json
godot --headless --path native -s res://tests/road_stream_check.gd -- res://../data wide
godot --path native -s res://tests/scenery_review.gd -- 2 gallery
godot --path native -s res://tests/scenery_review.gd -- 2 region res://../docs/scenery30-views.json
godot --path native -s res://tests/scenery_review.gd -- 0 region res://../docs/scenery30-compact.json
```

额外的河源网格检查需要在 `tests/airspace_scenery.py` 命令后附加 `--cache` 和存放同日广东提取文件的目录。逐区地理数据为游戏素材，不供实际飞行导航。
