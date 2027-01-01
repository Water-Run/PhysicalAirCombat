# 在别的电脑上跑重活

用户正在用这台电脑、别处又有合适的算力时，编译、CTest、烘焙、Godot 测试和渲染用 `tools/remote.py` 交给别的电脑，免得卡住。用户只是在等测试结果时，直接在本机跑也可以。它只需要 Python 标准库和 SSH，在 Windows、macOS、Linux 上用法相同。

## 用法

```
python tools/remote.py test                       完整 CTest
python tools/remote.py test -R control_feel       只跑匹配的几项
python tools/remote.py build world_checks         只编译指定目标
python tools/remote.py run -- ./build/world_checks . formation
python tools/remote.py run --get build/out -- python tools/tank_bays.py check J-10A --out build/out
python tools/remote.py run --get 结果目录 -- node tools/bake.mjs J-7G
python tools/remote.py godot -- --headless -s res://tests/interface.gd
python tools/remote.py godot --get build/pictures -- -s res://tests/interface.gd
python tools/remote.py status                     看对方的负载、内存和硬盘
python tools/remote.py clean                      这条线做完后删掉镜像
```

每次运行先把有变化的源文件传过去，包括没有提交的新文件。`local/` 下的私有材料和 `data/city/` 不传。命令在镜像的根目录执行，退出码原样返回。`--get` 只取回写明的路径。

## 设置

设置写在 `local/remote.json`，不提交。每个工作树可以有自己的一份，没有时用主工作树的。字段说明见 `tools/remote.py` 开头。不要把设备名、账号和地址写进仓库。

## 约定

- 一条线固定用一台电脑，不抢别人的。并行数由设置里的 `jobs` 决定，不要在命令里另外加大。
- 对方内存不足时会等待，硬盘少于 20 GB 时不启动。
- 跑完就清理：不再需要的图片、日志和中间文件随手删，整条线做完执行 `clean`。三天前的图片和日志、一周没用过的镜像会自动清掉。
- 有人在用的电脑和跑着模型服务的电脑不拿来编译或渲染。
- 对方要事先装好 `~/pac-work/tools`（Python、CMake、Ninja、Node、Godot）。城市数据按版本放在 `~/pac-work/city/版本号`，版本号是 `git rev-parse HEAD:data/city` 的前 12 位，工具会自动取对应的一份，没有时会提示并用最近的一份。正在改城市数据的那条线在镜像里建一个空文件 `data/city.own`，自己的数据就不会被换掉。

## 只能在 Windows 上做的

Windows 打包、独显上的实机画面与帧时间。这两项先在交接文档的“留言”里说明，一次只做一项，做完立即退出。
