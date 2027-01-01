# 图-154M 外形和收放机构

第三轮 AI 机沿用 `Tu-154` 标识。U145 没有限定子型，采用[图-154M，RA-85684](https://russianplanes.net/reginfo/3022)在 2016 至 2018 年的外观。独立安装中可以编队、观察内部构件、施加故障和回看。驾驶舱只有外模中可见的座椅、驾驶盘、仪表板和侧台，没有开放驾驶席。

## 参考口径

- [图-154M 教材](https://ru.scribd.com/document/498162370/)和[航空院校气动教材，第 10 至 12 页](https://lib.ulstu.ru/venec/2014/Behtir_4.pdf#page=11)列出主要尺寸与舵面。三向包围盒按全伸零压缩状态核对机长 47.90、翼展 37.55、高 11.40 米。另有资料把长度写作 48 米。平尾展长 13.40 米，参考面积 42.22 平方米，升降舵约 9.80 平方米。垂尾按高 5.65、面积 31.725、方向舵面积 7.53 建立分站。按平尾四分之一弦线 40°、垂尾前缘 45° 拟合后掠。面积按未切轴承间隙的平面轮廓积分，垂尾根部接合罩单计。
- [发动机资料](https://uvauga-dvig.narod.ru/d30ku154.pdf#page=1)的 D-30KU-154 第二系列单台额定起飞推力为 10,500 千克力，取 102.97 千牛。三台分别记录转速、推力、功率状态与损伤。公开的巡航耗油率约 0.705 千克每千克力小时，只用来检验。程序由发动机循环算出 0.698，见[耗油率对照](engine-shafts.md#耗油率)。涵道比沿用系列近似，转子级、管线走向和工况插值为模拟简化。
- [机型试验论文](https://ptmts.org.pl/wp-content/uploads/2023/03/17-22-Krzysiak-inni.pdf#page=4)的 1 比 14 模型可交叉核对总长与翼展。没有取得 RA-85684 的原厂测站、实机点云或同型游戏机构数据。未导入第三方模型和贴图。

## 照片和轮廓

Anna Zvereva 的 [2018 年左前视角](https://commons.wikimedia.org/wiki/File:Alrosa,_RA-85684,_Tupolev_Tu-154M_%2841408271064%29.jpg)与 [2016 年右后视角](https://commons.wikimedia.org/wiki/File:Alrosa,_RA-85684,_Tupolev_Tu-154M_%2830182367401%29.jpg)按 CC BY-SA 2.0 发布。核对机身两侧俄文和英文标识、深色机腹、尾部色带、登记号及轮舱门。Aeroprints.com 的 [2012 年侧视](https://commons.wikimedia.org/wiki/File:RA-85684_Tupolev_Tu.154M_Alrosa_%287415645214%29.jpg)和 [2012 年斜前视](https://commons.wikimedia.org/wiki/File:RA-85684_Tupolev_Tu.154M_Alrosa_%287415656032%29.jpg)按 CC BY-SA 3.0 发布，仅用于核对同一架飞机的机翼、起落架和进气口相对位置。早期绿色涂装另行区分。参考 [AlainDurand 拍摄的另一架 M 型](https://commons.wikimedia.org/wiki/File:Tupolev_Tu-154M,_Aeroflot_AN1096888.jpg)，GFDL 1.2，检查主轮组、机头与前轮。以上实拍只用于本地目视比对。

在米制正交图上，橙线为 Greg Goebel 的[公有领域图-154 系列示意](https://commons.wikimedia.org/wiki/File:Tupolev_Tu-154_three-view_silhouette.png)上的手工采样。三个视角统一取每米 4 个参考像元，以机首、中线和筒身轴为基准。忽略起落架符号，保留原图各轴的比例差。侧面、平面和正面的采样点到模型投影边缘的中位距离约为 0.16、0.27、0.25 米，最大约为 1.09、1.04、0.90 米。此示意分辨率低，未标 M 型批次，距离只能用于查找差异。比对后收窄了过大的水平尾面，并将侧发和中央进气口前移，调整了动力支点和机体分段。轴承与内梁随分站修改。

## 轮架、舵面与复核

[机型手册](https://www.plf101.pl/pdfs/RLE_Tu154m_r2_ru.pdf#page=18)与[起落架教材](https://helpiks.org/7-67093.html)用于核对轮胎以及主轮架在纵平面翻转 180° 的动作。前轮为一对 800 × 225 毫米轮胎，向后收入机身。主轮每边三轴六轮，轮胎 930 × 305 毫米，轮距 11.50 米。轴距按未压缩的 18.92 米，暂未模拟手册中压缩后约 0.22 米的轴距变化。主轮架轴间距、铰点高度、转角分配和舱门时序由实拍与净空约束拟合。

三轴用一个刚性轮梁转动，油气柱与轮梁分开驱动。两侧腿各附一个可选的第八个机构量。旧七项协议和前支柱保持原状。机体间接触分辨 14 个轮胎，地面反力仍按三根支柱合成，同一根支柱的轮速和行程共用。后缘活动面在轮舱整流罩处断开，气动力与接触面读取同一区间。顶置平尾和升降舵共用弹性位移。

独立复核累计 1,777 帧连续收放、338 个控制与受载姿态，包含 64 个飞行采样。油量从 0 改为 75% 再到 100%，主支柱压缩量依次为 82.56、129、144.48 毫米。飞行采样约 −0.52 至 +1.84 g。26 帧录像跨两台发动机的故障时刻进行 7 次跳转，核对发动机、弹性状态与损伤场。刚体交叉扫描中，控制面、扰流板和风扇没有相交组，轮架扫描的 49 组接触按套筒、支柱耳轴和半轴与轮毂的配合位置复核。机轮与舱门、舱壁不应出现相交。另用原生画面检查受载变形。

```sh
python -B tools/aircraft.py --check
python -B tools/gear.py --check
python -B tools/performance.py --check
node tools/bake_liner.mjs Tu-154
python -B tools/skin.py --rays 96 Tu-154
godot --headless --audio-driver Dummy --path native -s res://bake.gd -- Tu-154
godot --headless --audio-driver Dummy --path native -s res://tests/gear_sweep.gd -- Tu-154
godot --headless --audio-driver Dummy --path native -s res://tests/tupolev_motion.gd
python -B tools/tupolev_guard.py
python -B tools/liner_sections.py Tu-154 --out build/tupolev.svg
python -B tools/shell_audit.py --res 1024 --strict Tu-154
python -B tools/crossing.py Tu-154 controls --only "stabilator,rudder,dorsal brake,front fan"
python -B tools/crossing.py Tu-154 sweep --only "gear swing,oleo,bogie hinge,wheel,forward leaf,hinged door,runway lens"
python -B tests/test_tupolev.py build/libaircombat_host.dll
```

最后一行按本机库调整路径。另在隔离图形环境运行 `native/tests/tupolev_views.gd`。123 个固定机位与中间姿态包含四个近似实拍角度和两侧前轮舱门。飞行场景另按不同气象、光照、机场和飞行状态试拍。独立工程通过后还需在公共导出和最终安装包中复查。
