# 高加索开发地景数据

道路、聚落、地物轮廓、地类与水陆边界来自 © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright)，使用 [Protomaps Basemap](https://docs.protomaps.com/basemaps/downloads) 的 [2026‑08‑11 快照](https://build.protomaps.com/20260811.pmtiles)（4.15.1，局部读取）。区域取 z9，地标周围取 z14。含地理数据的派生库按 [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/) 提供。道路、坐标、街区、地表和索引都随开发地景提供，可用[生成工具](../../../tools/caucasus)重建。地标形体由本项目编写，基于公开地点、街区轮廓和拟合尺寸。[地点表](sites.json)逐条给出参考链接。

机场资料使用 [OurAirports 公有领域数据](https://ourairports.com/data/)的 [2027‑01‑01 快照](https://github.com/davidmegginson/ourairports-data/tree/e47cce32ae8be0f132f3d74359b99f08858ae134)，来自 airports.csv 和 runways.csv。文件摘要与取样条件见[机场资料工具](../../../tools/caucasus/airports.py)。目录仅作场址和跑道方向参考，不表示实际通航或模拟器起降许可。

高程使用 [Mapzen Terrain Tiles](https://registry.opendata.aws/terrain-tiles/) 的 Terrarium 瓦片，2027‑01‑01 取得。区域取 z8，街区取 z12。原始地形经过投影、重采样、水域衔接与地基平整，不能用作测量或导航。

- 欧洲部分含欧盟资助的 Copernicus EU‑DEM 数据。
- 全球 ETOPO1 来自美国国家海洋和大气管理局，GMTED2010 和 SRTM 来自美国地质调查局。
- [Mapzen 数据源及署名](https://github.com/tilezen/joerd/blob/master/docs/attribution.md)列出全球各区域的资料提供者。

[快照校验清单](sources.sha256)按 `z-x-y.pbf` 记录压缩矢量块，按 `z-x-y.png` 记录高程块。程序直接读取离线结果。图幅参照 [pydcs 公布的投影区域](https://github.com/pydcs/dcs/blob/c6e16c862faf8063daff190a2495f3d3f60ad11e/dcs/terrain/caucasus/caucasus.py#L26-L32)与[投影参数](https://github.com/pydcs/dcs/blob/c6e16c862faf8063daff190a2495f3d3f60ad11e/dcs/terrain/caucasus/projection.py)。只用边界和坐标系数值作地理范围对照。没有使用其他模拟器的模型、纹理或地景文件。
