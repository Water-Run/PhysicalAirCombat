# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise the district queues with a stationary aircraft, a displaced
## eye, a turn with no translation, a zoom, and an altitude-only change.
const GEO=preload("res://geo.gd")
const DISTRICT=preload("res://district.gd")
const CITY=preload("res://city.gd")
var faults:=0

func check(ok:bool,label:String)->void:
    if not ok:
        faults+=1
        push_error(label)

func _initialize()->void:
    var geo:=GEO.new()
    geo.set_origin([26.,119.,1000.])
    var zone:=DISTRICT.new()
    zone.origin=[26.,119.,0.]
    zone.east=geo.east_scale
    zone.north=geo.north_scale
    zone.started=true
    zone.materials=preload("res://urban_materials.gd").new()
    zone.unit=zone.materials.unit
    var eye:=Vector3(15000.,0.,0.)
    for z in [-5500.,4800.,8900.]:
        var point:=Vector2(eye.x,z)
        zone.pages.append({"point":point,"range":11660.,"node":null,"network":true})
        zone.block_pages.append({"center":point,"range":6450.,"extra":2322.,"band":0,
            "radius":1200.,"ceiling":100.,"object":null})
    zone.sync(geo,{},eye,Vector3.FORWARD,.8,1.,3800.)
    zone.buildings(0)
    zone.stream(eye,0)
    check(zone.need.size()==3 and zone.need.back().point.y==-5500.,"eye and cone priority")
    check(zone.pending_blocks.size()==2 and zone.pending_blocks.back().center.y==-5500.,"roof priority")
    check(zone.deck_coverage()==3070.,"priority changed actual coverage")
    zone.sync(geo,{},eye,Vector3.BACK,.8,.2,21000.)
    zone.buildings(0)
    zone.stream(eye,0)
    check(zone.need.size()==3 and zone.need.back().point.y==4800.,"stationary reverse turn")
    check(zone.pending_blocks.size()==3 and zone.pending_blocks.back().center.y==4800.,"telephoto range")
    var page:Dictionary=zone.block_pages.front()
    check(zone._block_mesh(page,5500.)==zone.unit,"resolved ridge removed")
    eye.y=10200.
    zone.sync(geo,{},eye,Vector3.DOWN,.8,1.,3800.)
    zone.buildings(0)
    check(zone.pending_blocks.size()==2 and zone._block_mesh(page,5500.)==zone.materials.flat_unit,
        "altitude removed a page or kept an unresolved ridge")
    zone.sync(geo,{},Vector3.ZERO,Vector3.FORWARD,.8)
    zone.buildings(0)
    zone.stream(Vector3.ZERO,0)
    check(zone.need.is_empty() and zone.pending_blocks.is_empty(),"stale camera queue")
    zone.free()
    _margins(11660.,21200.)
    _margins(4510.,10280.)
    _scan_progress()
    print("Lens streaming checks ",faults," errors")
    quit(1 if faults else 0)

func _margins(road:float,wall:float)->void:
    var zone:=DISTRICT.new()
    zone.started=true
    zone.loader=preload("res://road_stream.gd").new()
    zone.road_range=road
    zone.reach=wall
    # Visible in the renderer, but previously outside the request ring.
    for point in [[road+1579.,true],[wall+1769.,false]]:
        zone.pages.append({"point":Vector2(0.,-point[0]),"range":road if point[1] else wall,
            "node":null,"network":point[1]})
    zone.stream(Vector3.ZERO,0)
    check(zone.need.size()==2 and zone.approaching.is_empty(),"unrequested visible page")
    zone.pages.clear()
    for sign_ in [-1.,1.]:
        zone.pages.append({"point":Vector2(0.,sign_*(road+1580.+400.)),"range":road,
            "node":null,"network":true,"altitude":0.})
    zone.stream(Vector3(0.,0.,-300.),0)
    check(zone.need.is_empty() and zone.approaching.size()==1 and zone.approaching[0].point.y<0.,
        "prefetch must follow the eye")
    check(zone.deck_coverage()==road,"prefetch changed bridge coverage")
    var node:=MeshInstance3D.new()
    zone.add_child(node)
    node.hide()
    zone.pages[0].node=node
    zone.stream(Vector3(0.,0.,-399.),0)
    check(not node.visible,"page exposed outside its distance")
    zone.stream(Vector3(0.,0.,-401.),0)
    check(node.visible,"page remained hidden inside its distance")
    zone.free()

func _scan_progress()->void:
    var city:=CITY.new()
    var zones:Array[DISTRICT]=[]
    for i in 7:
        var zone:=DISTRICT.new()
        zone.code=str(i)
        zone.started=true
        zones.append(zone)
    # Zero allowance still admits the first district. Move farther than
    # both scan intervals so that every district is due on every pass.
    city._scan(zones,Vector3.ZERO,0)
    check(city.scans_due==0,"initial scan deferred")
    for i in zones.size():
        var eye:=Vector3(0.,0.,-(i+1)*300.)
        for zone in zones:zone.observer=eye
        city._scan(zones,eye,0)
        check(city.scans_due==zones.size()-1 and zones[i].scan_blocks.y==eye.z and
            zones[i].scanned_at.z==-eye.z,"distant district starved")
    zones.reverse()
    for zone in zones:zone.observer=Vector3(0.,0.,-2700.)
    city._scan(zones,Vector3(0.,0.,-2700.),0)
    check(zones.back().scanned_at.z==2700.,"scan resumed at an array index instead of the district")
    city._scan(zones,Vector3(0.,0.,-2700.),1000000)
    check(city.scans_due==0 and city.resume_scan.is_empty(),"idle scan did not settle")
    for zone in zones:zone.free()
    for node in [city.landmarks,city.railway,city.lamps,city.crossings,city.mouths,city.decks,city.islands]:
        node.free()
    city.free()
