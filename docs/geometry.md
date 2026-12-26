# 外形、座舱与气动弹性

## 比例参考

| 机型 | 三视图 | 实拍参照 | 座舱 |
| --- | --- | --- | --- |
| F-20 | [NASA-CR-202394，图 8.1，PDF 第 78 页](https://ntrs.nasa.gov/api/citations/19960054381/downloads/19960054381.pdf#page=78) | [美国空军博物馆，照片 060810-F-1234S-030](https://www.nationalmuseum.af.mil/Upcoming/Photos/igphoto/2000546017/) | [美国空军的座舱样机照片](https://commons.wikimedia.org/wiki/File:F-20_cockpit_mock-up.jpg)与 [Northrop 航电系统说明](https://saemobilus.sae.org/papers/integrated-digital-avionics-system-f-20-tigershark-851850) |
| MiG-29A | [GAF T.O. 1F-MIG29-1，图 1-0](https://jasonblair.net/wp-content/uploads/2015/06/MIG29-Flight-Manual-Pt-1.pdf#page=17) | [美国空军博物馆的 MiG-29A 实机](https://www.nationalmuseum.af.mil/Visit/Museum-Exhibits/Fact-Sheets/Display/Article/197174/mikoyan-gurevich-mig-29a/) | [平显和侧台实拍，Jackowy](https://commons.wikimedia.org/wiki/File:Mig_29_wyswietlacz_HUD.JPG)和 [GAF 手册仪表图 1-35 至 1-48](https://www.airwar.ru/other/manuals/%5Baviation%5D%20-%20%5Bmanuals%5D%20-%20MiG-29%20Flight%20Manual.pdf#page=101) |
| F-5E，AI | [NASA-TM-SX-3556，图 1](https://ntrs.nasa.gov/citations/19980227417) | [Hill Aerospace Museum](https://www.aerospaceutah.org/museum/our-collections/aircraft-collection/f-5e-tiger-ii/) | AI 无玩家座舱 |

参考了上述实机的相对尺度、布置和材质。源照片不随项目分发，也没有贴到模型表面。不同原型批次、德国 G 型与东欧升级机存在差异。F-20 的早期试飞外形与双显示器样机共同构成游戏构型，MiG-29A 的仪表采用公制。面板、键盘、操作状态和告警组合经过游戏化简化。座舱盖与铰链、座椅、刻度及按钮均由程序绘制或生成网格，仪表接收单向数据。旋钮与开关不可直接点击。

## 米格仪表和挂载

9.12 面板参考了 [MiG-29 Flaming Cliffs](https://www.digitalcombatsimulator.com/en/shop/modules/mig-29_flaming_cliffs/) 的[英文手册](https://www.digitalcombatsimulator.com/upload/iblock/463/DCS%20MIG-29%20Flight%20Manual%20EN.pdf)中图 15、21、29、35 及原型机手册中的挂点图。也对照了[全模拟模块说明](https://www.digitalcombatsimulator.com/en/products/planes/fulcrum/)。姿态仪采用竖向滚动的俯仰刻度、随滚转转动的机形标志、独立指令杆和侧滑球。两处电子显示共用一套矢量符号发生器。

翼下外形对照资料包括 [R-27R 与 R-73 同机挂载实拍](https://commons.wikimedia.org/wiki/File:R-27R_HuAF.jpg)、[R-73 近照](https://commons.wikimedia.org/wiki/File:R-73_HuAF.jpg)和[美国空军博物馆的 AIM-9 照片](https://www.nationalmuseum.af.mil/Upcoming/Photos/igphoto/2000636051/)。模型为自行构建的近似外形，挂架状态来自飞行核心。手册与第三方照片均不随仓库分发。

## 三视检查

完成 README 中的原生模型生成后，在带渲染设备的环境执行以下命令。

```sh
godot --path native -s res://tests/stand.gd -- F-20 MiG-29A MiG-29A.pit F-20.pit F-5E
godot --path native -s res://tests/seams.gd -- MiG-29A
```

结果位于 `build/pictures/`。俯视、正面、侧面使用正交投影。额外检查喷口、挂点、内部构架以及活动面在受载时的接缝。仅通过中性包围盒检查仍不足以确认每段轮廓和细节。

| 中性外廓 | F-20 | MiG-29A |
| --- | ---: | ---: |
| 长度（米） | 14.177 | 17.320，含空速管 |
| 空载宽度（米） | 8.130 | 11.360 |
| 起落架放下后高度（米） | 4.209 | 4.764 |
| 三视图采用的参考长度（米） | 14.17 | 17.32 |

F-20 的 8.53 米为含翼尖挂载的公开构型宽度，空载几何按 NASA 测试模型的 26.7 英尺进行检查。MiG-29 的鼻轮与主轮轴距设为 3.645 米，主轮轮距 3.10 米。实机照片中的透视缩短、轮胎压缩、外挂和原型改型会影响轮廓。本项目没有精密扫描数据。

## 受载形变

[弹性模型](../src/flex.cpp)从 FlightGear 获取法向气动力和力矩。每侧机翼分别积分两阶弯曲和一阶扭转模态，加入随载荷变化的外挂惯性、刚度退化和阵风梯度。解析阻尼响应在物理步执行。渲染器在[翼面顶点与法线](../client/render/wing.ts)上采样模态，挂架等刚性物体在支点跟随切线。预置的双侧不等形变检视图仅用于发现接缝，数值回归使用真实仿真状态和指定的 6g 合成工况。

`ctest --test-dir build-sim -V -R wing_flex` 可复现 1g 平飞、6 米/秒阵风、合成 6g、非对称外挂与卸载阻尼试验。刚度、模态频率和阻尼仍是工程估算，未取得真实疲劳试验数据。
