# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Verify the two paused projections against the actual 3-D inspection.
## Use symmetric, reversible material faults without private recordings.
const PAUSE=preload("res://pause_sheet.gd")
const RIG=preload("res://rig.gd")
const C=preload("res://carbon.gd")
class Host:
    extends Node
    var ownship:RIG
    var physical=null
var scene:=Host.new()
var sheet:=PAUSE.new()
var api:RefCounted
var fails:=0

func check(ok:bool,msg:String)->void:
    if ok:return
    push_error(msg)
    fails+=1

func _initialize()->void:
    api=ClassDB.instantiate("FlightRuntime")
    if DisplayServer.get_name()=="headless" or api==null or not api.open(ProjectSettings.globalize_path("res://../data")):
        quit(2)
        return
    call_deferred("run")

func settle()->void:
    for _t in 4:await RenderingServer.frame_post_draw

func halves(img:Image)->Vector2:
    var result:=Vector2.ZERO
    var mid:=img.get_height()/2
    var view:=sheet.model_view
    var plan:Dictionary=view.mesh.asset.get_meta("plan")
    var cam:Camera3D=view.projections[true][0].get_camera_3d()
    var start:=float(plan.ribs[int(plan.division)][0])*img.get_width()/cam.size
    for y in img.get_height():
        if abs(y-mid)<start+2.:continue
        for x in img.get_width():result[int(y>=mid)]+=img.get_pixel(x,y).a
    return result

func run()->void:
    var mission:={"aircraft":"J-8I","scenario":0,"hour":12.,"loadout":3,"fuel":.75,"runway":0}
    var result:Dictionary=JSON.parse_string(api.exchange(JSON.stringify({"op":"start","config":mission})))
    if not result.get("ok",false):quit(2);return
    var damage:PackedFloat32Array=api.skin_field(0)
    root.add_child(scene)
    scene.ownship=RIG.new()
    scene.add_child(scene.ownship)
    if not scene.ownship.open(mission.aircraft):quit(2);return
    root.add_child(sheet)
    sheet.scene=scene
    sheet.interest=2
    sheet.mission=mission
    sheet.size=Vector2(1470,834)
    sheet.ui=Control.new()
    C.full(sheet,sheet.ui)
    C.divider(sheet.ui,0,0,1470,834,C.BASE)
    sheet.overview=Control.new()
    C.place(sheet.ui,sheet.overview,12.,46.,324.,572.)
    var original:=PackedByteArray()
    var rig_id:=0
    for step in 3:
        var which:=6 if step==1 else 5
        var f:=result.duplicate(true)
        f.recorded_fields={int(f.slot):damage}
        f.own.damage.append({"id":which,"health":.0,"detached":true,"fire":.0,"lostSkin":1.})
        sheet.packet=f
        sheet._snapshot()
        sheet._overview()
        if step==0:
            await settle()
            sheet._structure(363.,80.,1082.,729.)
            rig_id=sheet.model_view.mesh.get_instance_id()
        var view:=sheet.model_view
        check(view.mesh.get_instance_id()==rig_id and view==sheet.inspection,"rebuilt the rig for a thumbnail")
        check(view.mesh.last_lattice==damage,"used a live field instead of the replay snapshot")
        check(not view.mesh.parts[which].visible and view.mesh.parts[11-which].visible,"stale detached section")
        await settle()
        for top in [true,false]:
            var pair:Array=view.projections[top]
            check(pair.size()==2,"missing outline viewport")
            check(pair[0].find_world_3d()==view.stage.find_world_3d(),"different aircraft world")
            check(pair[1].find_world_3d()==view.reference_stage.find_world_3d(),"different original envelope")
            var camera:Camera3D=pair[0].get_camera_3d()
            check(camera.global_basis.x.dot(Vector3.BACK)>.999,"nose must point left")
            check(camera.global_basis.y.dot(Vector3.RIGHT if top else Vector3.UP)>.999,"mirrored inspection")
        var top_view:SubViewport=view.projections[true][0]
        var silhouette:=top_view.get_texture().get_image()
        var solid:=halves(silhouette)
        var lost:=halves(view.projections[true][1].get_texture().get_image())
        print(which," solid ",solid," missing ",lost)
        var side:=0 if which==6 else 1
        check(solid[side]<.1*solid[1-side] and lost[side]>20. and lost[1-side]<.1*lost[side],
            "wing silhouette disagrees with missing outline")
        if step==0:
            original=silhouette.get_data()
            view.mesh.hide()
            await settle()
            check(original==top_view.get_texture().get_image().get_data(),"frozen projection still rendering")
            view.mesh.show()
        if step==2:
            var old:=Image.create_from_data(silhouette.get_width(),silhouette.get_height(),false,silhouette.get_format(),original)
            check(halves(old).distance_to(solid)<.1,"stale geometry on backward seek")
    scene.queue_free()
    sheet.queue_free()
    api.close()
    await process_frame
    quit(1 if fails else 0)
