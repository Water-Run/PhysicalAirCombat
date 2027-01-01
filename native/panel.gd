# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Gauges are rigid needles rotating behind separate cover glass, plus one
## offscreen atlas for the two flight instruments and powered CRT surfaces.

const DISPLAY_OPTICS=preload("res://hud.gd")
const PROJECTION=preload("res://shaders/collimator.gdshader")
const SCREENS = preload("res://screens.gd")
const IDF_INSTRUMENTS=preload("res://idf_instruments.gd")
var auxiliary_windows:Array[ShaderMaterial]=[]
const STRATO=preload("res://strato_displays.gd")
const REGIONS = {"alpha_g":Vector4(0,2./3.,.328125,336./1536.),
    "rpm_pair":Vector4(.5,1./3.,.5,1./3.), "checks":Vector4(.556640625,2./3.,.421875,1./3.),
    "tape":Vector4(.34765625,2./3.,.1953125,1./3.),"primary":Vector4(0,0,1,2./3.),"powerplant":Vector4(0,2./3.,.5,1./3.),
    "eagle_repeat":Vector4(.5,1184./1536.,.5,104./1536.),
    "alerts":Vector4(.5,2./3.,.5,118./1536.)}
var collimator:SubViewport
var symbology:DISPLAY_OPTICS
var luminous:MeshInstance3D
var photometry:ShaderMaterial
var brilliance:=1.
var mig:=false
var metric:=false
var foreplane_panel:=false
var finback_panel:=false
var flagon_panel:=false
var lightning_panel:=false
var nanchang_panel:=false
var chingkuo_panel:=false
var badger_panel:=false
var transport_panel:=false
var strato_panel:=false
const NG_DISPLAY=preload("res://ng_displays.gd")
const NG_REGIONS:={
    "primary":Vector4(0.,0.,.5,1./3.),
    "rpm_pair":Vector4(.5,0.,.5,1./3.),
    "powerplant":Vector4(0.,1./3.,.5,1./3.),
    "alpha_g":Vector4(.5,1./3.,.5,1./3.),
    "checks":Vector4(0.,2./3.,.5,1./3.),
    "alerts":Vector4(.5,2./3.,.5,26./1536.),
    "tape":NG_DISPLAY.STANDBY_REGION}
var mirage_panel:=false
var sheet:SubViewport
var instrument:Control
var asset:Node3D
var needles:Array[Dictionary]=[]
var moving:Array[Dictionary]=[]
var backlit:Array[MeshInstance3D]=[]
var indicators:Array[MeshInstance3D]=[]
var alarm_lights:Array[Dictionary]=[]
var strato_lamps:Array[Dictionary]=[]
var nanchang_lamps:Dictionary={}
var leg_lamps:Array[Dictionary]=[]
var warning_strip:Dictionary={}
var clock:=-1.
var drawn:=-1.
var pointer_meshes:Array[ArrayMesh]=[]
const GLASS=preload("res://shaders/glass.gdshader")
const FILM=preload("res://shaders/laminate.gdshader")
# The instrument team also builds protective glass for the gauges and
# collimators. Only panes on the pressure boundary receive the water film.
const WINDOWS:=["fixed windshield","windscreen","windscreen bow","glazing",
    "bubble canopy","bubble shell","moving canopy","one-piece hood","hood frame","sliding canopy"]
var glazing:Array[Dictionary]=[]
var sweeps:Array[Dictionary]=[]
var glazed:=false
var rain_table:RefCounted
var power:=false
var lighting:=false
var displays:Array[ShaderMaterial]=[]

