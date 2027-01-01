# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Wind direction indicators of one strip. tools/wind_cones.py found the
## places, and the runtime solves the cloth in the air of the world itself.

const CLOTH=preload("res://shaders/wind_cone.gdshader")
const POLE:=5.3
const LINKS:=16
const LENGTH:=3.66
const MOUTH:=.457
const TAIL:=.23
const ORANGE:=Color("f2661b")
const WHITE:=Color("ece9df")
const STEEL:=Color("a9aeb0")
const ARMS:=4
const REACH:=7000.
static var places:Dictionary={}

static func install(root:String)->void:
    var path:=root+"/airfield-guide/wind-cones.json"
    places=JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}

static var cloth_mesh:ArrayMesh
var heads:Array[Node3D]=[]
var cloths:Array[ShaderMaterial]=[]
var fixed:=ShaderMaterial.new()
var sites:=PackedFloat64Array()
## The foot of each, its three lengths and where its head has gone.
var feet:=PackedVector3Array()
var stands:Array=[]
var fallen:Dictionary={}

static func key(runway:Dictionary)->String:return str(runway.id)+"-"+str(runway.end)

## Light of the lamp heads above the mouth, in the frame of the strip.
func lamps_of(index:int)->PackedVector3Array:
    var out:=PackedVector3Array()
    for k in ARMS:out.append(feet[index]+_lamp(k)+Vector3.DOWN*.17)
    return out

static func _foot(spot:Dictionary)->Vector3:
    return Vector3(float(spot.at[1]),float(spot.ground[0]),-float(spot.at[0]))

static func _lamp(k:int)->Vector3:
    var turn:=TAU*(k+.5)/ARMS
    return Vector3(cos(turn)*1.55,POLE+1.45,sin(turn)*1.55)

func open(runway:Dictionary)->void:
    name="Wind cones"
    fixed.shader=CLOTH
    if cloth_mesh==null:cloth_mesh=_cloth()
    var heading:=deg_to_rad(float(runway.heading))
    for spot in places.get(key(runway),[]):
        var foot:=_foot(spot)
        var lengths:=[]
        for k in 4:
            var stand:=MeshInstance3D.new()
            stand.mesh=_stand(k)
            stand.material_override=fixed
            stand.position=foot
            stand.visibility_range_end=REACH*2.
            add_child(stand)
            lengths.append(stand)
        feet.append(foot)
        stands.append(lengths)
        if spot.ground.size()==9:
            var band:=MeshInstance3D.new()
            band.mesh=_band(spot.ground)
            band.material_override=fixed
            band.position=foot
            band.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            band.extra_cull_margin=2.
            add_child(band)
        var head:=MeshInstance3D.new()
        var material:=ShaderMaterial.new()
        material.shader=CLOTH
        material.set_shader_parameter("cloth",true)
        head.mesh=cloth_mesh
        head.material_override=material
        head.position=foot+Vector3.UP*POLE
        head.custom_aabb=AABB(Vector3(-LENGTH,-LENGTH,-LENGTH),Vector3.ONE*LENGTH*2.)
        head.extra_cull_margin=24.
        head.visibility_range_end=REACH
        head.visible=false
        add_child(head)
        heads.append(head)
        cloths.append(material)
        # The place on the ellipsoid, as the generator has it.
        var along:=float(spot.at[0])
        var across:=float(spot.at[1])
        var scale_:=metres(float(runway.lat))
        sites.append_array([float(runway.lat)+(along*cos(heading)-across*sin(heading))/scale_.y,
            float(runway.lon)+(along*sin(heading)+across*cos(heading))/scale_.x,
            float(runway.alt)+foot.y+POLE,float(runway.alt)+foot.y])

## Metres per degree to the east and to the north, WGS 84.
static func metres(lat:float)->Vector2:
    var q:=1.-.00669437999014*pow(sin(deg_to_rad(lat)),2.)
    var a:=6378137.*deg_to_rad(1.)/sqrt(q)
    return Vector2(a*cos(deg_to_rad(lat)),a*(1.-.00669437999014)/q)

## physics is the runtime, plan names the weather as a flight plan does, and
## time is the one that the weather moves with.
func blow(physics:RefCounted,plan:Dictionary,time:float,eye:Vector3)->void:
    if physics==null or heads.is_empty():return
    var near:=false
    for head in heads:near=near or head.global_position.distance_squared_to(eye)<REACH*REACH
    if not near:return
    var air:PackedFloat32Array=physics.wind_cones(plan,sites,time)
    var stride:=2+2*LINKS
    if air.size()!=stride*heads.size():return
    var turn:=global_basis.inverse()
    for i in heads.size():
        var at:=i*stride
        var wind:=Vector3(air[at],0.,-air[at+1])
        var head:=heads[i]
        # Without any wind the swivel stays as it is.
        if wind.length_squared()>1.e-6:
            var x:=(turn*wind).normalized()
            head.basis=Basis(x,Vector3.UP,x.cross(Vector3.UP))
        if fallen.has(i):
            # Near the ground there is no room for the cloth to hang.
            head.position=feet[i]+fallen[i]
            head.basis.y=Vector3.UP*clampf(head.position.y-feet[i].y,.15,1.)
        else:head.position=feet[i]+Vector3.UP*POLE
        var spine:=PackedVector4Array()
        var radii:=PackedFloat32Array()
        var p:=Vector2(.16,0.)
        for k in LINKS+1:
            # A section lies between two links and takes the mean of both.
            var a:=mini(k,LINKS-1)
            var b:=maxi(k-1,0)
            spine.append(Vector4(p.x,p.y,.5*(air[at+2+a]+air[at+2+b]),.5*(air[at+2+LINKS+a]+air[at+2+LINKS+b])))
            radii.append(lerpf(MOUTH,TAIL,float(k)/LINKS))
            if k<LINKS:p+=Vector2(cos(air[at+2+k]),-sin(air[at+2+k]))*LENGTH/LINKS
        cloths[i].set_shader_parameter("spine",spine)
        cloths[i].set_shader_parameter("radius",radii)
        head.visible=true

