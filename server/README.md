# 本机联机房间和外部驾驶接口

房间在服务端推进物理。客户端通过 WebSocket 接收当前座位的快照。单机内置智能体和 [MCP 控制台](../docs/console.md)使用另一套本机入口，不需要启动这个房间。

## 启动

在仓库根目录构建 `aircombat_host`，安装 `server/requirements.txt`，再运行下面的示例。按本机构建目录替换动态库路径。

```sh
python server/main.py --library build/libaircombat_host.dll --aircraft J-7G --players 2 --weather 0 --scenario 0 --paused
```

默认地址是 `ws://127.0.0.1:8777`。首次启动在 `local/server/` 生成 `roles.json`。客户端从联机大厅填写地址、呼号、对应角色的密钥和座位。不要共享整个密钥文件或本地审计记录。非本机监听需使用 WSS。

房间依据已加载的物理库读取玩家座位和新局步率。选型时同时核对[机队清单](../docs/requirements/aircraft.md)和客户端实际装入的座舱资源。天气编号是[天气清单](../native/weather.json)里的行号，从 0 开始，`--help` 会列出编号和名称。服务以实际座位的发动机数量检查左、右发操作。

| 角色 | 可执行操作 |
| --- | --- |
| `pilot` | 操纵玩家座位，可接过 `agent` 正在驾驶的座位 |
| `agent` | 操纵空闲的玩家座位，可预订未来物理步的输入 |
| `watch` | 观察，不能申请驾驶 |
| `brain` | 只接收分配给该 AI 座位的仪表状态，按观测步号提交有限时长的高层意图 |
| `director` | 暂停、按步推进、重置、切换观察机位、取得或交还驾驶权 |

## 预约输入和检查反馈

在暂停的本机测试房间、空闲的 0 号座位上运行。程序只读取本地角色文件，不打印密钥。

```python
import asyncio
import json
from pathlib import Path
from server.agent import Client

async def test_controls():
    roles = json.loads(Path("local/server/roles.json").read_text("utf-8"))
    url = "ws://127.0.0.1:8777"
    director = await Client.open(url, roles["director"], role="director")
    try:
        pilot = await Client.open(url, roles["agent"], slot=0)
        try:
            tick = (await pilot.call("observe"))["tick"]
            ack = await pilot.schedule([
                {"at": tick + 1, "axes": {"throttle": 0.55, "roll": 0.1}},
                {"at": tick + 17, "axes": {"throttle": 0.55, "roll": 0.0}},
            ])
            await director.call("step", steps=18)
            frame = await pilot.call("observe")
            assert frame["appliedSeq"] == ack["seq"]
            assert frame["appliedAt"] == tick + 17
            print(frame["tick"], frame["state"]["throttle"], frame["state"]["axes"])
        finally:
            await pilot.close()
    finally:
        await director.close()

asyncio.run(test_controls())
```

- `input(..., at=N)` 在第 N 步的边界提交，操纵响应从下一个求解步开始。省略 `at` 则立即送给当前求解器。单批 `schedule` 接受严格递增的未来步号。批次内有无效或已占用的步号时整批不排队。上限由握手的 `maxBatch` 和 `inputWindowTicks` 给出，当前为 64 条、未来 2 秒。
- 快照的 `ack` 表示最近接受的序号。`appliedSeq` 和 `appliedAt` 表示实际送给物理内核的最近一项及其步号。同批输入共享序号。油门、舵面和机体姿态仍应读实际快照。
- 连续半秒仿真时间未更新操纵时，释放杆、刹车和扳机，保留油门。杆量按模拟器自身的滤波回中。外部 `agent` 连续 5 秒未续期会交还座位。仅需续期时可以调用空的 `await pilot.input()`，它不会延长旧杆量。暂停且没有推进物理步时，两个计时都不消耗。真人座位不会因为查看暂停面板而被自动收走。
- 接管、断开、交还或重置会清除原驾驶者的未来输入。原 `pilot` 或 `agent` 可在观察当前房间后调用 `await pilot.claim()` 重新申请。不能用已失效的旧局输入直接控制新局。
- Python 客户端按请求编号区分回复、重置通知和取消后迟到的消息。长步进分段计算，允许查询和心跳。收到 `progress` 只说明仍在计算，以最后一条快照为准。计算中途不接受另一条相冲突的写操作。

## 本机测试

`python tests/test_room.py` 覆盖预约输入、接管、超时、重置、异步应答和意图接口。`python tests/test_native_room.py <Godot 可执行文件路径>` 用无窗口原生连接器验证真实的接管过程。两个测试都使用本机临时端口和临时角色。若库不在默认构建目录，可用环境变量 `PAC_TEST_HOST` 指定 `aircombat_host` 的路径。
