# 早期 FlightGear 接入与移动端移植

此页保留桌面联调时期的方案。当前原生程序使用内嵌 JSBSim，见[架构](architecture.md)和[构建方法](build.md)。

桌面联调用 [FlightGear 2024.1.8](https://www.flightgear.org/download/) 运行飞行模型和场景，AirCombat 发送操纵量、显示遥测。移动端目标是让同一套操纵输入驱动本机仿真，断网也能起飞。当前仓库提供桌面协议与桥接代码，移动端移植、机型数据和图形后端仍待实现。

## 桌面联调

先用默认 C172P 在地面检查轴向，避免把目标机型尚未完成的问题混入输入测试。安装匹配版本的 FlightGear 和数据包，将 `fgfs` 加入 PATH。在仓库根目录用 PowerShell 执行以下命令。

```powershell
New-Item -ItemType Directory -Force build/fgdata/Protocol | Out-Null
Copy-Item integrations/flightgear/aircombat.xml build/fgdata/Protocol/
fgfs --aircraft=c172p "--data=$PWD/build/fgdata" '--generic=socket,in,60,127.0.0.1,5500,udp,aircombat' '--generic=socket,out,30,127.0.0.1,5501,udp,aircombat'
```

使用启动器时，将 `--data` 设为上述 `build/fgdata` 的绝对路径，再逐行添加两条 `--generic` 参数。这样 [FlightGear 会先搜索附加目录](https://gitlab.com/flightgear/flightgear/-/blob/release/2024.1/src/Main/globals.cxx)，无需改动安装目录。协议名省略 `.xml`。

完成 [README](../README.md) 中的构建步骤后，在另一终端运行 `python tools/lab.py --flightgear`，再打开 [本机联调界面](http://127.0.0.1:8765/)。服务收到有效遥测后才发送操纵指令。

| 方向 | UDP 目标 | 按顺序传输的字段 |
| --- | --- | --- |
| AirCombat → FlightGear | `127.0.0.1:5500` | 副翼、升降舵、方向舵各为 −1 至 1，左右油门各为 0 至 1 |
| FlightGear → AirCombat | `127.0.0.1:5501` | 滚转角、俯仰角、真航向（度），海拔（英尺），校准空速（节） |

[协议文件](../integrations/flightgear/aircombat.xml)用 FlightGear 的 [Generic Protocol](https://gitlab.com/flightgear/flightgear/-/blob/release/2024.1/src/Network/generic.cxx) 映射[飞行状态属性](https://gitlab.com/flightgear/flightgear/-/blob/release/2024.1/src/FDM/flight.cxx)。每个数据报一行 ASCII，逗号分列，LF 结束。两个频率分别是 FlightGear 读取和输出的配置值。模式 1–7 属于 AirCombat 航电，无需向普通机型写入自定义属性。

**检查方法**

1. 关闭自动驾驶，排除同时写入操纵轴的手柄。以 [FlightGear 默认按键](https://gitlab.com/flightgear/fgdata/-/blob/release/2024.1/keyboard.xml) 为参照，在属性浏览器查看 `/controls/flight`。向右滚转时 `aileron` 为正，拉杆时 `elevator` 为负，踩右舵时 `rudder` 为正。单杆油门同步写入两台发动机，单发机只检查第一台。
2. 对照 `/orientation`、`/position/altitude-ft`、`/velocities/airspeed-kt` 核对仪表。停发遥测后，[桥接器](../tools/flightgear.py) 在 0.5 秒后返回空状态。UDP 没有确认机制，收到遥测也需要单独核对指令是否生效。
3. 用 `python -B tests/test_flightgear.py` 在本地回环测试收发、字段、轴向和超时。该测试无需安装模拟器。实机联调时记录模拟器版本、飞机版本和上面两项结果。

## 在手机上本地运行（设计）

1. **先移植仿真。** 固定相匹配的 FlightGear、SimGear 和数据版本。在 ARM64 工具链上试编 [SimGearCore](https://gitlab.com/flightgear/simgear/-/blob/release/2024.1/CMakeLists.txt)，使用 `SIMGEAR_HEADLESS=ON` 裁掉图形和声音依赖。这个选项只适用于 SimGear。FlightGear 的窗口、启动器和桌面渲染器留在桌面端。
2. **封装飞行力学。** 首选 FlightGear 随附的 [JSBSim 构建目标](https://gitlab.com/flightgear/flightgear/-/blob/release/2024.1/src/FDM/JSBSim/CMakeLists.txt)，隔离依赖桌面全局对象的 [JSBSim.cxx](https://gitlab.com/flightgear/flightgear/-/blob/release/2024.1/src/FDM/JSBSim/JSBSim.cxx)。插件私有的 [FGFDMExec](https://gitlab.com/flightgear/flightgear/-/blob/release/2024.1/src/FDM/JSBSim/FGFDMExec.h) 通过 `LoadModel` 加载模型，`Setdt` 设置固定步长，`RunIC` 初始化，随后每步调用 `Run`。需要补齐地面接触、风场和属性映射。上游适配层向 `SetDrCmd` 传入方向舵负值，直连时在该边界转换一次。每次仿真只由一个后端积分。
3. **验证两端一致性。** 首先在桌面与 ARM64 上离线重放相同的初始条件和按步记录的输入，核对配平、阶跃响应、爬升、失速恢复与接地曲线。保留机型、燃油、挂载、气象、步长和误差记录。UDP 仅用于交互检查。如果裁剪成本过高，可单独评估 [独立 JSBSim](https://github.com/JSBSim-Team/jsbsim) 和离线转换的 FlightGear 地景。两套 JSBSim 构建应分开验证。
4. **独立渲染。** 渲染器读取带时戳的姿态快照、[地景瓦片](terrain.md)和天气场。体积云按云底、云顶和风速生成密度场，低分辨率光线步进，深度遮挡后合成。快速转头和穿云时剔除失效历史采样。先在真机对比晴天、厚云、低空海岸的帧时、内存及持续发热，再定画质档位。降级时调整采样数和云层分辨率，保持相同的风场、能见度判定和物理步长。

## 机型与授权

[上游贡献政策](https://www.flightgear.org/about/policy/)指定 FlightGear 源码贡献为 GPL-2.0-or-later，SimGear 为 LGPL-2.0-or-later。AirCombat 自有代码采用 [GPL-3.0-or-later](../LICENSE)。导入时逐项登记来源、版本、作者、许可证、修改记录和可编辑源文件。打包时为代码、地景、模型、声音与纹理分别保留其许可及署名。

| 目标 | 已查到的候选与取舍 |
| --- | --- |
| MiG-29A | [旧版 Mig-29](https://wiki.flightgear.org/Mig-29) 使用 YASim，需复核构型和模型数据。[MiG-29_9-12](https://wiki.flightgear.org/Mikoyan-Gurevich_MiG-29) 使用 JSBSim，其页面明确提示缺少 GPLv2 授权。未核清各项许可前不分发该包。 |
| F-5E | [一个公开版本](https://github.com/FGMEMBERS-NONGPL/F-5E) 标注 CC BY-NC-SA 3.0，含非商业限制，排除出本项目发行包。[另一版发布帖](https://forum.flightgear.org/viewtopic.php?f=4&t=37416)提到两种飞行模型，仍需独立核验实际文件授权。 |

两机都按原创或另获授权安排制作。气动、推进和飞控数据要分别记录依据及有效范围，公开的机型名称不能证明模拟精度。仅由 AI 操纵的机型也执行同样的素材检查。
