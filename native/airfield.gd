# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Runway-local axes are right, up, back. Field geometry beyond the runway
## itself is original scenery for the simulator, not airport survey data.
const GEO=preload("res://geo.gd")
const ITEMS=preload("res://instances.gd")
const PAVEMENT=preload("res://shaders/pavement.gdshader")
const STRUCTURES=preload("res://shaders/building.gdshader")
const BULBS=preload("res://shaders/bulb.gdshader")
const CONES=preload("res://wind_cones.gd")
static var approaches:Dictionary={}
static var sign_places:Dictionary={}

static func install_approaches(root:String)->void:
    var path:=root+"/airfield-guide/approach.json"
    approaches=JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
    path=root+"/airfield-guide/signs.json"
    sign_places=JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
    CONES.install(root)

var state:Dictionary
var tarmac:=ShaderMaterial.new()
var structures:=ShaderMaterial.new()
var lights:=ShaderMaterial.new()
var blocks:=ITEMS.new()
var lamps:=ITEMS.new()
var centre:Vector3
var field_signs:Array[Label3D]=[]
var direction:Vector3
var active:=false
var detailed:=false
var training_yard:=false
var parallel_lane:=false
var rain:=0.
var strip:MeshInstance3D
var ground_tile:Texture2D
var ground_origin:Array=[]
var graded_strip:Dictionary={}
var cones:CONES

func open(runway:Dictionary,detail:Texture2D,home:bool,_weather:int=0) -> void:
    name="Airport_"+str(runway.id)+"_"+str(runway.end)
    state=runway
    active=home
    # Yixu retains the original training yard. Other terminals, their
    # access roads and contact volumes are part of the civic archive.
    training_yard=runway.id=="YIXU"
    # Public parallel taxiways are carried by the same terrain-fitted
    # meshes as their terminal aprons, including the opposite side of 04.
    parallel_lane=training_yard
    direction=GEO.bearing(runway.heading)
    basis=Basis.looking_at(direction,Vector3.UP)
    rain=0.
    var ground:=PlaneMesh.new()
    var l:=float(state.length)
    ground.size=Vector2(338. if parallel_lane else float(state.width)+12.,l+104.)
    ground.subdivide_width=22 if parallel_lane else 6
    ground.subdivide_depth=ceili(l/35.)
    ground.center_offset=Vector3(101. if parallel_lane else 0.,.022,-l*.5)
    tarmac.shader=PAVEMENT
    tarmac.set_shader_parameter("grain",detail)
    tarmac.set_shader_parameter("rain",rain)
    tarmac.set_shader_parameter("runway_length",l)
    tarmac.set_shader_parameter("parallel_lane",parallel_lane)
    tarmac.set_shader_parameter("runway_width",float(state.width))
    var front:=str(state.end).pad_zeros(2)
    var back:=str(state.opposite).pad_zeros(2)
    tarmac.set_shader_parameter("numbers",Vector4(int(front[0]),int(front[1]),int(back[0]),int(back[1])))
    tarmac.set_shader_parameter("modifiers",Vector2(_designator(front),_designator(back)))
    strip=MeshInstance3D.new()
    strip.mesh=ground
    strip.material_override=tarmac
    strip.name="Pavement"
    strip.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    strip.extra_cull_margin=180.
    add_child(strip)
    if active:_fit_out()

func _fit_out()->void:
    if detailed:return
    detailed=true
    var l:=float(state.length)
    structures.shader=STRUCTURES
    structures.set_shader_parameter("grain",tarmac.get_shader_parameter("grain"))
    structures.set_shader_parameter("wet",rain)
    lights.shader=BULBS
    lights.set_shader_parameter("runway_surface",true)
    # Lamp sprites are farther away than any intervening weather. Draw
    # them into the scene before the volume pass integrates transmittance.
    lights.render_priority=-91
    _edge_lights(l,float(state.width))
    for lamp in CONES.lamps(state):lamps.light(lamp,.32,Color("fff0d8"),1.)
    cones=CONES.new()
    add_child(cones)
    cones.open(state)
    if active:
        if training_yard:
            _hangars(l)
            _tower(l*.50)
        _signs(l)
    blocks.compile(self,"Airport buildings",BoxMesh.new(),structures)
    lamps.compile(self,"Runway lighting",QuadMesh.new(),lights,false)