func open(model:String) -> void:
    mig=model=="MiG-29A"
    foreplane_panel=model=="J-10A"
    finback_panel=model=="J-8I"
    flagon_panel=model=="Su-15TM"
    lightning_panel=model=="Lightning-F6"
    nanchang_panel=model=="J-12"
    chingkuo_panel=model=="F-CK-1A"
    badger_panel=model=="H-6N"
    mirage_panel=model=="Mirage-2000-5"
    transport_panel=model=="B737-800"
    strato_panel=model=="B-52H"
    metric=model in ["MiG-29A","J-7G","J-10A","J-12"] or finback_panel or badger_panel or flagon_panel
    sheet=SubViewport.new()
    sheet.size=Vector2i(1024,1536)
    sheet.disable_3d=true
    sheet.render_target_update_mode=SubViewport.UPDATE_DISABLED
    sheet.transparent_bg=false
    add_child(sheet)
    if strato_panel:instrument=STRATO.new()
    elif badger_panel:instrument=preload("res://badger_displays.gd").new()
    else:instrument=NG_DISPLAY.new() if transport_panel else preload("res://mirage_displays.gd").new() if mirage_panel else SCREENS.new()
    instrument.russian=mig or flagon_panel
    instrument.chinese=model in ["J-7G","J-10A","J-12"] or finback_panel or badger_panel
    instrument.paired_metric=badger_panel
    instrument.metric=metric
    if foreplane_panel:instrument.metric_fuel_scale_kg=3860.
    if badger_panel:instrument.metric_fuel_scale_kg=39200.
    instrument.size=Vector2(sheet.size)
    sheet.add_child(instrument)
    var pack:PackedScene=load(preload("res://components/registry.gd").cockpit(model))
    asset=pack.instantiate()
    add_child(asset)
    pointer_meshes=[_build_needle(false),_build_needle(true)]
    _scan(asset)
    var boundary:=AABB()
    # The baked deck includes the lower coaming and the framing beyond
    # the sill. Older packs without extents can still use the glass.
    var extent:Array=asset.get_meta("extent",[])
    if extent.size()==2:
        for p in extent:boundary=boundary.expand(Vector3(p[0],p[1],p[2]))
    else:
        for pane in glazing:boundary=boundary.merge(pane.region)
    for pane in glazing:
        pane.shader.set_shader_parameter("cabin_centre",boundary.get_center())
        pane.shader.set_shader_parameter("cabin_half",boundary.size*.5)
    if sweeps.size()==2:
        for pane in glazing:
            var m:ShaderMaterial=pane.shader
            for brush in sweeps:
                var step:Dictionary=brush.motion
                m.set_shader_parameter("left_motor" if brush.side<0 else "right_motor",
                    brush.rest.affine_inverse())
                m.set_shader_parameter("blade",Vector3(step.min_radius,step.max_radius,step.swing))

