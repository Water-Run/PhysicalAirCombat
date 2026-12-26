# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const SKY=preload("res://ephemeris.gd")
func _initialize()->void:
    var date:=floori(Time.get_unix_time_from_datetime_string("2026-12-01T00:00:00")/86400.)
    var new_moon:=SKY.solve(date+8,8.86,26.06,119.31)
    var full:=SKY.solve(date+23,9.46,26.06,119.31)
    var evening:=SKY.solve(date+25,22.5,26.06,119.31)
    var noon:=SKY.solve(date+25,12.,26.06,119.31)
    var dusk:=SKY.solve(date+25,17.36,26.06,119.31)
    var tomorrow:=SKY.solve(date+26,0.,26.06,119.31)
    var midnight:=SKY.solve(date+25,24.,26.06,119.31)
    var ok:bool=new_moon.lit<.005 and full.lit>.994 and evening.glow>.15 and noon.sun.y>.6 and noon.sun.y<.7
    ok=ok and absf(dusk.sun.y)<.06 and midnight.moon.distance_to(tomorrow.moon)<.000001
    print("new / full / evening ",new_moon.lit," ",full.lit," ",evening.lit," moon ",evening.moon," dusk ",dusk.sun," OK ",ok)
    quit(0 if ok else 1)
