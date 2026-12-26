# SPDX-License-Identifier: GPL-3.0-or-later
extends Node

func _ready() -> void:
    print("Renderer: ", RenderingServer.get_current_rendering_method(), " / ", RenderingServer.get_video_adapter_name())
    var sim = ClassDB.instantiate("FlightRuntime")
    if sim == null:
        push_error("Cannot instantiate FlightRuntime")
        get_tree().quit(1)
        return
    var root = ProjectSettings.globalize_path("res://../data")
    if not sim.open(root):
        push_error("Cannot load air data")
        get_tree().quit(1)
        return
    var response = JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":{"aircraft":"F-20"}})))
    print("FlightRuntime start: ", response.get("ok"), " ", response.get("error",""), " ", response.get("tick"))
    var flight = JSON.parse_string(sim.exchange('{"op":"frame","steps":1200}'))
    print("FlightRuntime native: ",flight.get("tick"), " ",flight.get("own",{}).get("position"))
    sim.close()
    get_tree().quit(0 if flight.get("tick",0)==1200 else 1)
