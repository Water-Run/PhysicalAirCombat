# Flight dynamics source bundle

`flightgear-fdm.zip` contains plain, editable C/C++ sources. CMake expands these at configure time. No downloading or tool installation happens during a normal build. Use `python tools/prepare_fdm.py` to rebuild the source archive from pinned upstream copies. Checksums refer to the upstream compressed files.

| Part | Origin | Scope |
| --- | --- | --- |
| JSBSim | [FlightGear release/2024.1, f23dba62](https://gitlab.com/flightgear/flightgear/-/tree/f23dba62df7abce3355ea96d5713ad87cffeb907/src/FDM/JSBSim) | The FDM library itself. The FlightGear application adapter, standalone main and upstream build file are omitted. |
| SimGear | [standalone support in JSBSim 1.1.13](https://github.com/JSBSim-Team/jsbsim/tree/v1.1.13/src/simgear) | Property nodes, PropertyObject, path and stream handling, XML wrapper and supporting headers compatible with this FlightGear version. |
| Expat | [source snapshot in JSBSim 1.3.3](https://github.com/JSBSim-Team/jsbsim/tree/v1.3.3/src/simgear/xml) | 2.7.4 XML parser and its headers, replacing the older bundled copy. Only packaged aircraft configurations are loaded. |

See the copyright notice in each file, [authors](AUTHORS), [LGPL text](simgear-COPYING) and [Expat notice](simgear-xml-COPYING). The source archive is unmodified apart from selecting the above files. Our [CMake wrapper](CMakeLists.txt) selects headers for Win32, Bionic and libc++, adjusts the GNU strerror_r feature test in SimGear's extracted strutils.cxx for Emscripten's musl and provides the two missing scalar inertial acceleration getters in FGAccelerations.h. The latter matches the declarations in [standalone JSBSim](https://github.com/JSBSim-Team/jsbsim/blob/v1.3.3/src/models/FGAccelerations.h). The landing-gear adapter adds a per-strut connection flag and initialises contact load. The original sources remain in the archive. The application code, original flight data and build glue are distributed under the [GPL v3 or later](../LICENSE).

The native and WebAssembly client bridges also use [nlohmann/json 3.12.0](https://github.com/nlohmann/json/tree/v3.12.0), available under the [MIT license](json/LICENSE.MIT). The built-in in-game agent microkernel (`native/dsh/`) follows the plugin-scope and append-only v4 session-log architecture of [DeepSeek Harness (`@deepseek-ai/dsh` / `@deepseek-ai/cordis`)](https://github.com/deepseek-ai/deepseek-harness) (MIT license), and `tools/dsh_bridge/server.mjs` provides an optional loopback bridge that loads a user's locally installed `@deepseek-ai/dsh` package when external kernel mode is enabled. Third-party satellite surface data in `data/surface` carries [separate attribution](../data/surface/NOTICE.txt), civil scenery in `data/city` carries [ODbL attribution](../data/city/NOTICE.txt), and public-domain lunar albedo/normal maps in `data/atmosphere` derived from NASA SVS #4720 (LROC WAC / LOLA) carry [separate attribution](../data/atmosphere/NOTICE.txt).

Provider marks in `native/icons/providers` use the SVGs from [Lobe Icons](https://github.com/lobehub/lobe-icons) (`@lobehub/icons-static-svg` 1.107.0, [MIT license](../native/icons/LobeIcons-LICENSE.txt)). A fixed rasterization size and themeable fill replace em units and currentColor. Trademarks identify their respective services. No endorsement is implied.

Airport handbook photographs in `data/airfield-guide` retain their individual CC BY, CC BY-SA or CC0 terms. See the [image credits](../data/airfield-guide/NOTICE.md) for the photographer, original work, source and license for each file. The handbook uses existing ESA WorldCover imagery for its map.

The An-22A handbook photograph by Vasiliy Koba is distributed under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The [photograph credits](../docs/aircraft-photographs.md) identify the original file and the WebP conversion. The [aircraft model, paint and simulator captures](../docs/antei.md) were generated separately in this project.

Geromat photographed the Su-15TM at Kyiv Zhuliany on 16 September 2011. The [original photograph](https://commons.wikimedia.org/wiki/File:Su-15_Flagen-F.jpg) and the [WebP file](../native/reference_aircraft/Su-15TM.webp) are licensed under [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/). The conversion uses Wikimedia's full-frame 1280 × 956 rendition. See the [image credits](../docs/aircraft-photographs.md).

## 手册图像

[实机照片](../docs/aircraft-photographs.md)与[发动机、挂载和历史照片](../docs/component-photographs.md)分别记录每张图片的摄影者、原始链接、使用许可和图像处理。照片遵循原作者列出的各自许可。机场卫星合成的归属见[机场图鉴](../data/airfield-guide/NOTICE.md)。游戏内的发动机试听由本项目的仿真和声学混音器生成。

The wrapper also fills the unit table in FGXMLElement.cpp exactly once. Upstream marks it ready before filling it, so models loaded on different threads could reject a valid unit.

## 高加索地景

见[开发地图数据许可与出处](../data/development/caucasus/NOTICE.md)。投影换算、PMTiles 分块读取和模型生成只在离线工具中运行。