func _scan(node:Node3D) -> void:
    var tag:=str(node.get_meta("label",""))
    var mat:=str(node.get_meta("surface",""))
    if strato_panel:
        if tag=="cockpit structure":
            set_meta("crew_yaw_deg",node.get_meta("motion",{}).get("crew_yaw_deg",[]))
        if mat.begins_with("strato lamp ") and node is MeshInstance3D:
            strato_lamps.append({"node":node,"key":mat.trim_prefix("strato lamp ")})
    if node is VisualInstance3D:
        node.layers=4
    if tag.begins_with("switch ") or tag in ["throttle lever","stick pivot","rudder pedal","undercarriage lever","canopy arch","canopy hinge","hood stay","ejection seat",
            "trim hat","pitch trim","roll trim","yaw trim","flap selector","speed brake lever","control column","control wheel"]:
        moving.append({"label":tag,"node":node,"base":node.transform,
            "key":tag.trim_prefix("switch "),"engine":int(node.get_meta("engine",0)),
            "side":float(node.get_meta("side",signf(node.position.x)))})
    if mat=="combiner" and node is MeshInstance3D:
        _install_combiner(node)
    elif node is MeshInstance3D and node.mesh!=null:
        var surface_material:=node.get_active_material(0) as ShaderMaterial
        if surface_material!=null and surface_material.shader==GLASS:
            var frame:=str(node.get_parent().get_meta("label",""))
            if frame in WINDOWS or frame.begins_with("flat pane "):
                var film:=ShaderMaterial.new()
                film.shader=FILM
                film.render_priority=4
                for prop in ["tint","weight","polish"]:
                    film.set_shader_parameter(prop,surface_material.get_shader_parameter(prop))
                # Keep a material point fixed to the pane as it opens.
                # A camera turn or a reverse seek cannot slide the film.
                var rest:=global_transform.affine_inverse()*node.global_transform
                var area:AABB=rest*node.get_aabb()
                var centre:=area.get_center()
                var cab:=frame=="glazing" or frame.begins_with("flat pane ")
                film.set_shader_parameter("from_window",rest)
                film.set_shader_parameter("section",Vector4(centre.x,area.position.y,area.size.x*.5,float(cab)))
                glazing.append({"window":node,"shader":film,"region":area})
    if tag=="windshield wiper" and node.has_meta("motion"):
        sweeps.append({"node":node,"initial":node.transform,"motion":node.get_meta("motion"),
            "rest":global_transform.affine_inverse()*node.global_transform,
            "side":int(node.get_meta("side",0))})
    if chingkuo_panel and mat in IDF_INSTRUMENTS.REGIONS and node is MeshInstance3D:
        var window_shader:ShaderMaterial=node.get_active_material(0)
        window_shader.set_shader_parameter("screen_tex",sheet.get_texture())
        window_shader.set_shader_parameter("screen_rect",IDF_INSTRUMENTS.REGIONS[mat])
        auxiliary_windows.append(window_shader)
    if mat in REGIONS and node is MeshInstance3D:
        var shader:ShaderMaterial=node.get_active_material(0)
        if mirage_panel and mat=="primary":
            # Only the high central optic is collimated. The three lower
            # panels use the ordinary UV display and the same atlas.
            var bounds:Vector3=node.get_aabb().size
            shader=ShaderMaterial.new()
            shader.shader=load("res://shaders/mirage_hld.gdshader")
            shader.set_shader_parameter("aperture_m",Vector2(bounds.x,bounds.y))
            shader.set_shader_parameter("reference_eye",node.to_local(global_position))
            node.material_override=shader
        displays.append(shader)
        shader.set_shader_parameter("screen_tex",sheet.get_texture())
        # The single-seat J-10A has a dedicated attitude screen beside
        # navigation and engine screens, not a four-instrument mosaic.
        var region:Vector4=REGIONS[mat]
        if transport_panel:
            region=NG_REGIONS[mat]
            shader.set_shader_parameter("crt",false)
        if foreplane_panel and mat=="primary":region=Vector4(0,0,.5,1./3.)
        if badger_panel:
            # Both stations see attitude, route and the two-engine page.
            if mat=="tape":region=Vector4(0,1./3.,.5,1./3.)
            elif mat=="eagle_repeat":region=Vector4(.5,.75,.5,.25)
            elif mat=="alpha_g":region=Vector4(0,2./3.,.5,1./3.)
            elif mat=="checks":region=Vector4(.5,1./3.,.5,1./3.)
            elif mat=="primary":region=Vector4(0,0,.5,1./3.)
            elif mat=="rpm_pair":region=Vector4(.5,1./3.,.5,1./3.)
            shader.set_shader_parameter("crt",false)
        if strato_panel:
            region=STRATO.region(mat)
            shader.set_shader_parameter("crt",mat in STRATO.CELLS)
        if nanchang_panel:
            region=Vector4(.5 if mat=="powerplant" else 0.,0.,.5,1./3.)
        if finback_panel or flagon_panel or lightning_panel:
            # The round radar, attitude and compass apertures sample
            # individual instruments. Engine channels have separate hands.
            match mat:
                "primary":region=Vector4(0,1./3.,.5,1./3.)
                "rpm_pair":region=Vector4(0,0,.5,1./3.)
                "powerplant":region=Vector4(.5,0,.5,1./3.)
        if mirage_panel:
            # The raised central display is distinct from the lower map.
            # Both side panels keep their own square area in the atlas.
            match mat:
                "primary":region=Vector4(0,1./3.,.5,1./3.)
                "rpm_pair":region=Vector4(.5,1./3.,.5,1./3.)
                "alpha_g":region=Vector4(0,0,.5,1./3.)
                "powerplant":region=Vector4(.5,0,.5,1./3.)
            if mat!="primary":shader.set_shader_parameter("crt",false)
        if chingkuo_panel:
            # Left radar and right navigation displays, independent of
            # the mechanical standby stack and twin engine indicators.
            match mat:
                "primary":region=Vector4(0,1./3.,.5,1./3.)
                "rpm_pair":region=Vector4(.5,1./3.,.5,1./3.)
                "alpha_g":region=Vector4(0,0,.5,1./3.)
                "powerplant":region=Vector4(.5,0,.5,1./3.)
        shader.set_shader_parameter("screen_rect",region)
    if mat in ["engraving","legend"] and node is MeshInstance3D:
        backlit.append(node)
    if mat=="green lights":
        indicators.append(node)
    if mat.begins_with("gear leg ") and node is MeshInstance3D:
        leg_lamps.append({"node":node,"index":int(mat.trim_prefix("gear leg "))})
    if mat.begins_with("nanchang lamp ") and node is MeshInstance3D:
        nanchang_lamps[mat.trim_prefix("nanchang lamp ")]=node
    if mat.begins_with("delta annunciator ") and node is MeshInstance3D:
        warning_strip[mat.trim_prefix("delta annunciator ")]=node
    if mat.begins_with("flagon lamp ") and node is MeshInstance3D:
        warning_strip[mat.trim_prefix("flagon lamp ")]=node
    if mat in ["master warning","master caution"] and node is MeshInstance3D:
        alarm_lights.append({"node":node,"warn":mat=="master warning"})
    for child in node.get_children():
        if child is Node3D:
            _scan(child)
    if node.has_meta("pointers"):
        for dial in node.get_meta("pointers"):
            _needle(node,dial,false)
            if dial.dual:
                _needle(node,dial,true)

