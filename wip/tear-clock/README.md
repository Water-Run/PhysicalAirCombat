# 机身撕开的时钟由 1440 提到 8640 Hz（U1300、U958），未合

底座：b133cc27。用法：`git apply --3way wip/tear-clock/change.patch`。

效果：各步率断开的截面一致，不一致的工况由 5 组降到 0。

未过：`breakup` 一条缝，以及 737 在 480 Hz 下入地 0.68 米。

接着做：查这两处，并量一次耗时。做法和误差见 [步率](../../docs/time-steps.md)。
