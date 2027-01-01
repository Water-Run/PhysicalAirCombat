[主页](../../README.md)　/　[武备专项](armament-2027.01.01.md)　/　[根因总表](roots.md)

# 压力接触与机炮整流罩复验

开发基线为 `a7eb2bd7`。两项修正在 `c10fad3b` 通过完整 CTest 109/109，另在 Windows 复验了四项接触与武备检查。下列修正未纳入 [2027.01.01.1 交付清单](delivery-2027.01.01.1.md)。

## 棱边和顶点的接触方向

对应根因 14、U1081、U1173、U1268。F‑20 的第一组杆式试验在第 149 步触发近炸。两端触发前的相对位置最多相差约 3.4 纳米。第一条球面采样线经过机鼻单元的顶点，浮点舍入改变了先命中的三角面。旧算法只取一个面的法向，入射方向在其上的投影分别约为 0.204 和 0.998。两次试验的接触总功分别为 7.64 和 183.77 kJ。

[接触计算](../../src/sweep.cpp)在 `d9dcd3f2` 中保留最早的相交位置，把同一单元同时受力的面共同纳入计算。时间差容限为单元局部扫描区间的 10⁻¹⁰。将入射方向投影到这些面法向的非负组合构成的锥上，投影长度的平方给出可用于压入的动能份额。单面仍取法向分量，棱边允许沿边滑动。顶点只有在三个面的反力方向共同允许时才完全阻止滑动。其余份额沿面离开并计入逸出能，不能再次压入后方截面。杆段、独立机炮破片和直接穿透保持各自算法。

[原有整机试验](../../tests/impact_checks.cpp)条件和验收线未变。两端使用同一组 F‑20 和 F‑15C 场景，每型依次跑基准、斜向、接触和空过。下表为一秒结束时的连接断开数。它们是观测结果，未写入求解器或用作逐型期望值。

| 机型 | 修正前 Windows | 修正前另一桌面平台 | 修正后两端 |
| --- | --- | --- | --- |
| F‑20 | 0、101、286、0 | 62、97、286、0 | 62、97、286、0 |
| F‑15C | 37、136、146、0 | 37、136、146、0 | 37、136、146、0 |

修正后，第一组 F‑20 两端均为 184.39 kJ，两个空过均为零。各端 2,391 行记录中，八组总功的最大绝对差约 0.0212 J，新增破口面积最大差约 0.271 mm²，质量变化量最大差约 0.057 g。该对照只能说明这些输入的差异收敛，未证明浮点逐位相同。

[材料单元试验](../../tests/store_flight.cpp)还对平面、棱边和顶点做了 54 组镜像、微扰和换序检查。从登记的 65 型机体各取一个实际中央机身单元，循环交换三条局部轴的编号，三种顺序都核对接收功和能量守恒。机队登记包含未装机型号，不能据此推断可驾驶名单。

## 炮口凹槽与整流罩

对应 U1178、U1190、U1193。普查 [炮口布局](../../data/gun-ports.json)和各机独立外形。采用同一曲面盖板和深色覆盖面的有以下三型。原先宽平面跨过弧形罩体，槽底被外壳遮住。`c10fad3b` 把槽底、斜壁和盖板做成连续网格，三者在接缝共享几何边界。炮口的材料坐标、口径和支承部件保持原值。

| 实拍与构型 | 修正前 | 修正后 |
| --- | --- | --- |
| [F‑15C 右翼根，飞行中](https://commons.wikimedia.org/wiki/File:F-15C_Eagle_from_the_44th_Fighter_Squadron_flies_during_a_routine_training_exercise_April_15%2C_2019.jpg) | ![F‑15C 原炮口](../media/armament/12-f-15c-port-before.png)<br>*图 1　旧槽底穿入盖板，只露黑边。* | ![F‑15C 炮口](../media/armament/13-f-15c-port-after.png)<br>*图 2　同角度可见连续的凹槽和侧壁。* |
| [歼‑10A 进气道左下方，飞行中](https://commons.wikimedia.org/wiki/File:PLAAF_J-10A_-_1.jpg) | ![歼‑10A 原罩体](../media/armament/14-j-10a-port-before.png)<br>*图 3　旧覆盖面与罩体相交。* | ![歼‑10A 罩体](../media/armament/15-j-10a-port-after.png)<br>*图 4　同角度可见三道槽壁。* |
| [米格‑29A 105 号机，飞行中](https://commons.wikimedia.org/wiki/File:105_Polish_Air_Force_MiG-29A_Fulcrum_ILA_Berlin_2016_10.jpg) | ![米格‑29A 原罩体](../media/armament/16-mig-29a-port-before.png)<br>*图 5　旧槽后缘的金属面压住槽底。* | ![米格‑29A 罩体](../media/armament/17-mig-29a-port-after.png)<br>*图 6　同角度可见分开的槽底和斜壁。* |

游戏近景均采用 1,152 × 720 的同机位正交复拍，另查正面、剖面和斜视。实拍用于比对位置和朝向，照片透视未精确反解。槽深、紧固件和罩高为外形拟合，照片不能验证内部构造。原照片许可和机号见[实拍清单](../aircraft-photographs.md)。

[网格检查](../../tools/check_external_stores.py)在槽底每个三角面取三个内部点，沿机体上方或下方投射视线，按投影面积加权。下表的可见率只表示从该侧首先碰到槽底的采样比例。另一组检查在每型 5,175 个位置量取改前改后的外表面，变动点的承力部件归属均未改变。

| 机型 | 槽底可见率 | 两次网格的最大高度变化 | 挂点与型号搭配 | 双站组合 |
| --- | --- | --- | --- | --- |
| F‑15C | 4.96% → 100% | 18.1 mm | 47 | 981 |
| 歼‑10A | 67.41% → 100% | 14.0 mm | 13 | 70 |
| 米格‑29A | 67.59% → 100% | 15.8 mm | 21 | 176 |

每型各 1,670 个收放姿态，炮口通道、罩体与收放件及表中挂载组合未发现交叉。检查不覆盖所有受载变形、远景简化网格或全部观察角度。外观复验不能替代实弹标定。

## 复现

在同一提交和生成表上运行。完整轨迹写到本机目录，在各平台分别保存结果。按机型、算例和步号对齐 `path`，再比较 `hit`、`part` 和 `end`。诊断模式只采样，验收仍运行独立的 CTest。模型命令需要已烘焙的机队和原生扩展。

```sh
cmake --build build-sim --target impact_checks store_flight store_body
ctest --test-dir build-sim --output-on-failure -R "^(cabin|encounters|store_flight|store_body)$"
build-sim/impact_checks . trace_stores > local/store-contact.txt
godot --path native -s res://tests/gun_survey.gd -- port-check F-15C J-10A MiG-29A
godot --headless --path native -s res://tests/carried_stores.gd -- --gear-motion --every-tick
python tools/check_external_stores.py --variants F-15C J-10A MiG-29A
```
