# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise the material assignment, movement and wet/dry replay path.
## Use seat_sight.gd --rain --mask --check for the rendered result.
const RIG=preload("res://rig.gd")
const PANES:={"MiG-29A":2,"F-20":2,"B737-800":6,"F-15C":2,"B-52H":1,
    "Su-15TM":2,"F-CK-1A":1,"J-7G":2,"J-8I":2,"J-10A":2,"J-12":2,
    "H-6N":1,"Lightning-F6":2,"Mirage-2000-5":2}
var failed:=false
var checks:=0

func _initialize()->void:
    call_deferred("run")

func require(ok:bool,message:String)->void:
    checks+=1
    if not ok:
        failed=true
        push_error(message)

static func seat(rig:Node3D,id:String)->void:
    rig.flight_deck=RIG.PILOT_VIEW.new()
    rig.add_child(rig.flight_deck)
    rig.flight_deck.position=rig.eye
    rig.flight_deck.open(id)

func windows(id:String)->void:
    var rig:=RIG.new()
    root.add_child(rig)
    preload("res://tests/every_seat.gd").unlock()
    var built:=rig.open(id,true)
    # Types flown by the computer have no deck in the game yet. Their glass
    # still has to be right for the day they get one.
    if built and rig.flight_deck==null:seat(rig,id)
    if not built:
        require(false,id+" missing cockpit")
        rig.free()
        return
    rig.inside(true)
    var deck:=rig.flight_deck
    require(deck.glazing.size()==PANES[id],id+" pane groups")
    var dry:Dictionary[MeshInstance3D,Material]={}
    var original:Dictionary[MeshInstance3D,Transform3D]={}
    for pane in deck.glazing:
        var glass:MeshInstance3D=pane.window
        dry[glass]=glass.get_active_material(0)
        original[glass]=deck.global_transform.affine_inverse()*glass.global_transform
        require(glass.get_parent().get_meta("label","") not in ["instrument cluster","collimator"],id+" film on optics")
        require(pane.shader.get_shader_parameter("from_window").is_equal_approx(original[glass]),id+" unregistered pane")
    var fitted:=id in ["B737-800","H-6N","B-52H"]
    require(deck.sweeps.size()==(2 if fitted else 0),id+" wiper count")
    var p:={"canopy":.0,"wipe":.57,"escape":{}}
    var wet:={"time":23.,"windscreen":{"water":.016,"travel":.417,"rate":.209,"bead":.0004,"turns":2.5,
        "panes":[[.004,0.,.0003,1.5,.2,.1],[.005,0.,.0003,1.6,.2,.1],[.006,0.,.0002,1.7,.3,.2]]}}
    if fitted:wet.windscreen.strips="!1?A!1?A!1?A!1?A"
    deck._laminate(wet,p)
    var moved:=0
    for part in deck.moving:
        if part.label in ["canopy arch","canopy hinge"]:
            p.canopy=.72
            deck.cover_pose(part.node,part.base,p)
    deck._laminate(wet,p)
    for pane in deck.glazing:
        var glass:MeshInstance3D=pane.window
        var film:ShaderMaterial=pane.shader
        if not (deck.global_transform.affine_inverse()*glass.global_transform).is_equal_approx(original[glass]):
            moved+=1
        require(glass.get_active_material(0)==film,id+" missing coating")
        var faces:PackedVector4Array=film.get_shader_parameter("face_state")
        require(faces.size()==4 and is_equal_approx(faces[0].x,.016) and is_equal_approx(faces[1].x,.004) and
            is_equal_approx(faces[3].y+faces[3].x,.006),id+" water of each side of the canopy")
        require(film.get_shader_parameter("from_window").is_equal_approx(original[glass]),id+" film not tied to glass")
        if fitted:
            require(film.get_shader_parameter("sweep_pattern"),id+" wiper sectors")
            var first:Vector4=film.get_shader_parameter("liquid")[0]
            require(first.is_equal_approx(Vector4(0.,16.,30.,32.)/89.),id+" wiper reservoir mapping")
    require(moved==(0 if id in ["B737-800","B-52H","H-6N"] else 1),id+" fixed and moving panes")
    deck._laminate({"time":5.,"windscreen":{"ice":.08}},p)
    for pane in deck.glazing:
        require(pane.shader.get_shader_parameter("film").is_equal_approx(Vector4(0.,.08,0.,5.)),id+" rewind film")
        if fitted:require(not pane.shader.get_shader_parameter("sweep_pattern"),id+" stale wiper sectors")
    deck._laminate({"time":0.},p)
    for mesh in dry:require(mesh.get_active_material(0)==dry[mesh],id+" dry material did not return")
    rig.free()

func run()->void:
    for id in PANES:windows(id)
    print("Cabin glass ",PANES.size()," aircraft ",checks," checks")
    quit(1 if failed else 0)