func _install_combiner(glass:MeshInstance3D)->void:
    var geometry:Array=glass.get_meta("optics")
    var bounds:=Vector2(geometry[0],geometry[1])
    var offset:=float(geometry[2])
    var dims:=Vector2i(1024,768) if OS.has_feature("mobile") else Vector2i(1536,1152)
    collimator=SubViewport.new()
    collimator.name="Symbol generator"
    collimator.size=dims
    collimator.disable_3d=true
    collimator.transparent_bg=true
    collimator.render_target_update_mode=SubViewport.UPDATE_DISABLED
    add_child(collimator)
    symbology=preload("res://mirage_hud.gd").new() if mirage_panel else DISPLAY_OPTICS.new()
    symbology.configure(bounds,offset,dims)
    collimator.add_child(symbology)
    luminous=MeshInstance3D.new()
    luminous.name="Collimated virtual image"
    luminous.layers=4
    luminous.mesh=glass.mesh
    luminous.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    luminous.visible=false
    glass.add_child(luminous)
    photometry=ShaderMaterial.new()
    photometry.shader=PROJECTION
    photometry.render_priority=10
    photometry.set_shader_parameter("body_from_glass",global_transform.affine_inverse()*glass.global_transform)
    photometry.set_shader_parameter("symbols",collimator.get_texture())
    photometry.set_shader_parameter("tangent_half",bounds)
    photometry.set_shader_parameter("axis_y",offset)
    photometry.set_shader_parameter("texel",Vector2.ONE/Vector2(dims))
    photometry.set_shader_parameter("eye_box",Vector2(geometry[3],geometry[4]))
    var tint:=Vector3(.118,1.11,.164) if mig else Vector3(.067,1.05,.303)
    if finback_panel or nanchang_panel or flagon_panel or lightning_panel:tint=Vector3(1.18,.495,.052)
    photometry.set_shader_parameter("phosphor",tint)
    luminous.material_override=photometry

func _build_needle(short:bool) -> ArrayMesh:
    var tool:=SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var outline:=[Vector2(-.031,-.19),Vector2(-.042,.536),Vector2(-.022,.832),Vector2(0,.926),
        Vector2(.022,.832),Vector2(.042,.536),Vector2(.031,-.19)]
    var mat:=StandardMaterial3D.new()
    mat.albedo_color=Color("eba342") if short else Color("fff3dc")
    mat.metallic=.16
    mat.roughness=.43
    mat.emission_enabled=true
    mat.emission=mat.albedo_color
    mat.emission_energy_multiplier=.24
    mat.cull_mode=BaseMaterial3D.CULL_DISABLED
    tool.set_material(mat)
    for i in range(1,outline.size()-1):
        for j in [0,i,i+1]:
            tool.set_normal(Vector3.BACK)
            tool.add_vertex(Vector3(outline[j].x,outline[j].y,0))
    return tool.commit()

func _needle(parent:Node3D,d:Dictionary,minor:bool) -> void:
    var needle:=MeshInstance3D.new()
    parent.add_child(needle)
    needle.layers=4
    needle.name="Hand_"+d.key+("_short" if minor else "")
    needle.mesh=pointer_meshes[int(minor)]
    needle.position=Vector3(d.x,d.y,d.z+(.00033 if minor else 0.))
    needle.scale=Vector3(d.r*(1.38 if minor else 1.),d.r*(.68 if minor else 1.),1.)
    # The pointer of a vertical scale lies across the slot and slides along it.
    if d.has("slide"):needle.scale=Vector3(d.r*3.,d.r,1.)
    needle.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    needles.append({"node":needle,"dial":d,"minor":minor,"angle":0.})