func _designator(end:String) -> float:
    return 1. if end.ends_with("L") else 2. if end.ends_with("R") else 3. if end.ends_with("C") else 0.

func _edge_lights(l:float,w:float) -> void:
    var white:=Color("ffecd2")
    var yellow:=Color("ff930d")
    var green:=Color("2aff88")
    var blue:=Color("3580ff")
    var red:=Color("ff291a")
    var count:=int(l/52.)
    for i in count+1:
        var z:float=-l*i/count
        for side in [-1.,1.]:
            var edge:=Vector3(side*(w*.5+1.43),.222,z)
            lamps.light(edge,.571,white if -z<l-600. else yellow,1.43)
            blocks.block(edge-Vector3.UP*.121,Vector3(.127,.209,.127),yellow)
            blocks.block(edge,Vector3(.121,.091,.121),Color("eeeade"))
            if parallel_lane and i>1 and i<count-1:
                lamps.light(Vector3(133.+side*11.,.23,z),.44,blue,.826)
        for j in 3:
            var along:float=-z+j*l/(count*3.)
            if along<l:
                var c:=red if along>l-300. or (along>l-900. and j==1) else white
                lamps.light(Vector3(.251,.048,-along),.264,c,.833)
    for sign_ in [1.,-1.]:
        var z:float=0. if sign_>0 else -l
        for j in range(-9,10):
            if absi(j)<4:
                continue
            lamps.light(Vector3(j*w*.054,.24,z+sign_*1.46),.689,green if sign_>0 else red,1.6)
        var pairs:Array=approaches.get(str(state.id)+"-"+str(state.end),[])
        if pairs.size()==2:
            var profile:Dictionary=pairs[0 if sign_>0. else 1]
            for row in profile.rows:
                _rack(row,z+sign_*float(row[0]),white)
        for i in 4:
            # The inner side 15 m from the edge, then 9 m apart. UFC 3-535-01.
            var at:=Vector3(-sign_*(w*.5+15.8+i*9.),.861,z-sign_*minf(326.,l*.21))
            blocks.block(at-Vector3.UP*.38,Vector3(1.42,.73,1.28),Color("d3d1bf"))
            lamps.light(at,1.27,white,3.12,deg_to_rad(2.52+i*.326))

# Stations are measured outwards from each end. Levels are relative
# to the same graded runway datum as wheel contact. The centre column
# and both bar ends have independent terrain samples.
func _rack(row:Array,z:float,colour:Color)->void:
    var half:=int(row[1])
    var level:=float(row[2])
    var paint:=Color("e0ad54")
    var dark:=Color("4d5459")
    var width:=2.17*half
    blocks.block(Vector3(0.,level-.163,z),Vector3(width*2.+.27,.126,.165),dark)
    for side in range(-1,2):
        var x:=width*side
        var base:=float(row[4+side])-.28
        var above:=level-.177
        blocks.block(Vector3(x,(base+above)*.5,z),Vector3(.153,above-base,.153),paint)
        blocks.block(Vector3(x,base+.302,z),Vector3(.632,.27,.632),Color("93928c"))
        if above-base>2.2:
            var reach:=minf(1.37,(above-base)*.36)
            for sign_ in [-1.,1.]:
                var angle:float=sign_*atan2(reach,above-base)
                blocks.block(Vector3(x,(base+above)*.5,z-sign_*reach*.5),
                    Vector3(.096,Vector2(above-base,reach).length(),.096),dark,5.,Basis(Vector3.RIGHT,angle))
    for k in range(-half,half+1):
        var head:=Vector3(k*2.17,level,z)
        blocks.block(head-Vector3.UP*.067,Vector3(.266,.19,.26),paint)
        lamps.light(head,.581,colour,1.418)