## Moves one length of a struck stand, 0 and 1 the pole and 2 the head.
func knock(index:int,length:int,move:Transform3D,off:bool)->void:
    stands[index][length].transform=Transform3D(move.basis,feet[index]+move.origin)
    if length!=2:return
    if off:fallen[index]=move*(Vector3.UP*POLE)
    else:fallen.erase(index)

func light(atmosphere:Dictionary)->void:
    for parameter in ["extinction","haze","night"]:
        fixed.set_shader_parameter(parameter,atmosphere[parameter])
        for material in cloths:material.set_shader_parameter(parameter,atmosphere[parameter])

static func _cloth()->ArrayMesh:
    var tool:=SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var around:=20
    for i in LINKS+1:
        for j in around+1:
            tool.set_color(ORANGE.srgb_to_linear())
            tool.set_uv(Vector2(float(i)/LINKS,float(j)/around))
            tool.set_normal(Vector3.UP)
            tool.add_vertex(Vector3(float(i)/LINKS*LENGTH,sin(TAU*j/around)*MOUTH,cos(TAU*j/around)*MOUTH))
    for i in LINKS:
        for j in around:
            var a:=i*(around+1)+j
            for k in [a,a+1,a+around+1,a+1,a+around+2,a+around+1]:tool.add_index(k)
    return tool.commit()

static func _beam(tool:SurfaceTool,from:Vector3,to:Vector3,width:float,colour:Color)->void:
    var z:=(to-from).normalized()
    var x:=(z.cross(Vector3.RIGHT) if absf(z.x)<.9 else z.cross(Vector3.UP)).normalized()*width*.5
    var y:=z.cross(x)
    var corner:=[x+y,y-x,-x-y,x-y]
    tool.set_color(colour.srgb_to_linear())
    for k in 4:
        var a:Vector3=corner[k]
        var b:Vector3=corner[(k+1)%4]
        tool.set_normal((a+b).normalized())
        for v in [from+a,to+b,from+b,from+a,to+a,to+b]:tool.add_vertex(v)
    tool.set_normal(z)
    for v in [to+corner[0],to+corner[2],to+corner[1],to+corner[0],to+corner[3],to+corner[2]]:tool.add_vertex(v)

## Lower and upper pole, lamp arms and the base, about the foot of the mast.
## The lengths are those of Fitting::cone in src/frangible.cpp.
static func _stand(length:int)->ArrayMesh:
    var tool:=SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    match length:
        0:_beam(tool,Vector3.UP*.05,Vector3.UP*2.9,.114,ORANGE)
        1:_beam(tool,Vector3.UP*2.9,Vector3.UP*POLE,.114,ORANGE)
        2:
            _beam(tool,Vector3.UP*POLE,Vector3.UP*(POLE+1.5),.06,STEEL)
            for k in ARMS:
                var head:=_lamp(k)
                _beam(tool,Vector3.UP*(POLE+1.5),head+Vector3.UP*.05,.04,STEEL)
                _beam(tool,head+Vector3.UP*.06,head-Vector3.UP*.09,.19,Color("4d5459"))
        3:_beam(tool,Vector3.DOWN*.6,Vector3.UP*.05,.72,Color("9a9c97"))
    return tool.commit()

## The white band, ICAO Annex 14, 5.1.1.4: 15 m across and 1.2 m wide.
static func _band(ground:Array)->ArrayMesh:
    var tool:=SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var outer:=7.5
    var inner:=outer-1.2
    var step:=64
    # The shader lifts what has no opacity clear of the distant ground.
    tool.set_color(Color(WHITE.srgb_to_linear(),0.))
    tool.set_normal(Vector3.UP)
    for k in step:
        var v:=PackedVector3Array()
        for turn in [k,k+1]:
            for r in [inner,outer]:v.append(_rim(ground,TAU*float(turn)/step,r,outer))
        for i in [0,1,3,0,3,2]:tool.add_vertex(v[i])
    return tool.commit()

## Height of the ground between the eight samples around the band.
static func _rim(ground:Array,turn:float,r:float,outer:float)->Vector3:
    var s:=fposmod(turn/TAU*8.,8.)
    var i:=int(s)
    var rim:=lerpf(float(ground[1+i%8]),float(ground[1+(i+1)%8]),s-int(s))
    # The samples go from along the strip to its right.
    return Vector3(sin(turn)*r,lerpf(float(ground[0]),rim,r/outer)-float(ground[0])+.03,-cos(turn)*r)
