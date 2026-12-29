# 新机型对照与试飞

本页区分独立开发分支和整包验收。已开放驾驶和陪飞的机型以当次交付清单为准。第三方实机照片的作者、授权与转换尺寸见[随包实拍](aircraft-photographs.md)，其余公开画面只用于比对。模型、机身涂装、座舱贴图均由项目的建模代码生成。

## 轰-6N 55334

参考 [2019 年新华社的首次公开亮相报道](https://www.xinhuanet.com/politics/2019-10/01/c_1125063356.htm)、[受油型公开说明](https://www.81.cn/zt/2025nzt/fhzjhsshhp/ybfz_251632/kztd_251636/16407668.html)和 [2024 年 11 月 29 日 55334 号机的右侧照片](https://commons.wikimedia.org/wiki/File:PLA_H-6N_55334_2024-11-29.jpg)。保留原有轰-6K 参数。独立轰-6N 条目采用无外挂导航构型，机首固定受油管参与外形和碰撞检查，未接通空中对接和供油。

### 外形与内构

- [轰-6 同系列资料](https://rfb.ln.gov.cn/rfb/rfzs/2CA92A392EA24DFC9A15A1C3FB6250DE/index.shtml)用于选取 34.80 米机长、33.00 米翼展和 10.36 米全高。受油管伸出 1.042 米为照片拟合。机轮完全伸出且未压缩时，烘焙网格包围尺寸为 35.842 × 33.00 × 10.36 米。用[图-16 家族三视图](https://commons.wikimedia.org/wiki/File:Tupolev_Tu-16_3-view_line_drawing.png)按同一比例采样。侧、顶、前三向轮廓偏差的中位数约为 0.27、0.47、0.08 米。机鼻、进气道和后机身的批次差异限制了这项比较的精度。
- [轰-6K 进近照片](https://commons.wikimedia.org/wiki/File:H-6K_landing.jpg)及[同系列主架收放介绍](https://techno-story.ru/articles/aircrafts/457-tu-16-samoljot-epokha)用于观察双轴四轮主架和长整流罩。主架之间 9.77 米，前后轴距 10.91 米为拟合。主架收起时，轮梁相对支柱继续转动，整个行程使两轴合计翻转 180°。主轮舱蒙皮、门、止挡和支承共用翼根的实际位移。前缘固定，后缘襟翼绕轴转动，尚无 N 型滑轨实测数据。
- 两台发动机按 D-30KP-2 动力表拟合，分开更新风扇转速、排温、流量和推力。剖面参考[彼尔姆发动机厂的 D-30KP 系列说明](https://perm-motors.ru/production/archive/gas_turbine/d30kp/?video=1)和[公开 D-30KP-2 外形资料](https://engiru.com/engines/d-30kp-2/)。反推装置、叶片数量及附件位置均有简化。机鼻内的扫描机构为游戏通用展示，未核实 N 型的设备批次。
- [新华社转载的 K 型座舱介绍](https://www.xinhuanet.com/mil/2016-03/04/c_128772466.htm)和[中新网的机组布局说明](https://www.chinanews.com/mil/2016/03-03/7782012.shtml)供同系列参考。前排两席共六屏，读取实时空速、高度、姿态、航向和各自的发动机数据。两个工作席位于后排。四个位置分别记录过载、伤情与失能，只有前排左座执行独立顶盖和座椅的分离。中央按键标记、后排终端及部分顶板件只体现外观。N 型驾驶舱、座椅和机龄均缺乏直接测量，机龄演示取每年 400 小时、20 年的假设，不能用于实机操作。

### 当前独立分支的复验

1. 主机接口 7 项试验核对两台发动机的独立响应、航向偏转、起落架、结构受载、机组分离与残余质量。座椅另按 5 个工况实算静止、离地、高空、反向姿态等差异，记录触地、减速与开伞结果。
2. 完整收轮往返共 1,777 个采样。338 个姿态覆盖约 −1.06 至 +2.43 g，空油、75% 内油、满内油的主支柱压缩约为 75.5、133.0、152.2 毫米。主架支承位移峰值约为 227 毫米。主架两片抗扭连杆共用销的分离峰值小于 0.001 毫米，表示仿真联动误差。三角面检查的接触候选主要集中在轴承、轮毂、轮梁销、套筒和连杆。测试将轮架局部行程同其承受的翼面位移分开核对，避免把整个机翼的弹性挠度误判为收轮不闭合。
3. 1,024 像素十向检查未检出收轮外露、反面或可见内构。两席各检查 425 条前向射线，检查六块屏幕和两条告警带的中心及角部遮挡。首次复查曾发现右座头盔挡住第二设计眼位，已将前排人物保留在机外模型，驾驶席复查两侧 425 条均畅通。
4. 保存 118 个结构、视线和动作检视画面。录像跨两次单侧动力故障采样 30 次，8 次跳转后重新按原始输入积分，核对盘面、翼面、碎片和材料场。原生驾驶流程已通过机库、无外挂配置、手册、动力和机组设备展台、试验、驾驶、暂停与回放。四幅随包游戏画面来自独立场景，初始条件和镜头保存在 [badger.json](../tools/photos/badger.json)。

### 手动开盖与轮舱交叉复核

额外扫描 6,235 帧，覆盖正反行程、中途换向、手动开盖、带载转向和接地。初次发现顶盖绕中点旋转时会切入后缘和顶板。现已收窄顶板，并让顶盖沿导向支承先离开密封边再倾转。内外摄像机共同读取顶盖行程。载荷会使起落架整体随整流罩上移或下沉，测试在同一材料站位核对三者位移，再相对轴座检查闭合。抗扭连杆和耳轴按实际局部轴线复查。复测无穿插，保留 18 组关节接触及 1 组闭合密封边接触。

### 本地复验命令

使用与评审版本一致的机队、原生库和场景。编译后把独立开发库放在项目自己的 native/bin 目录，执行下列步骤。图形检查在本地独立桌面运行。

```sh
python -B tools/aircraft.py --check
python -B tools/gear.py --check
node tools/bake.mjs H-6N H-6N.pit
python -B tools/skin.py --rays 96 H-6N H-6N.pit
godot --headless --audio-driver Dummy --path native -s res://bake.gd -- H-6N H-6N.pit
godot --headless --audio-driver Dummy --path native -s res://tests/gear_sweep.gd -- H-6N
godot --headless --audio-driver Dummy --path native -s res://tests/badger_motion.gd
python -B tools/badger_guard.py
python -B tools/liner_sections.py H-6N --out build/badger.svg
python -B tools/shell_audit.py --strict --res 1024 H-6N
python -B tools/crossing.py H-6N controls --only "stabilator,rudder,front fan"
python -B tests/test_badger.py build/libaircombat_host.dll
godot --path native -s res://tests/badger_views.gd -- badger
```

### 选机音乐

轰-6N 选机使用项目已有的原创 Sound 乐曲《River and Sea》。源文件可从 19254a4c 的父提交中核对。现在只用于这架飞机，不随地图开合切换，也未将旧曲计为新创作。
