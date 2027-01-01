# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Render the actual simulation in a side and an aft view of the same tick.
## Input, observation and capture only. No injected events or damage.
const SCENE=preload("res://flight_scene.gd")
var data:=ProjectSettings.globalize_path("res://../data")
var output:=ProjectSettings.globalize_path("res://../build/pictures/effects/")
var runtime:RefCounted
var stage:=SubViewport.new()
var active:=SCENE.new()
var level:=Basis.IDENTITY

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if args.has("--baseline"):output=output.trim_suffix("/")+"-before/"
    DirAccess.make_dir_recursive_absolute(output)
    runtime=ClassDB.instantiate("FlightRuntime")
    if runtime==null or not runtime.open(data):quit(1);return
    stage.size=Vector2i(1152,648)
    stage.own_world_3d=true
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(stage)
    stage.add_child(active)
    call_deferred("_run")

func _run()->void:
    var args:=OS.get_cmdline_user_args()
    var wet:=args.has("--rain")
    var ground:=args.has("--ground")
    var night:=args.has("--night")
    var key:="rain" if wet else "ground" if ground else "air"
    if night:key+="-night"
    var config:={"aircraft":"B737-800","scenario":0,"runway":0,"loadout":3,
        "assist":false,"assistLevel":0,"physicsHz":360,"fuel":.75,"hour":11.,
        "weather":0,"sandbox":3,"testWeapon":3,"testHeight":1250.,"testSpeed":179.,
        "testOffset":-.5,"testVertical":.3,"testRelative":265.,"testDirection":0}
    if ground:
        config.merge({"sandbox":1,"testHeight":26.,"testSpeed":142.,"testSink":23.,
                      "testBank":46.,"testPitch":-13.},true)
    if wet:config.merge({"sandbox":1,"testHeight":270.,"testSpeed":104.,"weather":4},true)
    if night:config.hour=22.
    var frame:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"start","config":config})))
    if not frame.ok or not active.open(data,frame,config,{"quality":2}):quit(2);return
    active.physical=runtime
    active.switch(2)
    active.reviewing=true
    active.follow_replay=true
    active.replay_fov=36.
    var sampled:=0
    var onset:=0 if wet else -1
    var joules:=0.
    for i in 105:
        frame=JSON.parse_string(runtime.exchange('{"op":"frame","steps":6}'))
        if not frame.get("ok",false):quit(3);return
        frame["recorded_fields"]={0:runtime.skin_field(0)}
        if frame.has("siteCount"):frame["burnSites"]=runtime.burn_sites()
        if not frame.get("wreckage",[]).is_empty():frame["shards"]=runtime.fragments(int(frame.slot))
        for event in frame.events:
            if event.key in ["impact","proximity","direct"]:
                if onset<0:onset=i
                joules+=float(event.get("sourceJ",0.))
        var shoot:=onset>=0 and i-onset in ([3,18] if wet else [2,10,31,62])
        if ground:
            # Do not roll either test camera through the ground along
            # with the damaged airframe.
            var basis:=SCENE.RIG.orientation(frame.own.angles)
            level=basis.inverse()*SCENE.RIG.orientation([0.,0.,frame.own.angles[2]])
        _view(0)
        active.present(frame,1./60.,"",false,1./60.)
        if not shoot:continue
        var watts:=0.
        for part in frame.own.damage:watts+=float(part.get("burnW",0.))
        print("Sample ",key," ",frame.tick," source J ",joules," burn W ",watts,
            " airborne parcels ",frame.get("plumes",[]).size()," rain ",frame.state.atmosphere.rain)
        if args.has("--trace"):
            for p in frame.get("plumes",[]):
                print("PARCEL ",p.id," ",p.part," ",p.source," ",p.age," ",p.radius," ",p.thermalKg," ",p.burnW," ",active.geo.local(p.position)-active.ownship.position)
            for p in frame.own.damage:
                if p.get("plumeW",0.)>0.:print("VENT ",p.id," ",p.plumeW," ",p.hotGasKg," ",p.get("vent",[]))
            for p in active.fx.fuel_volumes:
                var gas=active.fx.fuel_volumes[p]
                print(p," ",gas.get_instance_shader_parameter("plume")," ",gas.get_instance_shader_parameter("strand"))
        for angle in 2:
            _view(angle)
            active.present_camera(frame,0.)
            if angle==1 and active.camera.position.distance_to(active.ownship.position+
                    active.ownship.basis*active.follow_transform.origin)>.1:quit(6);return
            await RenderingServer.frame_post_draw
            await RenderingServer.frame_post_draw
            var pic:=stage.get_texture().get_image()
            if pic==null or pic.save_png(output+"%s-%03d-%d.png"%[key,i,angle])!=OK:quit(4);return
            if key=="air" and _black_tile(pic):
                push_error("Opaque black tile in daytime damage view at tick "+str(frame.tick))
                quit(7);return
        if args.has("--isolate") and sampled==3:
            var layers:={"trails":[active.fx.strip_node],"spray":[active.fx.sprite_node],
                "hot":active.fx.fuel_volumes.values(),"pieces":active.fx.fragments.values(),
                "lamp":[active.fx.hazard],"sites":[active.burn_sites],"volumes":active.fx.blasts.values()}
            for part in layers:
                for node in layers[part]:node.hide()
                await RenderingServer.frame_post_draw
                await RenderingServer.frame_post_draw
                stage.get_texture().get_image().save_png(output+"omit-"+part+".png")
                for node in layers[part]:node.show()
        sampled+=1
        if sampled==(2 if wet else 4):break
    quit(0 if sampled==(2 if wet else 4) and (wet or ground or joules>0.) else 5)

func _view(angle:int)->void:
    var eye:=Vector3(67.,12.,9.) if angle==0 else Vector3(31.,14.,63.)
    var target:=Vector3(0.,0.,8.)
    active.follow_transform=Transform3D(level*Basis.looking_at(target-eye,Vector3.UP),level*eye)

# On a bright background the old material left entire black rectangles
# at torn edges. Check every part of both views, without predicting where
# a wing will break or assuming that any particular component must detach.
func _black_tile(photo:Image)->bool:
    for y in range(0,photo.get_height()-19,8):
        for x in range(0,photo.get_width()-19,8):
            if photo.get_pixel(x,y).v>.014:continue
            var black:=true
            for j in range(0,20,3):
                for k in range(0,20,3):
                    if photo.get_pixel(x+k,y+j).v>.014:
                        black=false
                        break
                if not black:break
            if black:return true
    return false
