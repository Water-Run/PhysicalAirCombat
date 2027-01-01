# 日月、云隙光与雨中的蒙皮

本页记录视觉专项的开发版。DCS 的[体积天气白皮书](https://www.digitalcombatsimulator.com/upload/medialibrary/4be/i4yclzs5ict5bkd1pe4bxrz0zqz1dffz/Volumetric_Weather_White_Paper.pdf)和[雾效说明](https://www.digitalcombatsimulator.com/en/news/2024-11-15/)用作对照。优先看月夜的云顶和云底能否分辨、月盘过云时的明暗、城灯照亮云雾的范围和雨区内外的远近层次。没有引入外部模拟器的素材。亮度按本项目的线性颜色和曝光拟合，未标定绝对照度。

## 复拍月夜

福州上空 720 米，当地 21:18，视线朝东偏北，垂直视场角 48°。保持天气种子和机位不动，先换日期，再单独换云图。用[实飞镜头](../tools/optics_stills.json)检查机身、航灯、机翼遮挡与背景的相互关系。生成图片留在本机的 `build/pictures/optics` 和 `build/captures`。

```powershell
godot --path native -s res://tests/scattered_light.gd
godot --path native -s res://tests/optics_views.gd -- 2 night moonrise@3 moonless@3 moonrise@7 harbour@4 mist@5 moonlit@2 moon
godot --path native -s res://tests/optics_views.gd -- 2 day noon sunset low@7 top rain shower@1 scale
$shots = (Resolve-Path tools/optics_stills.json).Path
godot --path native -s res://tests/flight_stills.gd -- $shots moon optics 1600 2 24
godot --path native -s res://tests/flight_stills.gd -- $shots rain optics 1600 2 24
```

## 画面从哪里来

- 日月方位、月距、照亮比例和朝向由 `ephemeris.gd` 提供。直射光按 [Kasten–Young 相对气团质量](https://pvlib-python.readthedocs.io/en/stable/_modules/pvlib/atmosphere.html)与指数大气衰减。用几何高度角近似视高度角，分子和气溶胶的尺度高度及三通道系数为拟合值。太阳接近地平线时，蓝光先减弱。主平行光共用一张阴影图，日月换向时直射能量降至零。地平线折射和两个天体的同时投影尚未计算。
- 天空保留原月面数据与实际角直径。月光沿视线的散射取决于气溶胶柱厚、月相与夹角。天空辐照缓存含宽角散射，月盘只在可见天空里绘制。月光在云内沿月向积分。低云底部和雨雾还收到当地城市的上行光，强度由建筑覆盖、时刻和高度估计，未逐盏追迹。
- 高画质和精细体积云档沿观察射线积分。每个样点向光源投影，读取与体积云相同的风移天气网格和三维噪声，按光学厚度指数衰减。用 [Henyey–Greenstein 相函数](https://www.pbr-book.org/4ed/Volume_Scattering/Phase_Functions)近似前向散射，光束随云隙移动。光源侧只取代表高度，视线侧取 6 或 10 段，云体遮挡使用加权散射距离。未沿太阳方向逐段求解地形遮挡，急转、复杂多层云和低太阳角仍需查重影与漏光。
- 主虹按[水滴折射和一次内反射](https://www.eoas.ubc.ca/books/Practical_Meteorology/prmet102/Ch22-Optics-v102.pdf)的反太阳角分色。只在可能出现主虹的角区取 12 段，按云下蒸发后的降水和入射、出射两程透过率加权。红在外、蓝在内，前景深度截断积分。三通道带宽为近似，未模拟副虹、干涉和彩色月虹。
- 每架飞机共享一个入射水通量采样，使用 `rain.hpp` 的质量加权落速与液态含水量。按飞机相对风速和当前表面法线计算迎雨分量，估算水膜覆盖，改变粗糙度和表层反射。速度排水项为拟合，离开雨区后无持水记忆。僚机用自身气象列与平均风。暂未模拟遮雨、附着流动和结冰，座舱玻璃沿用原有水滴与雨刷模型。

## 超分和开销

在「视听 → 画面」或「飞行时设置」中把三维渲染比例设到 100% 以下，然后选择双线性、FSR 1.0 或 FSR 2.2。默认保留原设置。[Godot 4.8 的 FSR 2.2](https://docs.godotengine.org/en/4.8/tutorials/3d/resolution_scaling.html)包含时间抗锯齿。切回原生或超采样时恢复独立 TAA 偏好。非 Forward+ 渲染器保留双线性。只缩放三维视口，二维界面与独立云缓冲区保持原分辨率策略。

当前 Godot 构建没有内置 DLSS 选项。[NVIDIA 的集成清单](https://developer.nvidia.com/rtx/streamline/get-started)要求在后处理前正确交接颜色、深度、运动矢量和抖动参数。进一步评估需要在渲染后端验证相机切换、浮动原点重置和透明云层的运动历史。当前未引入 SDK、专有二进制或帧生成。

`scale` 固定机位和天气，依次运行原生、67% 双线性、67% FSR 1.0、67% FSR 2.2、恢复原生。每组预热 28 帧再统计 120 帧。报告主视口 GPU、独立云视口和绘制间隔的中位数与第 95 百分位，单位毫秒。测试场景包括地形、城市、机场和大气，未运行飞行动力学。
