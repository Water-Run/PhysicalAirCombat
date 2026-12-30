# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const EYE=preload("res://camera.gd")
const DISPLAY=preload("res://hud.gd")
var failed:=false
var error:=0.
var peak:=0.
var worst_vertical:=0.

func check(ok:bool,reason:String)->void:
    if not ok:
        push_error(reason)
        failed=true

func _initialize()->void:
    var camera:=EYE.new()
    root.add_child(camera)
    # Limit bank response in level-reference chase view. Quaternion
    # interpolation between level and inverted used to flip by ~180 degrees.
    for rate in [-271.,-83.,152.,339.]:
        var prior:=Basis.IDENTITY
        for k in range(1440):
            var body:=Basis.from_euler(Vector3(.173,-.061*k/60.,deg_to_rad(rate*k/60.)))
            var next:=camera.transport(body,1./60.,k==0)
            if k:
                var offset:=next.get_rotation_quaternion().angle_to(prior.get_rotation_quaternion())
                peak=maxf(peak,rad_to_deg(offset))
            prior=next
    check(peak<3.1,"bank-follow discontinuity")
    var prev:=Basis.IDENTITY
    for i in range(2160):
        var mat:=Basis.from_euler(Vector3(deg_to_rad(i*.528),-.341,deg_to_rad(i*1.175)))
        var result:=camera.transport(mat,1./120.,i==0)
        if i:
            worst_vertical=maxf(worst_vertical,rad_to_deg(prev.get_rotation_quaternion().angle_to(
                result.get_rotation_quaternion())))
        check(result.is_finite() and absf(result.determinant()-1.)<.0002,"non-orthonormal reference")
        prev=result
    check(worst_vertical<2.6,"zenith or nadir discontinuity")
    var data:=ProjectSettings.globalize_path("res://../data")
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data):
        push_error("Flight inventory unavailable")
        quit(2)
        return
    var info:Dictionary=JSON.parse_string(sim.exchange('{"op":"info"}'))
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var inventory:=preload("res://aircraft_inventory.gd").scan(info.aircraft,profiles,data)
    sim.close()
    check(not inventory.pilots.is_empty(),"no registered cockpit")
    for model in inventory.pilots:
        var path:String="res://generated/"+model+".pit.scn"
        var plane:Node3D=load(path).instantiate()
        var lens:MeshInstance3D
        for node in plane.find_children("*","MeshInstance3D",true,false):
            if node.get_meta("surface","")=="combiner":
                lens=node
                break
        if model in ["H-6N","B737-800"]:
            # The current navigation-only glass deck has two banks of
            # LCDs and no verified optical combiner. Check that distinction.
            check(lens==null,"unverified collimator on "+model)
            var panels:=0
            for panel in plane.find_children("*","MeshInstance3D",true,false):
                if panel.get_meta("surface","") in ["primary","rpm_pair","powerplant","alpha_g"]:panels+=1
            check(panels==6,"missing flight instruments on "+model)
            plane.free()
            continue
        check(lens!=null,"missing lens "+model)
        if lens==null:
            plane.free()
            continue
        var combiner:=lens.transform
        var parent:=lens.get_parent()
        while parent!=plane:
            combiner=parent.transform*combiner
            parent=parent.get_parent()
        var aperture:=lens.mesh.get_aabb()
        var tested:=0
        for x in [-.07,-.04,0.,.04,.07]:
            for y in [-.042,.0,.042]:
                for z in [-.05,.0,.075]:
                    var pupil:=Vector3(x,y,z)
                    for bearing in [-6.,-4.5,-3.,-1.5,0.,1.5,3.,4.5,6.]:
                        for altitude in [-5.,-2.5,0.,2.5,5.]:
                            var ray:=DISPLAY.direction(bearing,altitude)
                            var normal:=combiner.basis.z
                            var distance:=normal.dot(combiner.origin-pupil)/normal.dot(ray)
                            var world_pt:=pupil+ray*distance
                            var glass_pt:=combiner.affine_inverse()*world_pt
                            if absf(glass_pt.x)>aperture.size.x*.454 or absf(glass_pt.y)>aperture.size.y*.46:
                                continue
                            var incoming:=combiner.basis*(glass_pt-(combiner.affine_inverse()*pupil))
                            var offsets:=DISPLAY.body_slope(incoming)-DISPLAY.body_slope(ray)
                            error=maxf(error,offsets.length()*1000.)
                            tested+=1
        print("Combiner ",model,"  rays ",tested," worst mrad ",error)
        check(tested>350 and error<.002,"collimation projection drift")
        plane.free()
    print("Camera transport  roll step ",peak,"  vertical step ",worst_vertical)
    quit(1 if failed else 0)
