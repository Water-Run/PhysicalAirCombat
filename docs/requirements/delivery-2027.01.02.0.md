[手册](../README.md)　/　[试飞说明](../2027.01.02.0.md)　/　[上版实测](delivery-2027.01.01.1.md)　/　[原始清单](inputs.md)

# 2027.01.02.0　交付核对与未完项

本版从 main 导出，提交号见程序目录的 `commit.txt`。更早的目录没有改动。改动和全部提交见[版本说明](../2027.01.02.0.md)。

## 放进本版

| 编号 | 改动 | 证据 |
| --- | --- | --- |
| U1276、U1277、U1196、U1224、U1265 | 水上迫降与机体断裂 | `hull_loads`、`hull_sizing`、`ditching`、`water_spray`、`water_afloat`，见[机身与水](../hull-and-water.md) |
| U1295、U1235、U1254 | 活动件气动、A320 与 A340 法则、AI 起降 | `airline_law`、`ailerons`、`ai_approach`，见[物理世界](../physical-world.md) |
| U1300、U958 | 步率一致性第一批 | `time_steps`，见[步率](../time-steps.md) |
| U211、U1216、U1238 | 机翼、机身供油与转输 | `body_supply` 等，见[翼内供油](../wing-feed.md) |
| U1186、U1190、U1193、U1214、U1231 | 活动面、机内设备、外形 | 20 型外形与相交检查，见[模型核对](../model-verification.md) |
| U1188、U1189、U1219 至 U1221 | 台海扩图第 1 期与岸线 | `region_survey`、`runway_strips`，见[岸线](../coast.md) |
| U1310 | 距离牌、近灯支架、风向袋及易折碰撞 | `frangible`、`airfield_fittings`，见[近灯](../approach-lights.md) |
| U1305 至 U1309 | 武备与特效 | 由军械专项复验，见[配弹、蒙皮和展台](armament-integration.md) |
| U1304 | 窗口边框 | 见下方成品检查 |

## 合入时改过的判据

- `interface`：未爆试件和横向射击的预期改回换截面以前的结果，穿出一例由 60 m/s 改为 120 m/s。原因是 F‑20 曾临时用圆筒机身，现在用实测截面。能量与质量核算没有减少，见[复核记录](hull-armament-review.md)。

## 成品检查

| 检查 | 结果 |
| --- | --- |
| 完整 CTest | 131/131，M4 Max |
| 画面检查 | `approach_racks`、`wind_cones`、`fittings`、`water_spray`、`axis_law` 五项通过，M4 Max |
| 导出 | 76 个场景，导入与导出 0 错误。`aircombat.dll` 在 Windows 11 上编译 |
| 成品运行 | 在 Windows 11、RTX 4060 Laptop 上用包内程序和隔离存档跑过 `workflow`、`missions`、`eagle`、`trial-4`、`J-12`、`MiG-29A`，6 项全过 |
| 窗口（U1304） | `tools/window_state.ps1` 在成品上通过：启动、菜单、还原、再次最大化、退出全屏五种状态都由系统绘制边框 |
| 包内清单 | 14,636 个文件，6.99 GB（6.51 GiB）。地图只有台湾海峡，7 型可驾驶 |
| 没有做 | 成品里没有逐项试飞水上迫降和易折碰撞，这两项由原生测试和画面检查覆盖。没有测帧率 |

第一次装配又报出 `main.tscn` 的脚本编号不一致。原因是场景文件没写编号，导出缓存沿用旧值。`4451b408` 把编号写进场景后重新导出，不再出现。

## 没有放进本版

- F‑15C 推力线、机翼高度与挂点上移，重心高度一项（U1099）。
- B‑52H 分侧供油和全机队抽油检查（U1238）。
- 断口阻力，机身截面依次断开（U1295、U1300）。
- 树林闪动（U1222）、岸浪（U1223）。
- 扩图第 2、3 期和旧图幅五级道路（U1189）。
- 歼轰‑7A、747、C‑17、C909、F‑16A 和高加索地图。
