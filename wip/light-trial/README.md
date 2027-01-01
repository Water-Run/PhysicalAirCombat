# 陆地环境光样片（U052），待用户选定效果

用法：`git apply --3way wip/light-trial/change.patch`。`native/atmosphere.gd` 和 `skydome.gdshader` 与主线有冲突，要手工对齐。

地表反射率取六景哨兵二号 L2A 在游戏地类图纯净格上的中位数。
LIGHT_TRIAL=0 为现状，1 只换颜色，2 让地面延伸到地平线。

