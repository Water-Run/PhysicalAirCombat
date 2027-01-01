# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/airframe_review.gd"
## All registered aircraft at the same mass fraction, light, lens and
## prescribed control inputs. Do not animate a part to obtain a picture.
const COMPONENTS=preload("res://components/registry.gd")

func run(models:PackedStringArray)->void:
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    bay.resize_for(Vector2(1360,850))
    bay.choose_backdrop(2)
    bay.component_lighting()
    for id in models:
        if id.begins_with("--"):continue
        model=id
        chart=profiles[id]
        cfg={"aircraft":id,"scenario":0,"fuel":.75,"loadout":3,"physicsHz":360,
            "weather":0,"assist":false,"assistLevel":0,"seed":1516}
        if not bay.inspect(sim,cfg,model,0,chart,"guide"):
            failed=true
            break
        bay.studio.environment.tonemap_exposure=.76
        if not feed({"op":"stand","config":cfg,"steps":6,"maintenance":true}):break
        refresh()
        var length_m:float=chart.length_m
        var span_m:float=chart.span_m
        var mid:=Vector3(0.,.015*length_m,float(chart.nose_m)+.5*length_m)
        var lens:=maxf(length_m,span_m)*.752
        await shot("side",mid,Vector3(-length_m*1.33,0.,0.),-.71*length_m)
        await shot("quarter",mid,Vector3(-1.41,.563,-1.17)*length_m,-lens)
        await shot("plan",mid,Vector3.UP*length_m*1.2,-maxf(1.135*length_m,.724*span_m))
        await shot("below",mid,Vector3(.762,-1.382,-.82)*length_m,-maxf(length_m,span_m)*1.07)
        if not COMPONENTS.cockpit(model).is_empty():
            if not bay.inspect(sim,cfg,model,1,chart,"guide"):
                failed=true
                break
            bay.rig.inside(true)
            bay.camera.cull_mask=1|4
            refresh()
            var eye:=bay.rig.eye
            var aim:=eye+Vector3(0.,-.37,-.72)
            await shot("deck",aim,eye-aim,66.)
            bay.rig.inside(false)
            bay.camera.cull_mask=1
        print(id," fleet views recorded")
    logbook.close()
    bay.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
