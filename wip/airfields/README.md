# 霞浦水门、漳浦两处机场（U1187、U1188、U1189），未核完

用法：`git apply --3way wip/airfields/change.patch`，再把本目录四张图片复制到 `data/airfield-guide/`。补丁里的 `data/city/shards.json`、地标数据没有收录，必须按下面的步骤重烘。下文“本提交”指这份补丁。

已完成
- 两处的跑道、统一布置的场区、灯光、航图、中英文手册、卫星图和游戏内截图
- 地形、房屋、道路、地标和树木避让按 19 处机场重烘；19 处 21 条跑道
- 道路、树木、住宅小区检查通过，机场页面 65 处无错，起降点净空通过

没核的
- 霞浦水门 XFSM：没有查到公开标高，365 米是估计值。地形资料早于建场，
  场内最多填高 155 米。需要可公开引用的场面标高或建场后的高程。
- 漳浦 XFZP：名录标高 26 米，场景按地形取 34 米，差别没有解释。
  2021 年影像上仍在施工，跑道宽度 30 米为估计，现状未确认。
- test_airfield_scenery.py 在 19 处的版本上没有跑到通过（当时缺图，补图后未重跑）。
- 完整 CTest 94/95。atmosphere 失败：随机种子 31 的疏云天气在漳浦
  30 公里内最大云量 0.2986，低于 0.3。金门（种子 31，0.246）
  和揭阳（种子 71，0.067）也有同样问题，属于云场，不是机场数据。

来源
- 水门跑道 https://www.openstreetmap.org/way/205204308
- 漳浦跑道 https://www.openstreetmap.org/way/919099959
- 名录 https://ourairports.com/data/
- 卫星图 https://esa-worldcover.org/en/data-access （CC BY 4.0）

复现
- 完整命令见 docs/scenery30.md「增加或移动一条跑道」。
- 城市与地形是整体烘焙的二进制，与后续改动冲突时不要手工合并：
  以 main 的 data/city 和 strait.acd 为起点，只取本提交的
  data/airfields.json、tools/airfield_plans.json、data/airfield-guide，
  再按命令顺序重烘，两处追加在列表末尾。
- 分块：水门 N26E120、N27E120，漳浦 N23E117、N24E117。
- 检查：python tests/test_airfield_scenery.py、python tests/test_road_corridors.py、
  python tests/test_tree_clearance.py、ctest --test-dir build

