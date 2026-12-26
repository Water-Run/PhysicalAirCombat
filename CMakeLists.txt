# SPDX-License-Identifier: GPL-3.0-or-later
cmake_minimum_required(VERSION 3.20)
project(AirCombat VERSION 0.1.0 LANGUAGES CXX)

option(AIRCOMBAT_BUILD_LAB "Build the host-side input and mode simulator" ON)
include(CTest)

add_library(aircombat_core STATIC src/controls.cpp src/aircraft.cpp)
target_compile_features(aircombat_core PUBLIC cxx_std_20)
target_include_directories(aircombat_core PUBLIC include)
set_target_properties(aircombat_core PROPERTIES CXX_EXTENSIONS OFF POSITION_INDEPENDENT_CODE ON)
if(MSVC)
  target_compile_options(aircombat_core PRIVATE /W4 /permissive-)
else()
  target_compile_options(aircombat_core PRIVATE -Wall -Wextra -Wpedantic)
endif()

# Compile in a known set of plugins on mobile. The core has no dependency
# on the aircraft catalogue, FlightGear headers or a platform window system.
add_library(aircombat_aircraft STATIC src/aircraft/initial.cpp)
target_link_libraries(aircombat_aircraft PUBLIC aircombat_core)
set_target_properties(aircombat_aircraft PROPERTIES POSITION_INDEPENDENT_CODE ON)

if(AIRCOMBAT_BUILD_LAB)
  add_executable(aircombat-lab src/lab.cpp)
  target_link_libraries(aircombat-lab PRIVATE aircombat_aircraft)
endif()

if(BUILD_TESTING)
  foreach(name IN ITEMS controls aircraft)
    add_executable(${name}_test tests/${name}_test.cpp)
    target_link_libraries(${name}_test PRIVATE aircombat_aircraft)
    add_test(NAME ${name} COMMAND ${name}_test)
  endforeach()
  find_package(Python3 3.10 COMPONENTS Interpreter)
  if(Python3_Interpreter_FOUND)
    foreach(name IN ITEMS plan_terrain flightgear)
      add_test(NAME ${name} COMMAND ${Python3_EXECUTABLE} -B
        ${CMAKE_CURRENT_SOURCE_DIR}/tests/test_${name}.py)
    endforeach()
    if(AIRCOMBAT_BUILD_LAB)
      add_test(NAME lab COMMAND ${Python3_EXECUTABLE} -B
        ${CMAKE_CURRENT_SOURCE_DIR}/tests/test_lab.py $<TARGET_FILE:aircombat-lab>)
      set_tests_properties(lab PROPERTIES TIMEOUT 20)
    endif()
  endif()
  find_program(NODE_EXECUTABLE node)
  if(NODE_EXECUTABLE)
    add_test(NAME motion COMMAND ${NODE_EXECUTABLE} --test
      ${CMAKE_CURRENT_SOURCE_DIR}/tests/motion.test.mjs)
  endif()
endif()
