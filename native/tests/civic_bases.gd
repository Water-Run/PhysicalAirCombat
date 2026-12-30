# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Check actual runtime elevation after both SI01 and the SG01 ground
## corrections. The coarse DEM alone contains old water holes at some sites.
func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    var folder:=ProjectSettings.globalize_path("res://../data") if args.is_empty() else args[0]
    var atlas=ClassDB.instantiate("FlightAtlas")
    if atlas==null or not atlas.open(folder):quit(2);return
    var places:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(folder+"/city/landmarks.json"))
    var supports:={"kaohsiung_expo":0.,"shenzhen_centre":0.,"kaohsiung_pier":0.,
        "jiangxin_hall":0.,"jiangxin_old":0.}
    var bad:=0
    var measured:=0
    for item:Dictionary in places.sites:
        if supports.has(item.key):
            supports[item.key]=atlas.elevation(item.lat,item.lon)
        if item.get("parked",[]).is_empty():continue
        var altitude:=float(atlas.elevation(item.lat,item.lon))
        if absf(altitude-float(item.base))>.05:
            push_error(str(item.key)+" runway/stand datum disagreement")
            bad+=1
        measured+=1
    print("Civil bases ",supports," passenger sites ",measured)
    for height in supports.values():
        if not is_finite(float(height)) or height<.10:bad+=1
    if measured<5:bad+=1
    quit(1 if bad else 0)
