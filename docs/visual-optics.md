# 日月、云隙光与雨中的蒙皮

本页记录视觉专项的开发版。DCS 的[体积天气白皮书](https://www.digitalcombatsimulator.com/upload/medialibrary/4be/i4yclzs5ict5bkd1pe4bxrz0zqz1dffz/Volumetric_Weather_White_Paper.pdf)和[雾效说明](https://www.digitalcombatsimulator.com/en/news/2024-11-15/)用作对照。优先看月夜的云顶和云底能否分辨、月盘过云时的明暗、城灯照亮云雾的范围和雨区内外的远近层次。没有引入外部模拟器的素材。亮度按本项目的线性颜色和曝光拟合，未标定绝对照度。

## 复拍月夜

福州上空 720 米，当地 21:18，视线朝东偏北，垂直视场角 48°。保持天气种子和机位不动，先换日期，再单独换云图。用[实飞镜头](../tools/optics_stills.json)检查机身、航灯、机翼遮挡与背景的相互关系。生成图片留在本机的 `build/pictures/optics` 和 `build/captures`。

按[远端运行说明](remote.md)使用专项测试机。实飞和材质检查需要对应机体已烘焙。只有具备图形设备的运行才能实测像素与帧时间。

```powershell
python tools/remote.py godot -- -s res://tests/scattered_light.gd
python tools/remote.py godot -- -s res://tests/city_glow.gd
python tools/remote.py godot -- --headless -s res://tests/rig_layers.gd
python tools/remote.py godot -- --headless -s res://tests/airspace_weather.gd
python tools/remote.py godot --get build/pictures/optics/night -- -s res://tests/optics_views.gd -- 2 night moonrise@3 moonless@3 moonrise@7 harbour@4 mist@5 moonlit@2 moon
python tools/remote.py godot --get build/pictures/optics/city -- -s res://tests/optics_views.gd -- 2 city urban ceiling inland offshore coast_cloud ocean_cloud
python tools/remote.py godot --get build/pictures/optics/day -- -s res://tests/optics_views.gd -- 2 day noon sunset low@7 top rain shower@1 scale
python tools/remote.py godot --get build/captures/optics/moon -- -s res://tests/flight_stills.gd -- res://../tools/optics_stills.json moon optics 1600 2 24
python tools/remote.py godot --get build/captures/optics/rain -- -s res://tests/flight_stills.gd -- res://../tools/optics_stills.json rain optics 1600 2 24
```

## 城市光污染

地形的 `night.atlas` 用两个通道保存建筑立面与道路的灯源密度。GPU 复用正在显示的地图页和各级缩小纹理。住宅与办公照明采用窗灯已有的时段曲线，路灯取公共照明时段。随散射点升高，用两个不同大小的采样范围近似地面漫射源对该处的贡献。光源强度、配色和时段为拟合，未逐栋测光。

沿相机视线按距离取 4 或 8 段，最远 60 公里，低画质受自身可视距离限制。积分包含地球曲率、气溶胶随高度衰减、雨中向上与返回的透射。近处由场景深度截断。厚云按自身下方的灯图补入云底反照，云顶看到的上行光更少。晴夜也作深度合成，跳过体积云步进。地形只遮挡观察路径，尚未逐条求解每盏灯到散射点的遮挡。降雨散射沿近处雨柱估算。

对照依据是[城乡人工天光研究](https://www.nature.com/articles/srep08409)与[全天空测光的城乡剖面](https://arxiv.org/abs/2202.08258)。观察低云下方变亮的程度要区分市区和郊野。开发提交 `4c20b6f9` 的 Windows 实景如下。取样单位和下方本机对照相同。

| 只改变的条件 | 相同机位与取样范围 | 结果 |
| --- | --- | --- |
| 视线转 180° | 25.89°N、119.77°E、800 米，晴夜。近地平线 (460, 360)，360 × 50 | 朝岸 25.15，朝外海 4.14 |
| 晴夜换阴天 | 福州城区 420 米，天空 (410, 100)，460 × 160 | 晴夜 24.18，低云 77.86 |
| 只换日期 | 福州城区 720 米，云缘 (560, 226)，190 × 62 | 月夜 85.75，无月对照 33.27 |

合成灯源台架把同一片灯源从东侧移到西侧，两边亮区随之交换。亮侧红通道均值在 0 到 1 范围内约 0.076，深夜约 0.039，升至 9,800 米约 0.0035。只将坐标原点移动 512 米，亮侧变化低于 0.0001。空图、正午和近处不透明遮挡也分别复验。台架检验变化方向，未将相对数值换算成天空亮度等级。

## 画面从哪里来

- 日月方位、月距、照亮比例和朝向由 `ephemeris.gd` 提供。直射光按指数大气衰减，分子和气溶胶各用自己的相对气团质量，公式沿用 [Kasten–Young](https://pvlib-python.readthedocs.io/en/stable/_modules/pvlib/atmosphere.html) 的形式。用几何高度角近似视高度角，两层的尺度高度及三通道系数为拟合值。太阳接近地平线时，蓝光先减弱。日轮落下时直射按露出的面积减少，与散射的比例见[低太阳的直射与散射](terrain.md#低太阳的直射与散射)。主平行光共用一张阴影图，日月换向时直射能量降至零。地平线折射和两个天体的同时投影尚未计算。
- 天空保留原月面数据与实际角直径。月光沿视线的散射取决于气溶胶柱厚、月相与夹角。天空辐照缓存含宽角散射，月盘只在可见天空里绘制。月光在云内沿月向积分。低云底部和雨雾还收到当地城市的上行光，强度由建筑覆盖、时刻和高度估计，未逐盏追迹。
- 高画质和精细体积云档沿观察射线积分。每个样点向光源投影，读取与体积云相同的风移天气网格和三维噪声，按光学厚度指数衰减。用 [Henyey–Greenstein 相函数](https://www.pbr-book.org/4ed/Volume_Scattering/Phase_Functions)近似前向散射，光束随云隙移动。光源侧只取代表高度，视线侧取 6 或 10 段，云体遮挡使用加权散射距离。未沿太阳方向逐段求解地形遮挡，急转、复杂多层云和低太阳角仍需查重影与漏光。
- 主虹按[水滴折射和一次内反射](https://www.eoas.ubc.ca/books/Practical_Meteorology/prmet102/Ch22-Optics-v102.pdf)的反太阳角分色。按[水的可见光色散](https://bingweb.binghamton.edu/~suzuki/SeniorLab_pdf/14_Physics_on_rainbow.pdf#page=8)取三档代表折射率 1.331、1.336、1.343。由偏向角的驻点求入射角，再用斯涅尔定律求出三色虹半径。只在可能出现主虹的角区取 12 段，按云下蒸发后的降水和入射、出射两程透过率加权。红在外、蓝在内，前景深度截断积分。三通道带宽为近似，未模拟副虹、干涉和彩色月虹。
- 每架飞机共享一个入射水通量采样，使用 `rain.hpp` 的质量加权落速与液态含水量。按飞机相对风速和当前表面法线计算迎雨分量，估算水膜覆盖，改变粗糙度和表层反射。速度排水项为拟合，离开雨区后无持水记忆。僚机用自身气象列与平均风。暂未模拟遮雨、附着流动和结冰，座舱玻璃沿用原有水滴与雨刷模型。

## 超分和开销

在「视听 → 画面」或「飞行时设置」中把三维渲染比例设到 100% 以下，然后选择双线性、FSR 1.0 或 FSR 2.2。默认保留原设置。[Godot 4.8 的 FSR 2.2](https://docs.godotengine.org/en/4.8/tutorials/3d/resolution_scaling.html)包含时间抗锯齿。切回原生或超采样时恢复独立 TAA 偏好。非 Forward+ 渲染器保留双线性。只缩放三维视口，二维界面与独立云缓冲区保持原分辨率策略。

当前 Godot 构建没有内置 DLSS 选项。[NVIDIA 的集成清单](https://developer.nvidia.com/rtx/streamline/get-started)要求在后处理前正确交接颜色、深度、运动矢量和抖动参数。进一步评估需要在渲染后端验证相机切换、浮动原点重置和透明云层的运动历史。当前未引入 SDK、专有二进制或帧生成。

`scale` 固定机位和天气，依次运行原生、67% 双线性、67% FSR 1.0、67% FSR 2.2、恢复原生。每组预热 28 帧再统计 120 帧。报告主视口 GPU、独立云视口和绘制间隔的中位数与第 95 百分位，单位毫秒。测试场景包括地形、城市、机场和大气，未运行飞行动力学。

## 复验范围

- 城市光污染并入后，`city_glow.gd` 的空图、镜像、时段、海拔、原点切换和遮挡对照通过。独显上的 `scattered_light.gd` 通过 190 项检查，主虹红、绿、蓝峰值依次为 42.40°、41.71°、40.70°。以独立的入射角扫描复核，每色与球形水滴模型的偏差小于 0.12°。
- 20 型已生成外形的 `rig_layers.gd` 共 649,338 项检查通过。检查包含湿膜输入、干燥清除、透明剖视和恢复原材质。737 的支柱上有独立的门板，检查改按距离网格最近的部件角色识别门板，并继续检查支柱和轮组保持不透明。检查范围不代表可驾驶机型数。
- 同步至 `581f905d` 后，在测试机上核对 420 个脚本与资源、6 个天气编号、每种天气 30 处气象列和 177 项无画面检查，均通过。原生 `atmosphere` 和本机曾超时的 `surface_loads` 两项在测试机复验通过。未完成全量 CTest 或导出包验收。

## 城市光污染接入前的本机对照

2027 年 1 月 1 日，Windows、Godot 4.8 Vulkan Forward+、RTX 4060 Laptop，高画质。以 `1fc84785` 为画面基线，比较开发提交 `8254872b`。两个工程读取相同机体和气象数据，使用同一份相机表。F‑20 月夜三张、雨中两张，1600 × 900，每张固定 24 帧。两边的姿态、位置、环境时刻、风速和相机记录逐项相同。城市光污染接入后再次核对这五个镜头，记录仍一致。

另用 1280 × 720 对照地景。对 PNG 的 8 位 sRGB 取 0.2126 R + 0.7152 G + 0.0722 B，左上角为坐标原点。下列数字只用于比较同一显示条件下的画面。

| 条件 | 取样范围 | 主线 | 开发版 |
| --- | --- | ---: | ---: |
| 月夜 `moonrise@3` | 云缘 (560, 226)，190 × 62，均值 | 31.69 | 70.08 |
| 只换日期 `moonless@3` | 同一范围，均值 | 10.10 | 7.19 |
| 雨夜 `mist@5` | 天空 (210, 130)，790 × 172，标准差 | 0.00 | 2.13 |
| 晴天 `noon` | 全帧，均值 | 143.94 | 142.45 |

同一轮开发版 `scale` 的测量如下。同时有其他编译和物理测试在运行。独立云视口的读数多帧重复，暂不用于估计总开销。

| 设置 | 主视口 GPU 中位 / P95，毫秒 | 绘制间隔中位 / P95，毫秒 |
| --- | ---: | ---: |
| 100% TAA | 8.90 / 9.97 | 10.89 / 13.30 |
| 67% 双线性 + TAA | 8.26 / 9.05 | 11.00 / 13.16 |
| 67% FSR 1.0 + TAA | 8.52 / 9.48 | 11.15 / 13.47 |
| 67% FSR 2.2 | 7.73 / 8.39 | 11.16 / 13.41 |
| 恢复 100% TAA | 9.52 / 10.15 | 10.94 / 12.93 |

这组数据只能确认 FSR 2.2 减少了主视口 GPU 用时。绘制间隔没有改善。月夜镜头的主视口中位用时从 6.25 增至 6.89 毫秒，该镜头仅统计了预热后的 14 帧。仍需独占设备做长航线复测，尤其是急转、穿云和地理原点切换。
