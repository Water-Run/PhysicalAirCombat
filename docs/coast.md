# 海域与岸上基础

澎湖港外的原始高程把部分海面记为正值。同期的 Sentinel-2 影像已把低近红外海面置为无颜色。地表材质拿不到底色时使用草地，插值经过暗像元时出现一圈深色。近岸碰撞也会把这些点当作实地。单独修改色彩会保留错误的接触面。

现在 `strait.acd` 的 80 个高程分块和低分辨率概览从同一份修正后的格网生成。原生客户端取区域高程，飞行核心以相同节点插值。海面碰撞高度为零。负数只编码海水，不能据此判断水深。

## 水陆判定

- 使用 [ESA WorldCover 2021 v200](https://esa-worldcover.org/en/data-access) 的 11 张公开分类概览，各为 4,500 × 4,500 像元。北纬 27° 至 29°、东经 123° 至 125° 的四个原始高程块全在海面以下，没有地类图时保留原始结果。数据署名见[高程许可](../data/terrain/NOTICE.txt)。
- 先在原分辨率下沿上下左右四个方向判断连通。三度分块在共同边界逐格接续。深海的无数据区只用于判连，最终仅接受中心为第 80 类且九邻域至少五格为水的节点。
- 第 80 类还包含河流、水库和港池。先找经过 7 × 7 像元开运算的宽水道，由开阔海面的连通区域沿有水标记的港口入口向内追踪至多 32 个像元，约两公里。这是区分河口和上游的经验近似。独立湖泊与内河继续由既有内陆水层处理。
- 在最终分辨率下，每度取 900 格。检查[既有建筑](../data/city/NOTICE.txt)的地基中心。按接触器中实测轮廓和补建体各自的基础深度、地面四节点的双线性权重计算降低后的支承高度。只在需要处保留贡献最大的原始节点，不新抬地面。原有厦门湾校正继续生效，最后执行跑道整平。

## 重建与校验

只需重建高程时，用现有的 `data/terrain/strait.sea`、`data/terrain/bay.sea` 和 `data/city/shore-foundations.json` 运行 `python -B tools/bake_terrain.py` 即可。按 `data/terrain/source.sha256` 核对 80 个高程源文件。

重新生成完整海岸时，先按 `tools/surface_data.py` 准备地类概览缓存。分类数组的摘要见 `data/terrain/coast.sha256`，摘要覆盖逐行排列的无符号 8 位原始数值。保留 756 个既有分区的 BL01 文件，用于复核岸上基础。

```sh
python -B tools/coast_water.py
python -B tools/coast_footings.py
python -B tools/bake_terrain.py
python -B tools/coast_water.py --check
python -B tools/coast_footings.py --check
python -B tests/test_coast_water.py
ctest --test-dir build --output-on-failure -R "terrain_atlas|strait_contacts|physical_systems"
```

这次全图得到 10,095,788 个连通海面候选，包含原本已在海面以下的点。对照建筑记录后保留其中 2,018 个原节点。按各自格网和标高对 756 个分区重新遍历，原有房屋中心未出现新增脱离基础的情况。桥面、植被、岛礁细部和河流各有独立数据。

澎湖复核区域以北纬 23.556°、东经 119.565° 为中心，经纬各向外取 0.035°。在原始地类像元中心插值高程，属于连通海域的 7,659 点中，按纯陆地阈值 0.3 米计，修正前有 4,406 点，修正后有 231 点。保留地基、窄堤、不同分辨率的格网边界均会产生局部差别。复拍时须固定世界坐标、视场、光照和天气种子。另对照长乐、厦门、金门、高雄和花莲近岸。游戏地景不可用于导航。