func value(d:Dictionary,s:Dictionary,pose_:Dictionary,minor:bool) -> float:
    var key:String=d.key
    if not d.mech and not s.powered:
        return d.lo
    if flagon_panel:
        match key:
            "alt":return 5.+s.altitude*(.001 if minor else .01)
            "flaps":return rad_to_deg(float(pose_.servos[0 if not minor else 1][0]))
            "cabinAlt":
                var ratio:=maxf(.001,float(pose_.get("cabinPa",101325.))/101325.)
                return 44.33*(1.-pow(ratio,.190263))
            "egtPair":return s.engines[1 if minor else 0].egt*.01
            "rpm0","rpm1":
                var engine:Dictionary=s.engines[0 if key=="rpm0" else 1]
                return engine.n1 if minor else engine.n2
            "hyd0","hyd1":return s.pressure[0 if key=="hyd0" else 1]*215.
            "oil0","oil1":return s.engines[0 if key=="oil0" else 1].oil*.070307
            "clock":return 6.+float(s.time)/(3600. if minor else 300.)
    match key:
        "kts":return s.cas*1.94384449
        "heavy_fuel":return s.fuel*.00220462
        "cabin":return float(pose_.get("cabinPa",0.))*.00014503774
        "feet":return s.altitude*.00328084
        "ias": return s.cas*(.036 if metric else .0194384)
        "alt":
            # This face has an absolute zero and a single non-cyclic hand.
            if finback_panel or nanchang_panel or badger_panel:return s.altitude*.01
            if chingkuo_panel or mirage_panel:return s.altitude*.0328084
            return 5.+s.altitude*(.01 if metric else .0328084)*(.1 if minor else 1.)
        "vsi": return s.climb*(.1 if metric else .19685)
        "aoa": return s.alpha
        "g": return s.nz
        "fuel": return s.fuel*(.01 if metric else .022046)
        "flaps": return pose_.surfaces[4]*(25. if mig else 40.)
        "volts": return s.volts
        "radalt": return s.agl*(.01 if metric else .00328084)
        "mach": return s.mach*10.
        "clock": return 30.+s.time/(1. if minor else 60.)
    var suffix:=key.right(1)
    var index:=clampi(int(suffix) if suffix.is_valid_int() else 0,0,s.engines.size()-1)
    var engine:Dictionary=s.engines[index]
    if key.begins_with("n1"):return engine.n1
    if key.begins_with("rpm"):return engine.n2
    if key.begins_with("egt"):return engine.egt*.01
    if key.begins_with("oil"):return engine.oil*(.6894757 if finback_panel or nanchang_panel else 1.)
    if key.begins_with("hyd"):return s.pressure[index]*(210. if metric else 30.)
    if key.begins_with("noz"):
        # The gauge follows the petals the rig draws.
        var motors:Array=pose_.get("motors",[])
        return clampf(float(motors[mini(index,motors.size()-1)][1]),0.,1.)*100. if not motors.is_empty() else d.lo
    if key.begins_with("flow"):return engine.flow*(.001 if metric else .0022046)
    return d.lo

static func wipe(node:Node3D,rest:Transform3D,pose_:Dictionary)->void:
    var data:Variant=node.get_meta("motion",{})
    if not data is Dictionary or not data.has("swing"):return
    node.basis=rest.basis*Basis(Vector3.BACK,float(data.swing)*float(pose_.get("wipe",0.)))

func _laminate(s:Dictionary,p:Dictionary)->void:
    for entry in sweeps:wipe(entry.node,entry.initial,p)
    var state:Dictionary=s.get("windscreen",{})
    var water:=float(state.get("water",0.))
    var ice:=float(state.get("ice",0.))
    var wet:=water>.00001 or ice>.00001
    if wet!=glazed:
        for entry in glazing:
            entry.window.set_surface_override_material(0,entry.shader if wet else null)
        glazed=wet
    if not wet:return
    var field:=Vector4(water,ice,state.get("travel",0.),s.time)
    # Forward pane, then left, right and roof. Recordings made before the
    # panes were told apart have one film for the whole canopy.
    var fore:=[water,ice,state.get("bead",.0004),state.get("turns",state.get("travel",0.)*4.),state.get("travel",0.),state.get("rate",0.)]
    var faces:Array=[fore]
    faces.append_array(state.get("panes",[fore,fore,fore]))
    var film_state:=PackedVector4Array()
    var runs:=PackedVector2Array()
    for f in faces:
        film_state.append(Vector4(f[0],f[1],f[2],f[3]))
        runs.append(Vector2(f[4],f[5]))
    var alpha:=deg_to_rad(float(s.get("alpha",0.)))
    var beta:=deg_to_rad(float(s.get("beta",0.)))
    var stream:=Vector3(-sin(beta),sin(alpha)*cos(beta),cos(alpha)*cos(beta))*float(s.get("tas",0.))
    var down:=(global_basis.orthonormalized().inverse()*Vector3.DOWN) if is_inside_tree() else Vector3.DOWN
    var rate:=float(s.get("atmosphere",{}).get("rain",0.))
    if rain_table==null:rain_table=ClassDB.instantiate("FlightRuntime")
    # Dynamic pressure over speed squared is the density that the model used.
    var tas:=float(s.get("tas",0.))
    var density:=clampf(2.*float(s.get("qbar",0.))/(tas*tas),.2,1.4) if tas>25. else 1.225
    var drops:Dictionary=rain_table.drops(rate,density)
    var shower:=Vector4(drops.slope,drops.water,drops.number,drops.fall)
    var sectors:String=state.get("strips","")
    var bands:=PackedVector4Array()
    if sectors.length()==16:
        for i in range(0,16,4):
            bands.append(Vector4(sectors.unicode_at(i)-33,sectors.unicode_at(i+1)-33,
                sectors.unicode_at(i+2)-33,sectors.unicode_at(i+3)-33)/89.)
    for pane in glazing:
        var m:ShaderMaterial=pane.shader
        m.set_shader_parameter("film",field)
        m.set_shader_parameter("face_state",film_state)
        m.set_shader_parameter("face_run",runs)
        m.set_shader_parameter("stream",stream)
        m.set_shader_parameter("down",down)
        m.set_shader_parameter("rainfall",shower)
        m.set_shader_parameter("air_density",density)
        if not sweeps.is_empty():m.set_shader_parameter("sweep_pattern",not bands.is_empty())
        if not bands.is_empty():m.set_shader_parameter("liquid",bands)