func _tower(along:float) -> void:
    var pos:=Vector3(220.,0.,-along)
    var pale:=Color("d4d1bd")
    var slate:=Color("505963")
    blocks.block(pos+Vector3(10.,4.,0.),Vector3(23.,8.,46.),pale,0.)
    blocks.block(pos+Vector3(0.,11.5,0.),Vector3(8.,23.,8.),pale)
    blocks.block(pos+Vector3(-4.,11.,0.),Vector3(.91,21.,3.3),slate,4.)
    for k in 4:
        blocks.block(pos+Vector3(0.,21.85+k*.49,0.),Vector3(9.1+k*1.83,.57,9.1+k*1.83),pale)
    blocks.block(pos+Vector3(0.,25.42,0.),Vector3(13.25,3.8,13.25),slate,4.)
    blocks.block(pos+Vector3(0.,27.67,0.),Vector3(16.32,.764,16.32),slate)
    blocks.block(pos+Vector3(0.,28.55,0.),Vector3(8.17,1.3,7.8),pale)
    for i in [-1,0,1]:
        blocks.block(pos+Vector3(i*2.42,31.92,1.),Vector3(.164,8.96,.16),slate)
        lamps.light(pos+Vector3(i*2.42,36.41,1.),1.32,Color("ff3b21"),2.36)

func _hangars(l:float) -> void:
    var concrete:=Color("b5b7b0")
    var zinc:=Color("718293")
    var blue:=Color("345878")
    for i in range(-6,7):
        if abs(i)<=1:continue
        var row:=Vector3(239.,0.,-(l*.51+i*63.1))
        blocks.block(row+Vector3(0.,5.47,0.),Vector3(41.,11.,52.),concrete,2.)
        for s in [-1.,1.]:
            blocks.block(row+Vector3(.18,12.314,13.15*s),Vector3(44.,.582,27.21),zinc,2.,Basis(Vector3.RIGHT,.112*s))
            blocks.block(row+Vector3(-20.86,4.65,10.12*s),Vector3(.531,9.32,20.1),blue,3.)
            blocks.block(row+Vector3(-20.93,5.25,21.3*s),Vector3(.63,10.54,.616),Color("dad6c4"))
            lamps.light(row+Vector3(-21.11,10.23,18.6*s),.59,Color("ffcf98"),1.05)
            for j in 4:
                blocks.block(row+Vector3(-19.+j*11.66,5.,26.01*s),Vector3(.653,10.74,.564),zinc)
        for k in 3:
            blocks.block(row+Vector3(-6.+7.*k,13.952,0.),Vector3(3.28,.992,3.12),Color("b7baaf"))
    for n in range(-5,6):
        var col:=Color("f8f3e9") if n%2==0 else Color("c12614")
        # Outside the 140 m strip, as tools/airfield_clearance.py has it.
        blocks.block(Vector3(-141.,.83,43.-n*1.81),Vector3(1.61,1.66,1.81),col)
    # Between the hangars. 51 m from the centre of the lane at 133 m is the
    # least distance to an object for the widest aircraft.
    for j in 12:
        var position_:Vector3=Vector3(212.,0.,-(l*.51+(j-5.5)*63.1))
        blocks.block(position_+Vector3.UP*8.5,Vector3(.22,17.,.22),zinc)
        blocks.block(position_+Vector3(0.,17.,0.),Vector3(.61,.55,3.),concrete)
        lamps.light(position_+Vector3(0.,17.,0.),.77,Color("ffe0bb"),1.24)

func _signs(l:float) -> void:
    # Scenery::airport has the contact bodies at the same places.
    var row:Dictionary=sign_places.get(str(state.id)+"-"+str(state.end),{"side":1,"at":[]})
    for i in row.at.size():
        var z:=-float(row.at[i])
        var point:=Vector3(float(row.side)*(state.width*.5+23.545),.94,z)
        blocks.block(point,Vector3(4.09,1.05,.189),Color("271e1b"))
        for x in [-1.52,1.52]:
            blocks.block(point+Vector3(x,-.65,0.),Vector3(.13,.64,.127),Color("787a73"))
        var letter:=Label3D.new()
        letter.font=preload("res://fonts/IBMPlexSans-SemiBold.ttf")
        letter.font_size=104
        letter.pixel_size=.0061
        if parallel_lane:
            letter.text="A%d   %s–%s"%[i+1,state.end,state.opposite]
        else:
            letter.text="%d m"%int(round(l+z))
        letter.modulate=Color("ffce33")
        letter.position=point+Vector3(0.,0.,.114)
        letter.outline_size=0
        letter.double_sided=true
        letter.visibility_range_end=1950.
        letter.alpha_cut=Label3D.ALPHA_CUT_DISCARD
        add_child(letter)
        field_signs.append(letter)

