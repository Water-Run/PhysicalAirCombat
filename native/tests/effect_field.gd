# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Presentation unit fixtures, never a source of flight outcomes.
const FX=preload("res://effects.gd")
const GEO=preload("res://geo.gd")
const POOL=preload("res://burns.gd")
var geo:=GEO.new()
var failed:=0
var checks:=0

func _initialize()->void:
    call_deferred("_run")

func check(ok:bool,message:String)->void:
    checks+=1
    if not ok:
        failed+=1
        push_error(message)

func _fire(fx:FX)->void:
    var hot:={"burnW":6.e6,"plumeW":4.5e6,"hotGasKg":.045,"airDensity":1.17}
    var centre:=Vector3(0.,4.,2.)
    var diameter:=0.
    for speed in [0.,150.,-150.]:
        fx.drift=Vector3.RIGHT*speed
        var r:=fx._burning_gas("source",hot,centre,Vector3.ZERO,1200.)
        var node:MeshInstance3D=fx.fuel_volumes.source
        var displacement:=node.position-centre
        var volume_scale:=absf(node.basis.determinant())
        check(is_equal_approx(volume_scale,pow(2.06*r,3.)),"elongation changed the gas volume")
        check(displacement.y>0. and signf(displacement.x)==signf(speed),"vent did not follow wind")
        check(node.to_local(centre).length()<.5,"detached flame root")
        if speed==0.:diameter=node.basis.z.length()
        else:check(node.basis.z.length()>diameter,"no crossflow elongation")
    check(POOL.tilt(Vector3.ZERO,2.,.74).is_zero_approx(),"stationary pool leaned")
    check(POOL.tilt(Vector3.RIGHT*5.,2.,.74)==-POOL.tilt(Vector3.LEFT*5.,2.,.74),"pool asymmetry")
    var plume:=Vector3(12.,0.,0.)
    check(FX.parcel_span(plume,6.,5.).length()>5.,"adjacent wide parcels separated")
    check(FX.parcel_span(plume,.4,.8).is_zero_approx(),"distant isolated fires joined")
    var point:=geo.geo(centre)
    var row:={"time":1.,"hz":480,"state":{"wind":[0.,5.,0.]},
        "own":{"end":1,"slot":0,"position":point,"angles":[0.,0.,0.],"velocity":[0.,0.,0.],"damage":[hot]}}
    hot.merge({"id":5,"detached":false,"vent":[-4.,0.,1.]})
    var cold:Dictionary=row.duplicate(true)
    cold.own.damage[0].merge({"plumeW":0.,"burnW":0.,"hotGasKg":0.,"mist":.8},true)
    cold.time=1.05
    var restart:Dictionary=row.duplicate(true)
    restart.time=1.1
    fx.recall([row,cold,restart],geo,null)
    check(fx.tracks.size()==3 and fx.tracks["fire0-5"].points.size()==1 and fx.tracks.has("mistfire0-5"),
        "smoke crossed the cold leak on seek")
    check(fx.fuel_volumes.size()==1,"history re-ignited an old volume")
    fx.tracks.clear()

func _events(fx:FX)->void:
    var packet:={"slot":0,"hz":480,"state":{},"own":{"slot":0,"velocity":[0.,0.,0.]}}
    var e:={"key":"impact","actor":0,"part":3,"seq":83,"tick":480,"fraction":.5,
        "position":[26.,119.,0.],"value":120.,"workJ":0.}
    fx.clock=1.051
    fx.drift=Vector3(10.,0.,0.)
    fx.hazard.light_energy=0.
    for key in ["impact","direct","water","part_impact","scrape","inert_contact","proximity"]:
        e.key=key
        fx._event(e,packet)
        check(fx.clouds.is_empty() and fx.bursts.is_empty(),"zero work emitted "+key)
    e.key="impact"
    e.workJ=6.e5
    e.ground={"loose":.06}
    fx._event(e,packet)
    var paved:float=fx.clouds[0].tint.a
    fx.clouds.clear()
    e.ground.loose=1.
    fx._event(e,packet)
    check(fx.clouds[0].tint.a>paved and fx.clouds[0].heat==0. and fx.bursts.is_empty(),"ground material conflated with ignition")
    fx.clouds.clear()
    e.key="water"
    fx._event(e,packet)
    check(fx.clouds[0].tint.b>fx.clouds[0].tint.r and fx.clouds[0].heat==0.,"spray became dust")
    var still:={"vel":fx.drift,"wind":fx.drift,"heat":0.}
    check(is_equal_approx(FX.aerosol_shift(still,.7).x,7.),"wind counted twice")
    fx.clouds.clear()
    e.key="direct"
    e.workJ=0.
    e.sourceJ=66880000.
    var instant:=FX.event_time(e,packet)
    check(is_equal_approx(instant,480.5/480.),"lost substep timestamp")
    check(FX.pulse_seconds(0.,101325.,340.)==0. and FX.pulse_seconds(e.sourceJ,0.,340.)==0.,"invalid pressure source")
    check(FX.pulse_seconds(e.sourceJ,60000.,340.)>FX.pulse_seconds(e.sourceJ,101325.,340.),"pressure did not affect size")
    fx._event(e,packet)
    fx._burst_volumes(geo)
    var node:MeshInstance3D=fx.fuel_volumes.release83
    check(fx.hazard.light_energy>0. and node.position.x>0. and fx.clouds.is_empty(),"free expansion needed a hit")
    var previous:=node.transform
    var energy:=fx.hazard.light_energy
    fx.hazard.light_energy=0.
    fx._burst_volumes(geo)
    check(node.transform==previous and fx.hazard.light_energy==energy,"paused volume changed")
    var row:={"own":{"end":1,"angles":[0.,0.,0.],"position":e.position},
        "state":{"wind":[0.,10.,0.]},"time":1.01,"hz":480,"events":[e]}
    fx.bursts.clear()
    fx.recall([row],geo,null)
    fx.clock=1.051
    fx._burst_volumes(geo)
    check(node.transform==previous and fx.bursts.size()==1,"seek changed gas radius or drift")
    fx.clock=5.
    fx._burst_volumes(geo)
    check(fx.bursts.is_empty(),"expired volume survived")
    e.tick=2400
    e.key="fuel_flash"
    e.fraction=0.
    e.seq=84
    fx._event(e,packet)
    fx._burst_volumes(geo)
    check(not fx.fuel_volumes.has("release84"),"second gas volume for fuel flash")

