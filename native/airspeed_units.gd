# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## SI stays in commands, archives and physical state. Convert only at the
## boundary to the pilot's desktop UI. Installed dials keep their calibration.
const KNOTS:=3600./1852.
const KMH:=3.6
const METRIC:=["MiG-29A","J-7G","J-8I","J-10A","J-12","H-6N","Tu-154","An-22"]
static var preference:=0

static func use_knots(id:String,setting:int=-1)->bool:
    var mode:=preference if setting<0 else setting
    if mode!=0:return mode==2
    if id in METRIC:return false
    return id.begins_with("F-") or id.begins_with("B7") or id.begins_with("A3") or id in [
        "B-52H","Mirage-2000-5","Trident-1E","Lightning-F6","U-2S","C-130H"]

static func factor(id:String,setting:int=-1)->float:
    return KNOTS if use_knots(id,setting) else KMH

static func unit(id:String,setting:int=-1)->String:
    return "kt" if use_knots(id,setting) else "km/h"

static func format_speed(value_mps:float,id:String,decimals:int=0)->String:
    return ("%.*f"%[clampi(decimals,0,3),value_mps*factor(id)])+" "+unit(id)
