# U790、U915、U961 本地多机任务

## 启动

在原任务的 `config` 增加 `participants` 数组。数组顺序就是从 0 开始的席位号。首架的机型和装备是任务兼容字段的来源。未提供数组时沿用原有单人、编队和联机配置。自定义队伍仅用于本地空中任务，`players` 省略或为 1，`sandbox` 关闭。

三架 AI 编队可以使用下面的配置。第 0 架是编队长机，观察者不额外占用飞机。

```json
{
  "scenario": 4,
  "aircraft": "F-15C",
  "participants": [
    {"aircraft": "F-15C", "team": 0, "control": 1, "loadout": 3},
    {"aircraft": "F-20", "team": 0, "control": 1, "loadout": 0},
    {"aircraft": "MiG-29A", "team": 0, "control": 1, "loadout": 3}
  ]
}
```

下面的本地双队配置有四架 AI。将首架的 `control` 改为 0，可从驾驶席加入。

```json
{
  "scenario": 8,
  "aircraft": "F-15C",
  "participants": [
    {"aircraft": "F-15C", "team": 0, "control": 1, "loadout": 3, "fuel": 0.55},
    {"aircraft": "F-20", "team": 0, "control": 1, "loadout": 0},
    {"aircraft": "MiG-29A", "team": 1, "control": 1, "loadout": 3},
    {"aircraft": "J-7G", "team": 1, "control": 1, "loadout": 1}
  ]
}
```

## 约束与位置

| 项目 | 约定 |
| --- | --- |
| 数量和阵营 | 2 至 8 架，首架为 0 队。场景 4 同队，场景 5、8、9、10、11 必须同时有 0 队与 1 队。 |
| 机型和控制权 | 使用现有机型编号。场景 9、10、11 保留原有客机与运输机限制。0 为本地玩家，仅首架且要有可用驾驶席。1 为 AI，也是省略时的默认值。2 留给原联机协议。 |
| 燃油 | 每架有自己的 `fuel` 和 `externalFuel`，范围均为 0 至 1，默认分别为 0.75 和 1。 |
| 装备 | `loadout` 沿用 0 至 3，默认 0。每架可独立提供 `stations`、`centerTank` 和 `wingTanks`，复用该机型原有的兼容性检查。重复选同一机型也不会共享油箱或挂架。 |
| 起点 | 场景 4 和 8 的自定义编组可用已有 `airStart`，包括地图坐标。各队的第一架是本队长机。长机的偏移从原场景给出的队伍起点计算，僚机从本队长机计算。 |
| 水平偏移 | 本队航向右侧为 `rightM` 正向，后方为 `trailM` 正向。两个量均为 −12500 至 12500 m。 |
| 高差和速度 | `upM` 向上为正，−3000 至 3000 m。`speedMps` 为初始真空速，105 至 405 m/s。省略时沿用场景和机型的初始速度规则。 |
| 自动布置 | 僚机未指定的轴按队内次序分列。开局检查每架的起点、地形净空和机体相交。明确给出的重叠起点会被拒绝。AI 跟随接收到的长机状态，不能保证任意初始速度、队形与偏移都能长期保持。 |

## 观察与回放

自定义任务帧有 `allAI`。每架的 `own` 或 `peers` 记录原有的 `slot`、`team`、`id`，另含 `control`、`loadout` 与 `leader`，本队长机的 `leader` 是 −1。以 `mounts` 和油量字段核对实际装载。

全 AI 时原有 `frame` 请求只推进模拟，忽略附带的轴和按键。`input` 不能操纵 AI。通过 `slot` 可改变读数来源，`observe` 不推进时钟。全 AI 时观察者能读到所有席位，混合局可显式请求 `director=true`。双队任务按两队剩余参赛状态结算，首架损失不会令尚有同队飞机的对局提前结束。

运行 `ctest --test-dir build -R local_participants --output-on-failure` 验证六个场景、八架交错编队、AI 专用首架、地图偏移、同型号各自换装、观察对象切换、非法配置拒绝及旧联网预设。另将串行读取与原生并行录制包逐字段比较，包括跟随第 2 架时四个席位的材料场顺序。输入复算时要保留原数组次序和各成员的整数编号。
