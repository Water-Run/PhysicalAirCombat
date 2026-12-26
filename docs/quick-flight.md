# AirCombat 飞行速查

在 Windows 解压完整目录，运行 AirCombat.exe。请将 AirCombat.pck、aircombat.dll 和 data 文件夹保留在程序旁。Linux 使用 AirCombat.x86_64。macOS 版本包含 Intel 和 Apple Silicon 架构。开发构建未使用商业发行签名。

## 第一次飞行

选择 F-20 或 MiG-29A。默认起降机场为福州义序，跑道 08 / 26。想先看飞行效果可选择自由飞行。希望体验启动时选择冷舱启动。

1. 按 Home 启动。也可使用 Y 接通电源、K 关闭座舱盖，再用 Shift + 1 和 Shift + 2 分别启动发动机。F-20 只有左侧的第一个发动机通道。启动时保持油门慢车，等转速、发电机和液压稳定。
2. 按 F 选择起飞襟翼，按 H 释放驻车。Page Up / Page Down 连续调节油门。0、8、9 分别为慢车、军推、全加力。V 施加轮刹。
3. A / D 控制滚转，S 向后拉杆，W 向前推杆，Q / E 控制方向舵。离地后 G 收轮，按 F 循环至收襟翼。B 切换减速板。U 切换增稳，L 保持当前高度和航向。
4. 按住鼠标右键拖动观察，滚轮缩放，T 回中。F1 至 F5 依次选择驾驶舱、尾随、环视、飞越、仪表特写。F6 切换可见友机或其他可见飞机。F8 截图，F9 隐藏辅助界面，F10 导航地图，F11 全屏，F12 操纵轴。Esc 打开飞行菜单。

## 模拟训练

反斜杠打开可选控制面板。1 至 7 选择导航、对空搜索、垂直扫描、轴向截获、头盔指向、导引头和对地训练。F-20 没有头盔指向模式。R 切换雷达，Tab 循环航迹，Enter 请求锁定，C 循环挂载和机炮，M 切换总保险，空格按住发射。Z / X 释放训练干扰物。N 切换航点，I 返航。Ctrl + 1 / 2 使用对应灭火瓶，Ctrl + J 抛弃外挂，Ctrl + E 弹射。

控制器使用左摇杆飞行、右摇杆环视、左右肩键控制方向舵、十字键上下调油门、LT 刹车、RT 发射。触屏用户可在设置里启用陀螺仪和触屏控制面板。右侧摇杆可覆盖倾斜操纵。

## 范围与署名

本程序是持续开发的模拟游戏。航空器参数、地景、损伤材料、座舱与武器均有估算或训练化简化，不能用于实机训练或导航。福州地景含估算楼高和程序化补景，义序采用历史场景。

- 飞行动力学采用 FlightGear 2024.1 源码中的 JSBSim。项目软件按 GPL-3.0-or-later 分发。
- 渲染使用 [Godot Engine](https://godotengine.org/license/)，字体使用 IBM Plex 与 Noto Sans SC，图标来自 IBM Carbon。详细条款见随附许可文件。
- 地图数据来自 [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)，福州衍生数据库适用 ODbL 1.0。
- © ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium，CC BY 4.0。
- 高程来自 Mapzen Terrain Tiles，含 NOAA ETOPO1、USGS GMTED2010 与 SRTM。跑道资料参考 OurAirports。地景数据的单独署名见 data 各子目录。
