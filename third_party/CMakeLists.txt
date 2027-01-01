# SPDX-License-Identifier: GPL-3.0-or-later
# The archive contains unmodified source files. Extract at configure time so
# disconnected NDK, desktop and WebAssembly builds use exactly the same FDM.
set(archive "${CMAKE_CURRENT_SOURCE_DIR}/flightgear-fdm.zip")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${archive}")
file(SHA256 "${archive}" revision)
string(SUBSTRING "${revision}" 0 12 short)
set(base "${CMAKE_CURRENT_BINARY_DIR}/fg-${short}")
if(NOT EXISTS "${base}/complete")
  file(ARCHIVE_EXTRACT INPUT "${archive}" DESTINATION "${base}")
  file(TOUCH "${base}/complete")
endif()
# The upstream 2024.1 snapshot binds the inertial acceleration properties
# as double getters taking an axis, but only defines vector-returning methods.
# Backport the scalar overloads (also present in standalone JSBSim 1.3.3).
# Without them, the cast is undefined on native hosts and traps at Wasm untie.
set(accel "${base}/models/FGAccelerations.h")
file(READ "${accel}" contents)
foreach(key IN ITEMS UVWidot PQRidot)
  if(NOT contents MATCHES "Get${key}\\(int")
    string(REPLACE "const FGColumnVector3& Get${key}(void)"
      "double Get${key}(int axis) const { return v${key}(axis); }\n  const FGColumnVector3& Get${key}(void)"
      contents "${contents}")
    file(WRITE "${accel}" "${contents}")
  endif()
endforeach()
# A separated strut must stop supporting its own contact without retracting
# the other two. The upstream historical FCS compatibility path overwrites
# per-wheel gear positions as soon as the pilot moves the common selector.
set(leg "${base}/models/FGLGear.h")
file(READ "${leg}" contents)
if(NOT contents MATCHES "SetStrutConnected")
  string(REPLACE "double GetGearUnitPos(void) const;"
    "void SetStrutConnected(bool v) { strutConnected = v; }\n  double GetGearUnitPos(void) const;"
    contents "${contents}")
  string(REPLACE "double MaximumStrutForce, StrutForce;"
    "bool strutConnected = true;\n  double MaximumStrutForce, StrutForce = 0.;"
    contents "${contents}")
  file(WRITE "${leg}" "${contents}")
endif()
set(leg_impl "${base}/models/FGLGear.cpp")
file(READ "${leg_impl}" contents)
if(NOT contents MATCHES "if .!strutConnected")
  string(REPLACE "if( useFCSGearPos || in.FCSGearPos"
    "if (!strutConnected) return 0.0;\n  if( useFCSGearPos || in.FCSGearPos"
    contents "${contents}")
  file(WRITE "${leg_impl}" "${contents}")
endif()
# Upstream only clears compression inside its extended-gear branch. A leg
# lost while carrying load must also lose WOW and cached force immediately.
file(READ "${leg_impl}" contents)
if(NOT contents MATCHES "aircombat separated contact")
  string(REPLACE "if (isRetractable) gearPos = GetGearUnitPos();"
    "if (isRetractable) gearPos = GetGearUnitPos();\n  if (!strutConnected || gearPos <= .99) { // aircombat separated contact\n    gearPos = 0.; WOW = lastWOW = false;\n    compressLength = compressSpeed = WheelSlip = StrutForce = 0.;\n    LMultiplier[ftRoll].value = LMultiplier[ftSide].value = LMultiplier[ftDynamic].value = 0.;\n  }"
    contents "${contents}")
  file(WRITE "${leg_impl}" "${contents}")
