# 机内设备位置普查（U1190），未完成

用法：`git apply wip/units/change.patch`。

已写：tools/unit_bays.py 的 check 与 fit。check 量每个设备盒伸出蒙皮、进座舱、
进气道、发动机转子、起落架行程、油箱或与别的设备重叠的比例，fit 按最小位移
移开。equipment.csv 增加五型发动机外廓。
未过、未测：没有随新的油箱布局和 tank_bays.py 重跑，没有采用任何新位置，没有
接入 CTest，data/validation/unit-fit.json 还不存在。完整 CTest 未跑。
要先改的判据：歼-8I 和闪电的雷达在进气锥内，不该移；737 发电机应比核心机
半径，不是风扇半径 1.55 m。
复现：先烘焙，并有 build/pictures/motion/机型.jsonl 收放姿态，然后运行
python tools/unit_bays.py check，参数见 --help。

