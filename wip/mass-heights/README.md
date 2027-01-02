# 空机重心高度由部件质量和高度求出（U1099、U1186、U1276），未合

底座：4451b408 之后的 7d336642。用法：`git apply --3way wip/mass-heights/change.patch`。

已写：重心高度、气动力与起落架阻力的作用高度，挂点承载按站位允许的最大质量和过载计算。F‑15C 重心会抬高约 0.2 米，抬轮随之提前。

未过：`encounters` 里断油发动机停车一处。

接着做：主线后来改了 F‑15C、F‑2A 和各型板厚。补丁里没有 `src/aircraft/specs.inc`，套用后按 `tools/fleet.py` 和 `hull_sizing` 重新生成，板厚跑到不再变化，再跑完整测试。