endif()
# Upstream marks the unit table ready before filling it. Two models loaded
# on different threads then disagree on whether a unit such as FT2 exists.
set(units "${base}/input_output/FGXMLElement.cpp")
file(READ "${units}" contents)
if(NOT contents MATCHES "std::call_once")
  set(guard "  if (!converterIsInitialized) {\n    converterIsInitialized = true;")
  string(FIND "${contents}" "${guard}" begin)
  string(SUBSTRING "${contents}" 0 ${begin} head)
  string(SUBSTRING "${contents}" ${begin} -1 table)
  string(FIND "${table}" "\n  }\n}" end)
  if(begin EQUAL -1 OR end EQUAL -1)
    message(FATAL_ERROR "Unit table not found in ${units}")
  endif()
  math(EXPR rest "${end}+4")
  string(SUBSTRING "${table}" ${rest} -1 tail)
  string(SUBSTRING "${table}" 0 ${end} table)
  string(REPLACE "${guard}" "  static std::once_flag filled;\n  std::call_once(filled, [] {\n    converterIsInitialized = true;"
    table "${table}")
  string(REPLACE "#include <iostream>" "#include <iostream>\n#include <mutex>" head "${head}")
  file(WRITE "${units}" "${head}${table}\n  });${tail}")
endif()
# Fuel flow is metered by the engine cycle in the simulator. The turbine only
# knows a consumption that ignores flight speed.
set(turbine "${base}/models/propulsion/FGTurbine")
file(READ "${turbine}.h" contents)
if(NOT contents MATCHES "SetMeteredFuel")
  string(REPLACE "phaseType GetPhase(void) { return phase; }"
    "phaseType GetPhase(void) { return phase; }\n  void SetMeteredFuel(double pph) { metered = pph; }\n  double GetDryThrust(void) const { return drynow; }\n  double GetFullDryThrust(void) const { return dryfull; }\n  double metered = -1.; // aircombat fuel control, negative to disable\n  double drynow = 0., dryfull = 0.;"
    contents "${contents}")
  file(WRITE "${turbine}.h" "${contents}")
endif()
file(READ "${turbine}.cpp" contents)
if(NOT contents MATCHES "metered")
  string(REPLACE "  Thruster->Calculate(thrust);"
    "  if (metered >= 0.) FuelFlow_pph = Cutoff ? 0. : metered;\n  Thruster->Calculate(thrust);"
    contents "${contents}")
  string(REPLACE "  thrust = idlethrust + (milthrust * N2norm * N2norm);"
    "  thrust = idlethrust + (milthrust * N2norm * N2norm);\n  drynow = thrust; dryfull = idlethrust + milthrust;"
    contents "${contents}")
  file(WRITE "${turbine}.cpp" "${contents}")
endif()
# The extrapolation of velocity and position takes the earlier steps to have
# been as long as this one. A step cut short by an input or an encounter is
# not, and the error of each change of length stays in the position. A much
# shorter step before this one tells little of the trend: bound the ratio, or
# the jump of a contact force in it would be multiplied.
set(propagate "${base}/models/FGPropagate")
file(READ "${propagate}.h" contents)
if(NOT contents MATCHES "past_step")
  string(REPLACE "  eIntegrateType integrator_rotational_rate;"
    "  double past_step[2] = {0., 0.}; // the last two, aircombat\n  eIntegrateType integrator_rotational_rate;"
    contents "${contents}")
  file(WRITE "${propagate}.h" "${contents}")
endif()
file(READ "${propagate}.cpp" contents)
if(NOT contents MATCHES "past_step")
  string(REPLACE "Integrand += dt*(1.5*ValDot[0] - 0.5*ValDot[1]);"
    "
    if (past_step[0] > 0. && past_step[0] != dt) {
      const double w = 0.5*dt/(past_step[0] > dt/3. ? past_step[0] : dt/3.);
      Integrand += dt*((1. + w)*ValDot[0] - w*ValDot[1]);
    } else Integrand += dt*(1.5*ValDot[0] - 0.5*ValDot[1]);"
    contents "${contents}")
  string(REPLACE "Integrand += (1/12.0)*dt*(23.0*ValDot[0] - 16.0*ValDot[1] + 5.0*ValDot[2]);"
    "
    if (past_step[1] > 0. && (past_step[0] != dt || past_step[1] != dt)) {
      const double a = past_step[0] > dt/3. ? past_step[0] : dt/3.;
      const double b = past_step[1] > dt/3. ? past_step[1] : dt/3.;
      const double k1 = -dt*(2.*dt + 3.*(a + b))/(6.*a*b), k2 = dt*(2.*dt + 3.*a)/(6.*b*(a + b));
      Integrand += dt*((1. - k1 - k2)*ValDot[0] + k1*ValDot[1] + k2*ValDot[2]);
    } else Integrand += (1/12.0)*dt*(23.0*ValDot[0] - 16.0*ValDot[1] + 5.0*ValDot[2]);"
    contents "${contents}")
  string(REPLACE "VState.dqUVWidot,          dt, integrator_translational_rate);"
    "VState.dqUVWidot,          dt, integrator_translational_rate);\n    past_step[1] = past_step[0]; past_step[0] = dt;"
    contents "${contents}")
  string(REPLACE "  VState.dqQtrndot.assign(5, VState.vQtrndot);"
    "  VState.dqQtrndot.assign(5, VState.vQtrndot);\n  past_step[0] = past_step[1] = 0.; // nothing but a constant rate before"
    contents "${contents}")
  file(WRITE "${propagate}.cpp" "${contents}")