func pose(s:Dictionary,p:Dictionary) -> void:
    _laminate(s,p)
    if s.has("indicated"):
        s=s.duplicate()
        s.merge(s.indicated,true)
    if collimator!=null:
        var enabled:bool=s.powered and p.end==0 and brilliance>.015
        luminous.visible=enabled
        if enabled:
            photometry.set_shader_parameter("intensity",brilliance*(1.716 if mig else 1.632))
            symbology.sync(p,s)
            collimator.render_target_update_mode=SubViewport.UPDATE_ONCE
    var step:float=clampf(s.time-clock,0.,.25)
    var sync:bool=clock<0. or s.time<clock or s.time-clock>.32
    for hand in needles:
        var d:Dictionary=hand.dial
        var raw:float=(value(d,s,p,hand.minor)-d.lo)/(d.hi-d.lo)
        var f:=fposmod(raw,1.) if d.cyclic else clampf(raw,0.,1.)
        var angle:float=(.5-f)*deg_to_rad(d.sweep)
        var response:=7.9 if d.key=="vsi" else (18. if d.mech else 12.6)
        var ratio:=1.-exp(-response*step)
        if sync:
            hand.angle=angle
        elif d.cyclic:
            hand.angle=lerp_angle(hand.angle,angle,ratio)
        else:
            hand.angle=lerpf(hand.angle,angle,ratio)
        if d.has("slide"):
            var level:float=f if sync else lerpf(hand.get("level",f),f,ratio)
            hand.level=level
            hand.node.position.y=float(d.y)+(level-.5)*float(d.slide)
            hand.node.rotation.z=PI*.5
        else:hand.node.rotation.z=hand.angle
    clock=s.time
    var column:Array=s.get("column",s.axes)
    var hat:Array=s.get("trimHat",[0.,0.,0.])
    var pedal:Array=s.get("pedal",[0.,0.])
    for part in moving:
        var base:Transform3D=part.base
        var node:Node3D=part.node
        match part.label:
            "stick pivot": node.rotation=Vector3(column[1]*.266,0.,-column[0]*.284)
            "control column":node.rotation.x=column[1]*.139
            "control wheel":node.rotation.z=-column[0]*1.23
            "trim hat":node.rotation=Vector3(.288*hat[1],.288*hat[0],0.)
            "pitch trim":node.position.y=base.origin.y-.036*s.get("pitchTrim",0.)
            "roll trim":node.position.y=base.origin.y+.036*s.get("rollTrim",0.)
            "yaw trim":node.position.y=base.origin.y+.036*s.get("yawTrim",0.)
            "throttle lever":
                var engine:int=part.engine
                var position_:float=s.engines[engine].get("lever",s.throttle) if engine<s.engines.size() else s.throttle
                node.rotation.x=.454-position_*.93
            "rudder pedal":
                node.position.z=base.origin.z-.037*column[2]*part.side
                var toe:float=pedal[0 if part.side<0. else 1]
                node.rotation.x=-.31*maxf(toe,0. if s.get("parking",false) else s.brake)
            "speed brake lever":node.rotation.x=lerpf(-.39,.83,s.airbrake)
            "flap selector":node.rotation.x=lerpf(-.673,.673,s.get("flaps",p.surfaces[4]))
            "undercarriage lever":
                var down:float=float(s.gearDown) if s.has("gearDown") else p.gear
                node.rotation.x=(down-1.)*1.06
            "canopy arch","canopy hinge":
                cover_pose(node,part.base,p)
            "hood stay":
                var stay:Dictionary=node.get_meta("motion")
                var foot:Array=stay.foot
                var eye:Array=stay.eye
                var root_pin:Vector3=node.get_parent().transform.affine_inverse()*Vector3(foot[0],foot[1],foot[2])
                var socket:=Vector3(eye[0],eye[1],eye[2])
                node.position=root_pin if stay.sleeve else socket
                node.basis=Basis(Quaternion(Vector3.UP,socket.direction_to(root_pin)))
            "ejection seat":node.visible=not p.get("escape",{}).get("launched",false)
            _:
                var key:String=part.key
                var active:=false
                if key.begins_with("engine") and key.substr(6).is_valid_int():
                    var i:=int(key.substr(6))
                    active=i<s.engines.size() and s.engines[i].get("run",false)
                elif key=="canopyOpen":active=p.get("canopy",0.)>.5
                elif key=="windowHeat":active=s.get("windscreen",{}).get("heat",false)
                else:active=bool(s.get(key,false))
                node.rotation.x=-.48 if active else .48
    var panel_lit:bool=p.get("panelLights",s.powered) and (s.powered or not strato_panel)
    var bus_changed:bool=power!=s.powered or lighting!=panel_lit
    if sync or bus_changed:
        power=s.powered
        lighting=panel_lit
        for node in backlit:
            node.set_instance_shader_parameter("hot",Vector4(0,0,0,.246 if lighting else 0.))
        for material in displays:material.set_shader_parameter("light",1. if lighting else .28 if power else .0)
        for material in auxiliary_windows:material.set_shader_parameter("light",.85 if power else .0)
        for ptr in pointer_meshes:
            var needle_mat:StandardMaterial3D=ptr.surface_get_material(0)
            needle_mat.emission_energy_multiplier=.18 if lighting else 0.
    if sync or bus_changed or clock-drawn>=1./32.:
        if mirage_panel:_mirage_annunciators(s,p)
        if flagon_panel:_flagon_annunciators(s,p)
        if strato_panel:_strato_annunciators(s,p)
        if nanchang_panel:_nanchang_annunciators(s,p)
        for display in alarm_lights:
            var lit:bool=power and (s.get("lampTest",false) or s.get("warning" if display.warn else "caution",false))
            var emission:=Vector4(1.78,.057,.012,0.) if display.warn else Vector4(1.51,.656,.01,0.)
            display.node.set_instance_shader_parameter("hot",emission if lit else Vector4.ZERO)
        if not leg_lamps.is_empty():
            var legs:Array=p.get("legs",[])
            for lamp in leg_lamps:
                var extension:float=legs[lamp.index] if lamp.index<legs.size() else p.gear
                var rgb:=Vector4.ZERO
                if power and (extension>.04 or s.get("lampTest",false)):
                    rgb=Vector4(.03,1.11,.19,0.) if extension>.986 or s.get("lampTest",false) else Vector4(1.17,.29,.012,0.)
                lamp.node.set_instance_shader_parameter("hot",rgb)
        for node in indicators:
            var color:=Vector4(0,0,0,0)
            if power and p.gear>.04:
                color=Vector4(.041,1.25,.29,0.) if p.gear>.986 else Vector4(1.43,.28,.032,0.)
            node.set_instance_shader_parameter("hot",color)
        instrument.s=s
        instrument.p=p
        instrument.queue_redraw()
        sheet.render_target_update_mode=SubViewport.UPDATE_ONCE
        drawn=clock

