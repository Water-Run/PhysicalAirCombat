# Flight dynamics source bundle

`flightgear-fdm.zip` contains plain, editable C/C++ sources. CMake expands these at configure time. No downloading or tool installation happens during a normal build. Use `python tools/prepare_fdm.py` to rebuild the source archive from pinned upstream copies. Checksums refer to the upstream compressed files.

| Part | Origin | Scope |
| --- | --- | --- |
| JSBSim | [FlightGear release/2024.1, f23dba62](https://gitlab.com/flightgear/flightgear/-/tree/f23dba62df7abce3355ea96d5713ad87cffeb907/src/FDM/JSBSim) | The FDM library itself. The FlightGear application adapter, standalone main and upstream build file are omitted. |
| SimGear | [standalone support in JSBSim 1.1.13](https://github.com/JSBSim-Team/jsbsim/tree/v1.1.13/src/simgear) | Property nodes, PropertyObject, path and stream handling, XML wrapper and supporting headers compatible with this FlightGear version. |
| Expat | [source snapshot in JSBSim 1.3.3](https://github.com/JSBSim-Team/jsbsim/tree/v1.3.3/src/simgear/xml) | 2.7.4 XML parser and its headers, replacing the older bundled copy. Only packaged aircraft configurations are loaded. |

See the copyright notice in each file, [authors](AUTHORS), [LGPL text](simgear-COPYING) and [Expat notice](simgear-xml-COPYING). The source archive is unmodified apart from selecting the above files. Our [CMake wrapper](CMakeLists.txt) selects headers for Win32, Bionic and libc++, adjusts the GNU strerror_r feature test in SimGear's extracted strutils.cxx for Emscripten's musl and provides the two missing scalar inertial acceleration getters in FGAccelerations.h. The latter matches the declarations in [standalone JSBSim](https://github.com/JSBSim-Team/jsbsim/blob/v1.3.3/src/models/FGAccelerations.h). The landing-gear adapter adds a per-strut connection flag and initialises contact load. The original sources remain in the archive. The application code, original flight data and build glue are distributed under the [GPL v3 or later](../LICENSE).

The native and WebAssembly client bridges also use [nlohmann/json 3.12.0](https://github.com/nlohmann/json/tree/v3.12.0), available under the [MIT license](json/LICENSE.MIT). Third-party data in `data/surface` carries [separate attribution](../data/surface/NOTICE.txt).