endif()
file(GLOB_RECURSE models "${base}/*.cpp" "${base}/*.cxx" "${base}/*.c")
# Use the pinned upstream revision in the version string, not wall clock time.
set(version_file "${base}/FGJSBBase.cpp")
file(READ "${version_file}" version_code)
if(version_code MATCHES "__DATE__")
  string(REPLACE "JSBSIM_VERSION \" \" __DATE__ \" \" __TIME__" "JSBSIM_VERSION" version_code "${version_code}")
  file(WRITE "${version_file}" "${version_code}")
endif()
# These are included by xmltok.c.
list(FILTER models EXCLUDE REGEX "xmltok_(impl|ns)\\.c$")
add_library(fg_dynamics STATIC ${models})
target_compile_features(fg_dynamics PUBLIC cxx_std_17)
set_target_properties(fg_dynamics PROPERTIES POSITION_INDEPENDENT_CODE ON)
target_include_directories(fg_dynamics SYSTEM PUBLIC "${base}")
set_source_files_properties("${base}/simgear/xml/easyxml.cxx" PROPERTIES
  INCLUDE_DIRECTORIES "${base}/simgear/xml")
target_compile_definitions(fg_dynamics PUBLIC JSBSIM_STATIC_LINK
  PRIVATE XML_STATIC JSBSIM_VERSION="FlightGear-2024.1-f23dba6")
if(WIN32)
  target_compile_definitions(fg_dynamics PUBLIC _USE_MATH_DEFINES NOMINMAX WIN32_LEAN_AND_MEAN)
  target_link_libraries(fg_dynamics PUBLIC ws2_32)
endif()
if(EMSCRIPTEN)
  # musl uses the POSIX strerror_r signature even in GNU language mode.
  # Keep _GNU_SOURCE available to libc++ while adapting the legacy test.
  set(utils "${base}/simgear/misc/strutils.cxx")
  file(READ "${utils}" code)
  if(NOT code MATCHES "AIRCOMBAT_MUSL")
    string(REPLACE "defined(_GNU_SOURCE)" "(defined(_GNU_SOURCE) && !defined(AIRCOMBAT_MUSL))" code "${code}")
    file(WRITE "${utils}" "${code}")
  endif()
  set_source_files_properties("${utils}" PROPERTIES COMPILE_DEFINITIONS "AIRCOMBAT_MUSL;_POSIX_C_SOURCE=200809L")
  set_source_files_properties("${base}/input_output/FGfdmSocket.cpp" PROPERTIES
    COMPILE_OPTIONS "-include;sys/select.h")
  target_compile_options(fg_dynamics PUBLIC -fexceptions)
  target_link_options(fg_dynamics PUBLIC -fexceptions)
endif()
if(NOT MSVC)
  set_property(SOURCE "${base}/simgear/xml/easyxml.cxx" APPEND PROPERTY
    COMPILE_OPTIONS "-include" "sstream")
endif()
if(ANDROID)
  # Bionic doesn't include sockaddr_in through netdb.h.
  target_compile_options(fg_dynamics PUBLIC "$<$<COMPILE_LANGUAGE:CXX>:-include;netinet/in.h>")
endif()