func _flow(fx:FX)->void:
    var p:={"strutMotion":[[0.,.01,0.,.4]],"wheelRate":[150.]}
    var tire:={"speed":60.,"point":[-3.,-1.,2.],"loadN":16500.}
    var s:={"tyres":[[tire]]}
    fx._tyre_trails(geo,Vector3.ZERO,Basis.IDENTITY,s,p)
    check(fx.tracks.is_empty(),"pure rolling made smoke on dry surface")
    fx.rain_mm_h=16.
    fx._tyre_trails(geo,Vector3.ZERO,Basis.IDENTITY,s,p)
    check(fx.tracks.has("tyre0-0"),"wet rolling gave no spray")
    fx.tracks.clear()
    fx.rain_mm_h=0.
    p.wheelRate[0]=0.
    tire.loadN=0.
    fx._tyre_trails(geo,Vector3.ZERO,Basis.IDENTITY,s,p)
    check(fx.tracks.is_empty(),"unloaded wheel smoked")
    tire.loadN=16500.
    fx._tyre_trails(geo,Vector3.ZERO,Basis.IDENTITY,s,p)
    check(fx.tracks.has("tyre0-0"),"no patch at loaded slipping tyre")
    var pos:=geo.local(fx.tracks["tyre0-0"].points[0][0])
    check(absf(pos.x+3.)<.001 and absf(pos.z-2.)<.001,"wrong tyre station")
    fx.tracks.clear()
    var actor:={"position":[26.,119.,0.],"end":0}
    var state:={"wind":[0.,0.,0.],"tas":145.,"wow":false,"vapor":[[0,1,[-4.,0.,0.],1.,true]]}
    for t in [5.,5.1,5.2]:
        fx.clock=t
        if t!=5.1:fx._air(geo,null,state,actor,Vector3.ZERO,Basis.IDENTITY)
        fx._finish_trails()
    check(fx.tracks.size()==2 and fx.tracks["lift_0_1"].points.size()==1,"condensation crossed dry gap")

func _wreck(fx:FX)->void:
    var group:={"id":4,"age":.29,"at":[26.,119.,0.],"fuel":130.,"work":2.e6,
        "hotGasKg":0.,"burnW":0.,"wet":false,"groundContact":false}
    var packet:={"wreckage":[group]}
    fx.hazard.light_energy=0.
    fx._shatter(packet,geo)
    check(fx.blasts.is_empty(),"dry airborne fragment emitted ground dust")
    group.groundContact=true
    fx._shatter(packet,geo)
    check(fx.blasts.size()==1 and fx.hazard.light_energy==0.,"contact work lit a dry fragment")
    group.hotGasKg=.4
    fx._shatter(packet,geo)
    check(fx.hazard.light_energy==0.,"stored heat and no measured combustion made a flash")
    group.burnW=8.e6
    fx._shatter(packet,geo)
    check(fx.hazard.light_energy>0.,"measured burning wreck had no light")
    group.wet=true
    fx.hazard.light_energy=0.
    fx._shatter(packet,geo)
    check(fx.hazard.light_energy==0.,"spray relit the pool")

