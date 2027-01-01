# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## The picture of the spray holds the water that the solver threw, whatever the
## frame rate, and nothing else.
##   godot --path native -s res://tests/water_spray.gd
const GEO=preload("res://geo.gd")
const SEA=preload("res://water_spray.gd")
var bad:=0

func expect(ok:bool,what:String)->void:
    if ok:return
    bad+=1
    printerr("FAILED ",what)

func pose(rows:Array)->Dictionary:
    return {"slot":0,"position":[24.5,119.5,3.],"waterline":1.,"velocity":[0.,0.,-50.],"spray":rows}

func run(hz:float,rows:Array)->Node3D:
    var geo:=GEO.new()
    var sea:Node3D=SEA.new()
    sea.open(null,2)
    root.add_child(sea)
    for k in int(2.*hz)+1:
        var now:=10.+k/hz
        sea.feed(0,pose(rows),geo,Vector3(0.,3.,-50.*k/hz),Basis.IDENTITY,now,Vector3(4.,0.,0.))
        sea.draw_at(geo,now,1.,Vector3.UP)
    return sea

func table(sea:Node3D)->Dictionary:
    var out:={}
    for i in sea.drops.visible_instance_count:
        var t:Transform3D=sea.drops.get_instance_transform(i)
        # Born at this time, with this seed.
        out["%.3f %.4f"%[sea.drops.get_instance_custom_data(i).r,t.basis.z.z]]=[t.origin,t.basis.z.y]
    return out

func _init()->void:
    var rows:=[[39,[5.,-1.6,-3.],[30.,20.,-32.],[0.,0.,1.],800.],[1,[.6,-1.4,-17.],[30.,20.,-32.],[0.,0.,2.],40.]]
    var slow:=run(30.,rows)
    var fast:=run(144.,rows)
    var a:=table(slow)
    var b:=table(fast)
    var mass:=0.
    for key in a:mass+=a[key][1]
    print("parcels %d and %d, %.0f kg drawn of %.0f kg thrown"%[a.size(),b.size(),mass,840.*2.])
    expect(absf(mass-1680.)<.05*1680.,"the parcels hold the mass of the sheets")
    var apart:=0.
    var shared:=0
    for key in a:
        if not b.has(key):continue
        shared+=1
        apart=maxf(apart,Vector3(a[key][0]).distance_to(b[key][0]))
    print("shared %d, farthest apart %.3f m"%[shared,apart])
    expect(shared>.95*a.size() and apart<.02,"the same parcels at 30 and 144 frames a second")
    expect(slow.foam.visible_instance_count>0,"work on the water leaves foam")
    var still:=run(60.,[])
    expect(still.drops.visible_instance_count==0 and still.foam.visible_instance_count==0,"no sheet, no spray")
    slow.reset()
    expect(slow.drops.visible_instance_count==0,"a jump back in time clears the water")
    print("water spray: %s"%("passed" if bad==0 else "%d failed"%bad))
    quit(1 if bad else 0)
