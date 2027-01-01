# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The one list of weather presets. The place of a row in weather.json is the
## number that plans, tapes and the flight model store, so rows are only ever
## added at the end. CMakeLists.txt reads the same file for the C++ side.
const LIST:JSON=preload("res://weather.json")
static var NAMES:Array=LIST.data.map(func(row:Dictionary)->String:return row.name)

static func last()->int:
    return NAMES.size()-1
