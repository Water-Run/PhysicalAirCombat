# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Headless geography check. Do not launch a live scene or advance physics.
const PROFILE=preload("res://start_profile.gd")
const ROSTER=preload("res://mission_roster.gd")
const HOME=preload("res://home.gd")
const EDIT=preload("res://mission_editor.gd")
const TOOL=preload("res://dsh/dsh_tools.gd")

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    var data:=args[0] if not args.is_empty() else ProjectSettings.globalize_path("res://../data")
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data):quit(2);return
    var point:={"latitude":25.65,"longitude":119.15,"height":4850.,"heading":37.,"speed":175.}
    for scenario in 12:
        var plan:={"scenario":scenario,"aircraft":"F-15C","runway":0,"startPreset":"map","startPoint":point}
        var cfg:=plan.duplicate(true)
        PROFILE.apply(plan,cfg)
        if cfg.has("airStart")!=(scenario not in [1,2,3]):quit(3);return
        if not cfg.has("airStart"):continue
        var response:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"departure","config":cfg,"includeParticipants":true})))
        if not response.get("allowed",false) or absf(response.position[0]-point.latitude)>.00001:
            push_error(str(response));quit(4);return
        if scenario in ROSTER.MODES and response.get("participantStarts",[]).size()<2:quit(5);return
        cfg.erase("airStart")
        cfg.players=2
        PROFILE.apply(plan,cfg)
        if cfg.has("airStart"):quit(6);return
    sim.close()
    print("Airborne profiles and runway exclusions OK")
    quit(0)