func _flagon_annunciators(s:Dictionary,p:Dictionary)->void:
    var left:Dictionary=s.engines[0]
    var right:Dictionary=s.engines[1]
    var jets:Array=p.get("flapJets",[])
    var lamps:={
        "FIRE_L":left.get("fire",0.)>.05,"FIRE_R":right.get("fire",0.)>.05,
        "OIL_L":left.run and left.oil<8.,"OIL_R":right.run and right.oil<8.,
        "GEN_L":left.n2<48.,"GEN_R":right.n2<48.,
        "FUEL":s.lowFuel,"BUS":s.volts<19.,"CABIN":p.get("cabinPa",101325.)<59500.,
        "HYD_L":s.pressure[0]<.43,"HYD_R":s.pressure[1]<.43,
        "JET_L":jets.size()>1 and float(jets[0].kgS)>.08,
        "JET_R":jets.size()>1 and float(jets[1].kgS)>.08,
        "GYRO":not s.gyroReady,"HOT":s.get("windscreen",{}).get("heat",false),
        "STALL":s.stalls,"G":s.overload,"PARK":s.parking,
        "BRAKE":p.surfaces[5]>.025,"FLAPS":p.surfaces[4]>.025,
        "NOSE":p.legs[0]>.995,"PORT":p.legs[1]>.995,"STBD":p.legs[2]>.995,
        "HOOD":p.canopy>.015,"LIGHT":p.get("lampAngle",0.)>.52,
        "BLW":float(p.motors[0][2])>.025 or float(p.motors[1][2])>.025}
    for key in warning_strip:
        var lamp:MeshInstance3D=warning_strip[key]
        var on:bool=power and (s.get("lampTest",false) or lamps.get(key,false))
        var emission:=Vector4(.48,.141,.013,.88)
        if key in ["FIRE_L","FIRE_R","OIL_L","OIL_R","CABIN","STALL","G","HOOD"]:
            emission=Vector4(.693,.018,.004,1.02)
        if key in ["JET_L","JET_R","NOSE","PORT","STBD","FLAPS","LIGHT","HOT"]:
            emission=Vector4(.007,.42,.124,1.01)
        lamp.set_instance_shader_parameter("hot",emission if on else Vector4.ZERO)

