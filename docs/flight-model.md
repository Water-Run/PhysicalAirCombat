# 飞行模型与试验边界

## 动力学来源

PhysicalAirCombat 编译了 [FlightGear 2024.1 的 JSBSim 源码](https://gitlab.com/flightgear/flightgear/-/tree/f23dba62df7abce3355ea96d5713ad87cffeb907/src/FDM/JSBSim)，使用兼容的独立版 SimGear 属性树、文件与 XML 层。详细版本见[第三方清单](../third_party/README.md)。每架玩家机各持有一个 FGFDMExec，新架次主步长 1/480 秒，旧录像沿用记录的频率，独立积分位置、姿态、平动和转动。渲染代码没有写入姿态的接口。

[机体](../data/aircraft.json)和[发动机](../data/engines.json)的定义使用米、千克、牛顿或字段后缀标注的单位。以 `python tools/aircraft.py` 生成 [JSBSim 文件](../data/fdm/)和 C++ 机型常量，`--check` 用于检测漂移。JSBSim 结构坐标原点为设计重心，X 朝后，Y 向右，Z 向上。外部接口保留 SI 量和明确标注的角度。飞机俯仰、滚转和驾驶员右舵在输入层分别以抬头、右滚和向右为正。

## 参数可信度

| 数据 | 使用依据与边界 |
| --- | --- |
| F-20 | [Northrop 原型机概述](https://man.fas.org/dod-101/sys/ac/f-20.htm)、[厂商宣传册](https://usaf-sig.org/index.php/references/downloads/4-technical-orders/38-type-specific/97-f-20-tigershark-northrop?download=586%3Anorthrop-f-20-tigershark)与 [NASA 的测试构型](https://ntrs.nasa.gov/api/citations/19960054381/downloads/19960054381.pdf#page=110)对原型机与后续方案各有不同数据。采用单 F404、约 75.6 kN 加力推力、17.28 平方米参考面积和 2,050 千克游戏油箱容量。几何比例依据见[外形校准](geometry.md)。 |
| F-5E | 外形、几何和基准载荷按 [NASA-TM-SX-3556，表 I、II 和图 1](https://ntrs.nasa.gov/citations/19980227417)校准，翼展 8.13 米，参考面积 17.30 平方米，平均气动弦长 2.4557 米。动力和外形另参考 [Hickory Aviation Museum](https://www.hickoryaviationmuseum.org/aircraft/northrop-f-5-tiger-ii/)、[瑞士空军资料](https://www.vtg.admin.ch/dam/de/sd-web/0AJyLROoJgBb/84_003_d_e_PatrouilleSuisse2013_web.pdf#page=18)及[公开的机型概述](https://usaf-sig.org/index.php/references/downloads/4-technical-orders/38-type-specific/52-f-5-tiger-ii-northrop?download=111%3At-o-1f-5e-1-flight-manual-for-the-f-5e-f#page=16)。 |
| MiG-29A | 参考 [Aerospaceweb 的基础几何与配置表](https://aerospaceweb.org/aircraft/fighter/mig29/)及[9-12A 的外形数据](https://www.wardrawings.be/Modern/Site/Air/Poland/Fighters/MiG-29/MiG-29_9-12A.htm)。采用约 11.36 米翼展、38 平方米参考面积与双 RD-33。将 81.4 kN 作为单台加力推力设计值。 |
| 估算部分 | 除下述校准点外，空重、惯量、载荷限制、舵效、失速曲线、阻尼、随高度与马赫数变化的推力表、油耗、重心、轮胎、液压与启动时序都属于游戏模型。尚未获得两机完整风洞或试飞数据，不能用来预测真机性能、代替训练或指导操作。 |

### F-5E 载荷标定

取 NASA 表 II 的飞机全尺寸基准工况 1，无外挂、55% 内油、机炮弹药用尽。用已知载荷扣除模型油箱贡献，反算空机惯量，再通过 JSBSim 的质量平衡模块读回。三轴参考值分别为 4,610、52,063、55,317 kg·m²。求解器加载油箱后分别为 4,609.36、52,062.6、55,315.9 kg·m²。相对差均小于 0.1%。该数据用于拟合，无法独立验证其他挂载或失速行为。

## 计算路径

- 升力系数按迎角表插值，结合跨声速修正、襟翼、地效、尾翼偏转、俯仰速率与剩余结构面积。阻力包括基础阻力、诱导阻力、波阻、侧滑、分离、外挂、起落架与损伤。滚转、俯仰和偏航采用独立力矩系数。大迎角和反向气流段是连续外推的模拟值。
- [涡轮发动机](https://wiki.flightgear.org/JSBSim_Engines)分别计算高低压转子、温度、燃油和推力。游戏的启动指令先检查电源、油门、供油、故障和启动器占用，转速达到条件后再打开供油。达到稳定工况后发电和液压供给可用。干推到加力有转速条件及过渡时间。
- 油箱与两组外挂分别计入质量和惯量。每个起落架有弹簧、阻尼、轮胎摩擦、转向或刹车。收放需要液压，轮载、超速和故障可阻止动作。
- 空中初始条件使用零步长动力学求解迎角、油门和纵向配平，目标是同时平衡纵向、法向和俯仰角加速度。解不收敛时报告不可配平。飞行中的辅助增稳通过真实舵面输入，补偿纬度、高度、地球曲率与东西向速度造成的法向载荷差异。
- 实际地形高度与初始高度使用统一海拔参考。当前飞行模型用机体下方局部切平面估算轮胎接触。地形源和垂直基准的误差会影响地面相交结果。

## 复现试验

```sh
cmake -S . -B build-sim -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build-sim -j 4
ctest --test-dir build-sim --output-on-failure
ctest --test-dir build-sim -V -R "^flight$"
```

[回归测试](../tests/flight_checks.cpp)逐机执行断电与大油门联锁、冷机顺序启动、停机刹车、起飞收轮、加力、稳定平飞、滚转、拉杆、非对称推力、外挂质量变化、泄漏、失效和大迎角恢复。除 2,400 米高度、170 米/秒真空速的 90 秒稳定性试验，还组合三种高度、两档燃油、420 千克外挂检验配平，并拒绝超出范围的低速平飞解。它们检验内部一致性和回归。外部性能验证需要相同构型、气象、操作与原始试飞记录。