func _weapons(fx:FX)->void:
    fx.clouds.clear()
    fx.bursts.clear()
    fx.clock=.01
    var row:={"hz":120,"own":{"slot":0},"events":[]}
    var event:={"key":"gun","actor":0,"tick":0,"seq":1,"axis":[0.,0.,-1.],"position":geo.geo(Vector3.ZERO),
        "muzzleJ":31000.,"carrier":[10.,0.,0.]}
    fx._event(event,row)
    fx.hazard.light_energy=0.
    fx.weapon_sparks.draw_at(geo,fx.clock,fx.hazard,1.)
    check(fx.weapon_sparks.count>0 and fx.hazard.position.z<0. and fx.hazard.light_energy>0.,"muzzle axis")
    var paused:=fx.weapon_sparks.records.duplicate()
    fx.weapon_sparks.draw_at(geo,fx.clock,fx.hazard,1.)
    check(paused==fx.weapon_sparks.records,"paused flash moved")
    fx.weapon_sparks.draw_at(geo,.15,fx.hazard,1.)
    check(fx.weapon_sparks.count==0,"stale muzzle flash")
    var strike:={"key":"surface","actor":0,"weapon":1,"tick":0,"seq":2,"position":event.position,"workJ":23000.,
        "ground":{"normal":[1.,0.,0.],"incoming":[-320.,0.,120.],"material":"masonry","normalJ":19000.,
            "loose":.28,"rain":0.,"silt":0.}}
    for material in ["masonry","water","concrete","earth","metal","mud"]:
        fx.clouds.clear()
        strike.ground.material=material
        fx._event(strike,row)
        check(fx.bursts.is_empty() and not fx.clouds.is_empty() and fx.clouds[0].vel.x>0.,"wrong face "+material)
        check(bool(fx.clouds[0].droplets)==(material in ["water","mud"]),"aerosol phase "+material)
        fx.weapon_sparks.draw_at(geo,.023,fx.hazard,1.)
        check(fx.weapon_sparks.count>0,"missing grains "+material)
        check(fx.weapon_sparks.bed.visible_instance_count>0,"no surface mark "+material)
        var detail:=preload("res://flight_history.gd").describe(strike)
        check(detail.contains("23.0 kJ") and not detail.contains("本机"),"surface impact charged to pilot")
    fx.weapon_sparks.draw_at(geo,3.,fx.hazard,1.)
    check(fx.weapon_sparks.bed.visible_instance_count==0 and fx.weapon_sparks.impulses.is_empty(),"stale surface effects")
    fx.clouds.clear()
    strike.workJ=0.
    fx._event(strike,row)
    check(fx.clouds.is_empty(),"zero work created dust")
    var round_:={"type":1,"id":11,"position":event.position,"velocity":[0.,0.,-700.],"tracer":false,"traceLight":0.}
    var packet:={"objects":[round_],"decoys":[]}
    fx._moving(packet,geo,0)
    var trail:=fx.sources[11].get_node("Tracer") as MeshInstance3D
    check(not trail.visible,"ordinary round glowed")
    round_.tracer=true
    round_.traceLight=1.
    fx._moving(packet,geo,0)
    check(trail.visible and trail.scale.y>1.,"tracer absent")
    round_.traceLight=0.
    fx._moving(packet,geo,0)
    check(not trail.visible,"spent tracer glowed")
    var motor:={"id":42,"velocity":[0.,0.,-400.],"axis":event.axis,"jet":[2.,.5,.076,0.],"jetWind":[2.,0.,0.]}
    fx._motor_wake(motor,geo,Vector3.ZERO,Vector3.BACK,1.5)
    check(not fx.tracks.has("object42"),"clean motor left persistent smoke")
    motor.jet[3]=.94
    fx._motor_wake(motor,geo,Vector3.ZERO,Vector3.BACK,1.5)
    check(fx.tracks.object42.points[0][5]==Vector3(2.,0.,0.),"local wind or ice missing")
    var span:=[]
    var times:=[]
    for i in 32:
        span.append(3. if i==0 else 12.)
        times.append(.004 if i==0 else .014)
    var ring:={"key":"proximity","actor":0,"tick":0,"seq":43,"position":event.position,"axis":event.axis,
        "arcStart":[1.,0.,0.],"arc":span,"arcSeconds":times,"reach":12.,"spread":"continuous"}
    fx._event(ring,row)
    fx._arcs(geo)
    var mesh:ImmediateMesh=fx.rings.back().node.mesh
    check(mesh.get_surface_count()==1 and mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()==30*24,"stopped sectors still bridged")
    fx.clock=.015
    fx._arcs(geo)
    check(mesh.get_surface_count()==0,"completed ring still drawing")

func _run()->void:
    var fx:=FX.new()
    root.add_child(fx)
    fx.open(null,0)
    fx.clock=1.
    _fire(fx)
    _events(fx)
    _flow(fx)
    _wreck(fx)
    _weapons(fx)
    fx.free()
    print("Effect field ",checks," checks, ",failed," errors")
    quit(1 if failed else 0)