# Fitted annunciator bank reads the same powered frame as the displays.
func _mirage_annunciators(s:Dictionary,p:Dictionary)->void:
    var e:Dictionary=s.engines[0]
    var bus:Dictionary=s.get("electrical",{})
    var state:={"OIL":e.run and e.oil<8.,"FUEL":s.lowFuel,"FEED":e.run and s.get("feed",[1.])[0]<.1,
        "STAL":s.stalls,"BUS":s.volts<19.,"ELEC":bus.get("faultA",0.)>1.,"GEN":not s.generator,
        "BATT":bus.get("charge",1.)<.21,"GYRO":not s.gyroReady,"HYD":minf(s.pressure[0],s.pressure[1])<.45,
        "AIR":not s.airData,"GEAR":p.gear>.02 and p.gear<.98,"OVER":s.overload,
        "FIRE":e.get("fire",0.)>.05,"FAN":e.health<.92,"BRK":s.parking}
    for key in warning_strip:
        var lamp:MeshInstance3D=warning_strip[key]
        var on:bool=power and (s.get("lampTest",false) or state[key])
        var warning:=Vector4(.71,.014,.003,1.06) if key in ["FIRE","OIL","STAL","OVER"] else Vector4(.42,.19,.005,1.03)
        lamp.set_instance_shader_parameter("hot",warning if on else Vector4.ZERO)

# The external mesh and the pilot's copy use the same guide travel.
static func cover_pose(node:Node3D,rest:Transform3D,pose_:Dictionary)->void:
    node.visible=not pose_.get("escape",{}).get("hoodAway",false)
    var guide:Variant=node.get_meta("motion",{})
    if guide is Dictionary and guide.has("release_guide"):
        var axis:Array=guide.release_guide
        var fraction:=clampf(float(pose_.canopy),0.,1.)
        node.position=rest.origin+Vector3(axis[0],axis[1],axis[2])*fraction
        node.rotation.x=float(guide.tilt)*smoothstep(.18,1.,fraction)
    else:node.rotation.x=float(pose_.canopy)*.72

func _strato_annunciators(s:Dictionary,p:Dictionary)->void:
    var fire:=false
    for engine in s.engines:
        if float(engine.fire)>.01:fire=true
    var signals:={"FIRE":fire,"GEN":not s.generator,"HYD":minf(s.pressure[0],s.pressure[1])<.37,
        "FUEL":s.lowFuel,"GYRO":not s.gyroReady,"STALL":s.stalls}
    var test:bool=s.get("lampTest",false)
    var legs:Array=p.get("legs",[])
    for lamp in strato_lamps:
        if lamp.key.begins_with("leg"):
            var index:=int(lamp.key.right(1))
            var travel:float=legs[index] if index<legs.size() else p.gear
            var light:=Vector4.ZERO
            if power and (test or travel>.04):
                light=Vector4(.035,1.14,.184,0.) if test or travel>.986 else Vector4(1.29,.34,.018,0.)
            lamp.node.set_instance_shader_parameter("hot",light)
            continue
        var on:bool=power and (test or signals.get(lamp.key,false))
        var rgb:=Vector4(1.52,.055,.012,0.) if lamp.key in ["FIRE","STALL"] else Vector4(1.25,.44,.038,0.)
        lamp.node.set_instance_shader_parameter("hot",rgb if on else Vector4.ZERO)

func _nanchang_annunciators(s:Dictionary,p:Dictionary)->void:
    var engine:Dictionary=s.engines[0]
    var signals:={"FIRE":float(engine.fire)>.01,"OIL":engine.run and engine.oil<12.,
        "GEN":not s.generator,"HYD":minf(s.pressure[0],s.pressure[1])<.37,
        "FUEL":s.lowFuel,"STALL":s.stalls,"GYRO":not s.gyroReady,"HOOD":p.canopy>.015}
    var legs:Array=p.get("legs",[])
    var test:bool=s.get("lampTest",false)
    for key in nanchang_lamps:
        var light:=Vector4.ZERO
        if key.begins_with("leg"):
            var i:=int(key.right(1))
            var travel:float=legs[i] if i<legs.size() else p.gear
            if test or travel>.04:
                light=Vector4(.038,1.18,.16,0.) if test or travel>.986 else Vector4(1.31,.37,.015,0.)
        elif test or signals.get(key,false):
            light=Vector4(1.4,.034,.007,.0) if key in ["FIRE","STALL","OIL","HOOD"] else Vector4(1.35,.46,.016,.0)
        nanchang_lamps[key].set_instance_shader_parameter("hot",light if power else Vector4.ZERO)
