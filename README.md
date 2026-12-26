# AirCombat

面向手机和平板的拟真空战模拟器，以 FlightGear 为基础。采用不可点击的精细座舱，保留飞行力学、动力、航电和任务系统的深度。通过陀螺仪、触摸操纵和可收起的七键模式面板控制飞机。

首批地图覆盖**福建全境、台湾全境与台湾海峡**。首批玩家机型为 **MiG-29A、F-5E**，另有一组玩家不可接管的 AI 飞机。

**当前阶段为立项与操控原型。** 已有可运行的 C++ 控制器、机型注册、横屏操作界面、海峡地景索引工具和 FlightGear 双向联调协议。两架目标飞机的飞行模型与座舱、真实地景、作战仿真、AI 行为和手机原生安装包仍在规划中。

![操控预览，使用虚构山岛和固定参考仪表](docs/preview.png)

## 阅读项目

| 文档 | 解决的问题 |
| --- | --- |
| [项目立项稿](docs/project.md) | 首发范围、七键模式、拟真度、性能目标与开发顺序 |
| [架构与插件](docs/architecture.md) | 现有代码边界、如何注册飞机、移动端本地仿真循环 |
| [FlightGear 接入](docs/flightgear.md) | 桌面联调、属性映射、ARM64 移植路线和机型授权 |
| [海峡地景](docs/terrain.md) | 覆盖边界、离线清单、地形精度和分包方案 |

## 运行操控原型

准备 C++20 编译器、CMake 3.20+、Ninja、Python 3.10+。安装 Node.js 20+ 可一并运行设备姿态测试。所有依赖均使用标准库，不需要下载飞机、地图或 npm 包。在项目根目录执行以下命令。

```sh
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
ctest --test-dir build --output-on-failure
python tools/lab.py
```

用浏览器打开 [http://127.0.0.1:8765/](http://127.0.0.1:8765/)。关闭服务可按 Ctrl+C。服务默认只监听本机，支持 `--port` 和 `--binary` 指定端口与可执行文件。一次只有一个页面能接管输入。

| 操作 | 手机或鼠标 | 键盘 |
| --- | --- | --- |
| 滚转、俯仰 | 倾斜设备，或拖动右下摇杆，向下拉杆抬头 | 方向键 |
| 油门 | 左侧纵向推杆，松手保持 | W / S |
| 方向舵 | 底部横向滑条，松手回中 | A / D |
| 校准 | 启用陀螺仪后，以舒适握姿点回中键 | C |
| 主模式 | 依次为导航、对空搜索、垂直扫描、轴向截获、头盔指向、导引头、对地 | 1–7 |
| 显示或收起面板 | 模式栏右侧按钮 | M |

**本地预览**直接用杆量演示视野变化，空速与高度是固定样值。WebGL 2 在启动时对三维云密度场进行光线步进，缓存云层全景，随后按姿态重投影。海面反光实时变化，山岛为程序生成。此版本只能转动视角，不能在云中穿行。

**FlightGear 联调**按[接入步骤](docs/flightgear.md)启动桌面模拟器及 `python tools/lab.py --flightgear`。接收到遥测后，HUD 使用模拟器的姿态、航向、空速与高度，操纵量回传给模拟器。联调模式初始油门为零。左上角菜单只切换面板能力，实际飞机由 FlightGear 选择。预览外景仍为固定观察点，真实地景请看模拟器窗口。

### 用 Android 手机试手感

在电脑上运行服务，关闭电脑的操控页面。将已启用 USB 调试的手机连接到开发机，按 [Android 的端口反向转发说明](https://developer.android.com/develop/ui/views/layout/webapps/access-local-server)执行以下命令。

```sh
adb reverse tcp:8765 tcp:8765
```

手机浏览器打开 [http://localhost:8765/](http://localhost:8765/)，横握设备后点“陀螺仪”并允许读取[设备姿态](https://developer.mozilla.org/en-US/docs/Web/API/Window/deviceorientation_event)。压低右侧应向右滚转，上沿向自己带起应抬头。没有姿态读数时可用摇杆。结束后执行 `adb reverse --remove tcp:8765`。

## 地景与独立构建

生成覆盖 80 个整度分块、2,880 个 SimGear bucket 的候选清单。该命令离线执行，仅计算地景索引。

```sh
python tools/plan_terrain.py --output build/strait-manifest.json
```

只编译核心和首批静态机型插件时，可关闭桌面联调程序和测试。

```sh
cmake -S . -B build-core -G Ninja -DAIRCOMBAT_BUILD_LAB=OFF -DBUILD_TESTING=OFF
cmake --build build-core
```

## 许可

AirCombat 原创代码与随仓原创内容采用 [GNU GPL 第 3 版或任何更新版本](LICENSE)（`GPL-3.0-or-later`）。项目独立开发，仓库未打包 FlightGear、第三方机模、地景或商业模拟器资源。后续导入的代码和数据按各自许可逐项核验并保留署名。
