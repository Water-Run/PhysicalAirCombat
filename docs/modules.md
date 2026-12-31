[项目首页](../README.md)　/　[飞行与模拟](README.md)　/　组件与启动器

# 组件与启动器

机模和地景都是组件。启动器列出它们，决定哪些参与模拟，并负责导入和卸载。程序启动先到启动器，至少启用一个地景和一架可驾驶的机模后才能进入模拟器。对应 U1157、U1158。

| 位置 | 作用 |
| --- | --- |
| [`native/components/registry.gd`](../native/components/registry.gd) | 登记层。扫描文件，给出三种状态，向模拟器提供机型和地图路径。不引用任何界面。 |
| [`native/components/package.gd`](../native/components/package.gd) | 安装、更新、校验、卸载和中断后的恢复。 |
| [`native/components/source.gd`](../native/components/source.gd) | 来源接口。现有文件夹与 zip 两种实现。 |
| [`native/components/inspect.gd`](../native/components/inspect.gd) | 不加载模型文件，只读结构，拦下脚本和名单外的内容。 |
| [`native/components/known/`](../native/components/known/) | 程序认识的组件目录。每个组件一份清单。 |
| [`native/launcher/`](../native/launcher/) | 启动器界面。模拟器只知道它的场景路径。 |
| [`tools/component_pack.py`](../tools/component_pack.py) | 从仓库资产生成组件包。 |

## 三种状态

| 状态 | 条件 |
| --- | --- |
| 未安装 | 必需文件缺失、大小不符、清单损坏，或模型文件含有不允许的内容。界面写明原因。 |
| 未开启 | 文件齐全，用户没有启用，或程序版本、飞行参数、依赖不满足。后一种情况写明原因，不能打开。 |
| 启用 | 文件齐全，条件满足，用户没有停用。 |

状态每次启动都按实际文件重新判断，配置里写着启用而文件不在时显示未安装。选择保存在 `user://components.cfg`，只记录用户改过的组件。没有记录的随附组件默认启用，因此老用户升级后可以直接进入。新导入的组件默认未开启，更新或重新导入保持原来的选择。

城市分页有上万个文件，启动时只核对文件名，大小与摘要在导入和点击“校验文件”时核对。模型文件每次大小或修改时间改变后重新扫描，结果记在 `user://component-seals.json`。

## 进入条件

需要一个启用的地景，以及一架启用且带驾驶席的机模。只有 AI 机时不能开局，启动器会单独说明。模拟器自己也做同样的检查，绕过启动器直接打开时显示缺少的类别，并提供打开启动器的按钮。

带参数启动不经过启动器，`godot --path native -- --qa` 等入口与原来相同。只有 `--windowed`、`--mobile`、`--offline` 不影响停留，`--launcher` 强制停留。`--qa` 不读取用户的启用选择，始终使用全部已安装组件。

## 安装位置与优先顺序

随程序提供的组件留在原处，可以停用，不能卸载。导入的组件写到第一个可写的位置。

1. 程序旁的 `components/`，前提是这个目录已经存在且可写。
2. `user://components`。

同一组件有多份时依次比较三项。文件完整的优先于残缺的。版本高的优先。版本相同时 `user://` 优先于程序目录，程序目录优先于随附版本。所以导入的同版本组件会盖过随附版本，卸载后随附版本重新生效。

## 组件包

包是 zip、若干个各自完整的 zip 分卷，或普通文件夹。根目录有 `component.json`。

```json
{
  "format": 1,
  "kind": "aircraft",
  "id": "F-20",
  "name": {"zh_CN": "F-20 虎鲨", "en": "F-20 Tigershark"},
  "version": "2026.12.30.3",
  "core": {"min": "2026.12.30.3", "max": ""},
  "seat": "pilot",
  "requires": {"profile": "F-20"},
  "roles": {"exterior": "F-20.scn", "plan": "F-20.plan.res", "cockpit": "F-20.pit.scn"},
  "licenses": ["NOTICE.txt", "LICENSE.txt"],
  "bytes": 31589883,
  "files": [
    {"path": "F-20.plan.res", "bytes": 11910, "sha256": "cf6af6241ec064545894874faecb78d2fd2dbbfd793fb05051cbef398b5b1491"}
  ]
}
```