func _surface(geo:GEO,terrain:MeshInstance3D)->void:
    if ground_tile==terrain.detailed and ground_origin==geo.origin and graded_strip==terrain.field:return
    ground_tile=terrain.detailed
    ground_origin=geo.origin.duplicate()
    graded_strip=terrain.field
    tarmac.set_shader_parameter("ground_ready",true)
    tarmac.set_shader_parameter("detailed",ground_tile)
    tarmac.set_shader_parameter("phase",geo.phase(65536.))
    tarmac.set_shader_parameter("patch",Vector2(geo.lon-terrain.origin.x,geo.lat-terrain.origin.y))
    tarmac.set_shader_parameter("scales",Vector2(geo.east_scale,geo.north_scale))
    tarmac.set_shader_parameter("latitude_factor",tan(deg_to_rad(geo.lat))*.5*PI/180.)
    tarmac.set_shader_parameter("rim",float(terrain.size_m))
    tarmac.set_shader_parameter("stride",16. if terrain.compact else 8.)
    tarmac.set_shader_parameter("origin_height",geo.alt)
    for key in ["runway_origin","runway_axis","runway_dims"]:
        tarmac.set_shader_parameter(key,terrain.ground_material.get_shader_parameter(key))

func _unload_surface()->void:
    visible=false
    if ground_tile!=null:
        ground_tile=null
        tarmac.set_shader_parameter("detailed",null)
        tarmac.set_shader_parameter("ground_ready",false)

func sync(geo:GEO,atmosphere:Dictionary,terrain:MeshInstance3D=null,eye:=Vector3.ZERO,location:Array=[]) -> void:
    # Cheap geographic rejection avoids recomputing the basis and the
    # complete material set for distant strips on every rendering frame.
    var lat:float=geo.lat if location.is_empty() else location[0]
    var lon:float=geo.lon if location.is_empty() else location[1]
    if absf(lat-state.lat)>.56 or absf(lon-state.lon)>.65:
        if visible:_unload_surface()
        return
    position=geo.delta(state.lat,state.lon,state.alt,false)
    var relative:=eye-position
    # Measure distance to the nearest point, including the opposite end.
    var distance2:=(relative-direction*clampf(relative.dot(direction),0.,state.length)).length_squared()
    if distance2>=54000.*54000.:
        if visible:_unload_surface()
        return
    visible=true
    if terrain!=null and terrain.detailed!=null:_surface(geo,terrain)
    # Arrival lights also exist at destinations other than the departure
    # site. Prepare their batches outside the last visible approach light.
    if not detailed and distance2<24900.*24900.:_fit_out()
    if atmosphere.has("surface_wetness"):
        var next:float=atmosphere.surface_wetness.call(state.lon,state.lat,state.alt)
        if absf(next-rain)>.001:
            rain=next
            tarmac.set_shader_parameter("rain",rain)
            if detailed:structures.set_shader_parameter("wet",rain)
    for parameter in ["extinction","haze","night"]:
        tarmac.set_shader_parameter(parameter,atmosphere[parameter])
        if detailed:
            structures.set_shader_parameter(parameter,atmosphere[parameter])
    if detailed:
        cones.light(atmosphere)
        structures.set_shader_parameter("map_height",geo.alt)
        structures.set_shader_parameter("room_use",atmosphere.get("room_use",Vector3.ONE))
        lights.set_shader_parameter("darkness",atmosphere.night)
        lights.set_shader_parameter("extinction",atmosphere.extinction)
        lights.set_shader_parameter("cloud_base",atmosphere.cloud_floor)
        lights.set_shader_parameter("cloud_top",atmosphere.get("cloud_top",4300.))
        lights.set_shader_parameter("cloudiness",atmosphere.cloud_cover)
        lights.set_shader_parameter("eye_height",geo.alt)

## The wind of the world in the cones of this strip, in the words of a flight plan.
func blow(physics:RefCounted,plan:Dictionary,time:float,eye:Vector3)->void:
    if visible and detailed:cones.blow(physics,plan,time,eye)
