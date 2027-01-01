# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## The wind direction indicators stand in the air of the world: the cones of
## the departure field against the wind that the aircraft itself meets there.
##   godot --headless --path native -s res://tests/wind_cones.gd
const CONES=preload("res://wind_cones.gd")
const STRIDE:=2+2*CONES.LINKS
var faults:=PackedStringArray()

func check(ok:bool,text:String)->void:
    if not ok:faults.append(text)

func _initialize()->void:
    await process_frame
    var root_:=ProjectSettings.globalize_path("res://").path_join("../data")
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(root_+"/airfields.json"))
    CONES.install(root_)
    var physics:RefCounted=ClassDB.instantiate("FlightRuntime")
    check(physics.open(root_,""),"no runtime")
    var widest:=0.
    for weather in 6:
        for measured in [false,true]:
            var plan:={"scenario":0,"runway":3,"weather":weather,"weatherSeed":20,"seed":20,"hour":9.,"airframe":0}
            if measured:plan.merge({"wind_east":6.,"wind_north":-3.,"temperature":18.,"pressure_msl":1008.})
            var frame=JSON.parse_string(physics.exchange(JSON.stringify({"op":"start","config":plan})))
            check(frame is Dictionary and frame.has("own"),"no frame: "+str(frame).left(200))
            if not faults.is_empty():break
            var place:Array=frame.own.position
            var found:=physics.wind_cones(plan,PackedFloat64Array([place[0],place[1],place[2],place[2]]),0.) as PackedFloat32Array
            check(found.size()==STRIDE,"no cone")
            if found.size()!=STRIDE:break
            # The frame has the same field, rounded, over the span of the aircraft.
            var wind:Array=frame.state.wind
            var off:=Vector2(found[0]-float(wind[1]),found[1]-float(wind[0])).length()
            widest=maxf(widest,off)
            check(off<.35,"weather %d: the cone has %.2f, %.2f and the aircraft %s"%[weather,found[0],found[1],wind])
    # Every strip: a stronger wind lifts the cloth, and the head turns with it.
    var count:=0
    var aerodromes:={}
    for field in fields:
        var strip:=CONES.new()
        root.add_child(strip)
        strip.basis=Basis(Vector3.UP,-deg_to_rad(float(field.heading)))
        strip.open(field)
        check(strip.feet.size()==strip.heads.size(),"feet at "+CONES.key(field))
        for i in strip.feet.size():check(strip.lamps_of(i).size()==CONES.ARMS,"lamps at "+CONES.key(field))
        count+=strip.heads.size()
        aerodromes[field.id]=aerodromes.get(field.id,0)+strip.heads.size()
        strip.blow(physics,{"weather":0,"wind_east":5.,"wind_north":5.,"temperature":15.,"pressure_msl":1013.},0.,Vector3.ZERO)
        for head in strip.heads:
            var away:Vector3=head.global_basis.x
            check(away.is_equal_approx(Vector3(1.,0.,-1.).normalized()),"%s points to %s"%[CONES.key(field),away])
        strip.queue_free()
    for id in aerodromes:check(aerodromes[id]>0,"no wind cone at "+str(id))
    var calm:=physics.wind_cones({"weather":0},PackedFloat64Array([25.,119.,10.,5.]),0.) as PackedFloat32Array
    var windy:=physics.wind_cones({"weather":0,"wind_east":8.,"wind_north":0.},PackedFloat64Array([25.,119.,10.,5.]),0.) as PackedFloat32Array
    check(calm[2+CONES.LINKS-1]>1.5 and windy[2+CONES.LINKS-1]<.35,"the cloth ignores the wind")
    # The same moment gives the same cloth, so a replay shows what was flown.
    var gusty:={"weather":3,"weatherSeed":7,"runway":3}
    var spot:=PackedFloat64Array([25.,119.,10.,5.])
    var first:=physics.wind_cones(gusty,spot,40.) as PackedFloat32Array
    var later:=physics.wind_cones(gusty,spot,43.) as PackedFloat32Array
    check(first==physics.wind_cones(gusty,spot,40.) and first!=later,"the cloth does not follow the weather clock")
    for text in faults:push_error(text)
    print("wind cones ",count," at ",aerodromes.size()," aerodromes, largest difference to the aircraft ",snappedf(widest,.001)," m/s ","ok" if faults.is_empty() else "FAILED")
    quit(0 if faults.is_empty() else 1)
