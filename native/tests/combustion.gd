# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run without a camera. Check current and archived readings, then the
## actual gas geometry and light driven by one paused and reheated site.
const FX=preload("res://effects.gd")
var failures:=0

func check(ok:bool,message:String)->void:
    if not ok:
        failures+=1
        push_error(message)

func _initialize()->void:
    call_deferred("run")

func run()->void:
    var dry:={"fire":.5,"burnW":0.,"plumeW":0.,"hotGasKg":0.}
    var cold:={"mistKg":4.,"burnW":0.,"hotGasKg":0.}
    var old:={"fire":.35}
    check(FX.flame_level(dry,148.)==0. and FX.flame_level(cold,148.)==0.,"cold plume lit")
    check(FX.flame_level(old,148.)==.35,"legacy fire missing")
    var retained:={"fire":.24,"burnW":0.,"hotGasKg":.024}
    var archived:=FX.plume_power(retained,148.)
    check(archived>0. and FX.flame_level(retained,148.)>0.,"old cooling plume lost")
    retained.plumeW=archived
    check(FX.plume_power(retained,12.)==archived,"recorded rate changed with camera or airspeed")
    var fx:=FX.new()
    root.add_child(fx)
    fx.open(null,0)
    fx.clock=2.
    var origin:=Vector3(1.,.5,0.)
    var air:=Vector3(60.,0.,-135.)
    var radius:=fx._burning_gas("wing",retained,origin,air,1200.)
    var lamp:float=fx.hazard.light_energy
    check(radius>.0 and lamp>.0,"missing residual heat")
    var previous:=radius
    for step in 12:
        var fraction:=pow(.5,step+1)
        var sample:={"burnW":0.,"hotGasKg":.024*fraction,"plumeW":archived*fraction}
        var next:=fx._burning_gas("wing",sample,origin,air,1200.)
        check(next>0. and next<previous,"abrupt cutoff or relight while cooling")
        previous=next
    check(fx._burning_gas("wing",dry,origin,air,1200.)==0.,"exhausted site remained visible")
    fx.hazard.light_energy=0.
    var replay:=fx._burning_gas("wing",retained,origin,air,1200.)
    check(is_equal_approx(replay,radius) and is_equal_approx(fx.hazard.light_energy,lamp),
          "seek changed plume energy")
    check(fx.fuel_volumes.size()==1,"repeated paused sample duplicated gas")
    fx.free()
    print("Combustion checks ",failures," errors")
    quit(0 if failures==0 else 1)