| 字段 | 含义 |
| --- | --- |
| `format` | 清单格式版本。不认识的版本直接拒绝。 |
| `version` | 组件版本，点分数字，逐段比较。 |
| `core` | 可用的程序版本范围，`max` 为空表示不设上限。 |
| `seat` | `pilot` 或 `ai`。可驾驶名单由 U1134、U1138 等反馈决定，修改前需用户同意，[测试](../native/tests/components.gd)逐一核对。 |
| `requires` | 核心里必须有的飞行参数，以及依赖的其他组件。 |
| `roles` | 模拟器按用途取文件，不按文件名猜。地景使用 `about`、`terrain`、`airfields`、`preview`。 |
| `licenses` | 随包的许可与署名文件，不能为空。 |
| `bytes`、`files` | 展开后总大小，以及每个文件的大小与 SHA‑256（上例只列出一项）。清单以外的文件会使导入失败。 |
| `volumes` | 分卷文件名。每一卷都带同一份清单，选任意一卷即可。 |

压缩后的大小和各卷摘要无法写进包自身，由打包脚本写在旁边的 `*.release.json`。

### 打包

```sh
local/py/bin/python tools/component_pack.py aircraft/F-20
local/py/bin/python tools/component_pack.py landscape/strait
local/py/bin/python tools/component_pack.py --aircraft --folder
local/py/bin/python tools/component_pack.py --check out/components/F-20-2026.12.30.3.zip
```

默认输出到 `out/components`，单卷上限 1500 MB，可用 `--volume-mb` 调整。新增组件时先在 `native/components/known/<类别>/` 加清单。

### 导入

1. 读清单，检查格式、路径、文件类型、许可、程序版本和依赖。
2. 界面列出名称、版本、展开后与包的大小、安装位置，以及会替换哪个版本。用户确认后才开始。
3. 检查磁盘空间，把文件写到同一磁盘的 `.incoming`，边写边核对大小与摘要，进度按已写字节计算。
4. 扫描模型文件。
5. 旧版移到 `.previous`，新版整体改名就位，再删除旧版。

任何一步失败或取消都会删掉暂存文件，原有版本不变。改名途中断电时，下次启动从 `.previous` 恢复。卸载需要二次确认，只删除清单列出的文件，目录里的其他文件移到 `.kept`。

## 边界

**飞行参数、机型登记和跑道表仍编译在核心里。** 组件能替换或移除已有机型的外形、座舱、涂装和已有地景的数据，不能带来核心不认识的新机型，也不能带来新的跑道。清单用 `requires.profile` 写明这一点，核心没有对应参数时组件不能启用。

编译进核心的内容来自 `data/` 下的表，由 `tools/aircraft.py` 生成到 `src/aircraft/*.inc`（约 2200 行）和 `src/runways.inc`。C++ 里另有约 110 处按型号名书写的判断，分布在 16 个文件，以挂载、逃生、水动力和系统最多。彻底解开分三步。

1. 把生成的表改为启动时读取的数据文件，现有 `.inc` 作为对照，要求逐项相等，全部回归结果逐位不变。
2. 把按型号名书写的判断改成参数字段，每改一个文件跑一次全量回归。
3. 跑道表随地景加载，核心允许在一次运行中更换地景。

第一步能让新机型沿用现有系统类型，第二步完成后新机型才不需要改代码。

其他已知限制如下。

- 同时启用多个地景时使用排在最前的一个，模拟器内没有切换入口。
- 更换地景后需要重新启动程序。航图与机场资料在进程内有缓存。
- 清单损坏的残留目录不能在界面里卸载，重新导入同一组件会替换它。
- 桌面发布包仍内置全部机模。组件可以停用，发布包体积没有变小。
- 地景的二进制文件只校验摘要和大小，读取代码没有做过恶意输入的模糊测试。
- 手册、配置和对手列表只列出启用的机型。旧录像里有未启用的机型时返回主页并点名说明，不播放剩余部分。

## 验证

```sh
godot --headless --path native -s res://tests/components.gd
godot --path native -s res://tests/launcher_review.gd -- /绝对路径/截图目录 /绝对路径/F-20-版本.zip
WALK_OUT=/绝对路径/前缀 WALK_AIRCRAFT=J-10A godot --path native -s res://tests/launcher_walk.gd -- --windowed --offline
```

第一项不开窗口，覆盖状态、进入条件、导入拒绝、中断恢复、卸载和驾驶席名单。第二项输出各尺寸、语言和状态的截图，并报告放不下的文字。第三项用键盘从启动器进入主页和一次飞行，移走组件后用 `WALK_ABSENT`、`WALK_BLOCKED` 核对。移除组件请在工程副本里做。
