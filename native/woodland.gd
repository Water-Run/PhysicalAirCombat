# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## One geographic lattice of trees, drawn by three meshes of decreasing
## cost. Every mesh evaluates the same cell, so a tree keeps its place, kind
## and size when it passes from one to the next, and no tree is ever left out
## or joined with its neighbours: at the range where that saves much, a crown
## still covers a dozen pixels. Farther out ground.gdshader paints the same
## crowns, seen from above, on ground raised to their mean height. The last
## crowns sink into that surface where they no longer stand out of it by more
## than about two pixels.
##
## Each mesh is split into blocks fixed to the lattice, so the engine can
## cull what is behind the camera. Blocks are reassigned, never recreated.
const LEAVES=preload("res://shaders/woodland.gdshader")
const CANOPY=preload("res://shaders/woodland_far.gdshader")
const CELL:=8.25
class Tier:
    var root:Node3D
    var material:ShaderMaterial
    var nodes:Array[MultiMeshInstance3D]=[]
    var held:Array[Vector2i]=[]
    var middle:=PackedFloat32Array()
    var reach:=PackedFloat32Array()
    var first:=Vector2i(1<<30,0)
    var spacing:=0.
    var cells:=0
    var across:=0
    var inner:=0.
    var outer:=0.
    var samples:=3
var tiers:Array[Tier]=[]
var surfaces:Array[ShaderMaterial]=[]
var sink:=Vector2.ZERO
var single:=0. # end of the first mesh
var paint:=0.
# A tall crown stands six metres above the raised ground. It covers two pixels
# at three times the focal length of the picture, counted in pixels.
const FOCAL_LENGTHS:=3.
# In parts of that range: where the crowns sink, where the ground rises to their
# mean height, and from where on painted crowns may come up between them. Every
# one of these moves outlines in each frame, so they are spread over a long way.
const SINK:=Vector2(.8,1.)
const RISING:=Vector2(.0,1.)
const PAINT:=.15
# Where the last two meshes have taken the light of the painted canopy. They
# begin as soon as the first mesh is gone.
const MERGED:=.8
# Part of the random shape of single crowns that the last mesh keeps.
const ROUGH:=.3
# Centre and half-width of the exchange between the last two meshes, for a picture
# where the crowns end at FULL metres, as on a screen 2000 pixels high. A smaller
# picture shows a tree with as few pixels nearer by, and may change it there.
const FULL:=4800.
# Part of that exchange in which one tree is drawn twice.
const OWN:=.33
# Where the crown of the second mesh takes over the shadows, in metres.
const RELAY:=400.
var change:=Vector2.ZERO
var bounds:=Vector2.ZERO
var fitted:=0.
var painted:=false
var shade:=Vector2.ZERO
var cast:=Vector2.ZERO
var floor_shade:=Vector2.ZERO # the same for the ground between the trees
# Extra metres kept around every ring. Only comparison tests need it.
var slack:=0.
var placed:=Vector4.INF
# A jump to another place renews all 400 blocks at once. Those that do not fit
# in the time of one frame, in microseconds, wait here with a column as tall as
# the map. Such a block is drawn when it need not be, and never the reverse.
const SURVEY_US:=900
const ANY_GROUND:=Vector2(-50.,4100.)
var waiting:Array=[]
var previous_map:Texture2D
var road_map:Texture2D

func _form(builder:SurfaceTool,profile:Array,sides:int,wood:bool,centre:Vector2,lean:float,pointed:=false)->void:
    # Independent flat rings give the trunks and crowns different normals. In place of
    # a last ring of a few centimetres, a pointed crown has one vertex. Its normals
    # come from canopy.gdshaderinc.
    var vertices:Array[Vector3]=[]
    var normals:Array[Vector3]=[]
    for k in profile.size():
        var sample:Vector2=profile[k]
        for i in sides:
            var a:float=TAU*i/sides+.19*k
            var lobe:=1. if wood else .92+.15*sin(3.*a+.71*k)+.094*cos(2.*a-1.1*k)
            var x:=cos(a)*sample.x*lobe+centre.x+lean*sample.y
            var z:=sin(a)*sample.x*lobe+centre.y
            var y:=sample.y+(.0 if wood else .17*sample.x*sin(a*4.+k*.418))
            vertices.append(Vector3(x,y,z))
            normals.append(Vector3(cos(a),0. if wood else (float(k)/float(profile.size()-1)-.43)*2.56,sin(a)).normalized())
    if pointed:
        for i in sides:vertices[-1-i]=Vector3(lean,1.,0.)
        for i in sides:normals[-1-i]=Vector3.UP
    for k in range(1,profile.size()):
        for i in sides:
            var a:=(k-1)*sides+i
            var b:=(k-1)*sides+(i+1)%sides
            for slot in [a,b,a+sides] if pointed and k==profile.size()-1 else [a,b,a+sides,b,b+sides,a+sides]:
                builder.set_normal(normals[slot])
                builder.set_uv(Vector2(1. if wood else 0.,vertices[slot].y))
                builder.set_uv2(Vector2(0. if wood or centre==Vector2.ZERO else 1.,0.))
                builder.add_vertex(vertices[slot])

func _tree(detail:int)->ArrayMesh:
    # Outer girth and height agree between all three. Handover would
    # otherwise show as a step in the silhouette of the whole stand.
    var builder:=SurfaceTool.new()
    builder.begin(Mesh.PRIMITIVE_TRIANGLES)
    match detail:
        0:
            _form(builder,[Vector2(.022,-.182),Vector2(.009,.57)],5,true,Vector2.ZERO,.029)
            _form(builder,[Vector2(.07,.26),Vector2(.314,.41),Vector2(.361,.618),
                Vector2(.205,.902),Vector2(.005,1.)],7,false,Vector2.ZERO,.031)
            _form(builder,[Vector2(.021,.31),Vector2(.219,.52),Vector2(.128,.713),Vector2(.002,.784)],
                5,false,Vector2(-.147,.122),.003)
            _form(builder,[Vector2(.039,.376),Vector2(.181,.54),Vector2(.128,.81),Vector2(.003,.87)],
                5,false,Vector2(.165,-.107),-.017)
        1:
            _form(builder,[Vector2(.026,-.165),Vector2(.013,.5)],3,true,Vector2.ZERO,.013)
            # The same main crown but for the point. Only side limbs go.
            _form(builder,[Vector2(.07,.26),Vector2(.314,.41),Vector2(.361,.618),
                Vector2(.205,.902),Vector2(.005,1.)],7,false,Vector2.ZERO,.031,true)
        _:
            # Wider than the others by what a ring of five sides cuts off.
            _form(builder,[Vector2(.245,.31),Vector2(.405,.66),Vector2(.02,1.)],5,false,Vector2.ZERO,.031,true)
    builder.index()
    return builder.commit()

func setup(low:bool)->void:
    name="Woodland"
    var cell:=CELL*(1.36 if low else 1.)
    # Without the painted canopy, on the mobile renderer, the range is fixed.
    painted=RenderingServer.get_current_rendering_method()=="forward_plus"
    bounds=Vector2(1500.,3600.) if low else Vector2(2400.,6200.)
    sink=Vector2(1080.,1720.) if low else Vector2(2600.,3900.)
    if painted:sink=SINK*bounds.y
    paint=PAINT*sink.y
    fitted=sink.y
    # First and last distance of each mesh, as centre and half-width of
    # the exchange. 1.06 covers the per-tree spread used by the shader. The
    # length of an exchange sets how many trees change in one frame.
    var turns:=[Vector2(210.,70.),Vector2(700.,260.)] if low else [
        Vector2(520.,260.),Vector2(1900.,900.)]
    single=(turns[0].x+turns[0].y)/.95
    change=turns[1]
    # Low quality casts no crown shadows, so their loss applies from zero.
    shade=Vector2(-2.,-1.) if low else Vector2(60.,380.)
    cast=shade if low else Vector2(380.,1000.)
    floor_shade=shade if low else Vector2(200.,380.)
    # The last two only cast shadows. The crown of the second mesh is enough for
    # that from RELAY on, where no shadow of a side limb can be told any more.
    var names:=["Grove","Stand","Canopy","Shade","Far shade"]
    var blocks:=[20,28,80,20,20]
    for i in 3 if low else 5:
        var casts:=i>2
        var t:=Tier.new()
        t.spacing=cell
        t.cells=blocks[i]
        if casts:
            t.inner=0. if i==3 else RELAY/1.05
            t.outer=(RELAY if i==3 else cast.y)/.95
        else:
            t.inner=0. if i==0 else (turns[i-1].x-turns[i-1].y)/1.05
            t.outer=(turns[i].x+turns[i].y)/.95 if i<2 else sink.y/.95
        var edge:=t.spacing*t.cells
        t.across=ceili(2.*t.outer/edge)+1
        t.samples=ceili(edge/125.)+1
        var multimesh:=MultiMesh.new()
        multimesh.transform_format=MultiMesh.TRANSFORM_3D
        multimesh.mesh=tiers[i-3].nodes[0].multimesh.mesh if casts else _tree(i)
        multimesh.instance_count=t.cells*t.cells
        var ids:=PackedFloat32Array()
        ids.resize(t.cells*t.cells*12)
        for idx in t.cells*t.cells:
            ids[12*idx]=1.
            ids[12*idx+5]=1.
            ids[12*idx+10]=1.
        multimesh.buffer=ids
        var mat:=ShaderMaterial.new()
        mat.shader=LEAVES if i%3==0 else CANOPY
        mat.set_shader_parameter("cells",t.cells)
        mat.set_shader_parameter("spacing",cell)
        if casts:mat.set_shader_parameter("depart" if i==3 else "arrive",Vector2(0.,RELAY))
        elif i>0:mat.set_shader_parameter("arrive",turns[i-1])
        if i<2:mat.set_shader_parameter("depart",turns[i])
        if i<3:mat.set_shader_parameter("own",[Vector2.ONE,Vector2(1.,OWN),Vector2(OWN,1.)][i])
        # The first two meshes share the main crown, vertex for vertex.
        if i<3:mat.set_shader_parameter("tuck",[Vector2(0.,.02),Vector2(.02,.07),Vector2(.07,0.)][i])
        mat.set_shader_parameter("rough",ROUGH if i==2 else 1.)
        mat.set_shader_parameter("sink",sink)
        if painted and i>0:mat.set_shader_parameter("merge",Vector2(single,MERGED*sink.y))
        mat.set_shader_parameter("shade",shade)
        mat.set_shader_parameter("cast",cast)
        mat.set_shader_parameter("openings",Vector2(20.,272.))
        t.material=mat
        t.root=Node3D.new()
        t.root.name=names[i]
        add_child(t.root)
        for n in t.across*t.across:
            var patch:=MultiMeshInstance3D.new()
            patch.multimesh=multimesh
            patch.material_override=mat
            patch.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if casts else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            t.root.add_child(patch)
            t.nodes.append(patch)
            t.held.append(Vector2i(1<<30,0))
            t.middle.append(0.)
            t.reach.append(0.)
        surfaces.append(mat)
        tiers.append(t)

# Low quality has the exchange so near that it stays there.
func _change(far:float)->Vector2:
    return change if change.x<1000. else change*clampf(far/FULL,.5,1.)

func _bounds(t:Tier,index:Vector2i,provider:RefCounted)->Vector2:
    # Lowest and highest ground of a block. A column as tall as the map
    # would pass every tilted frustum plane, even behind the aircraft.
    # Half the relief again covers a crest between two samples.
    var lo:=1e9
    var hi:=-1e9
    var edge:=t.spacing*t.cells
    for j in t.samples:
        for i in t.samples:
            var at:=(Vector2(index)+Vector2(i,j)/(t.samples-1.))*edge
            var h:float=provider.elevation(26.-at.y/110790.,119.+at.x/100120.)
            lo=minf(lo,h)
            hi=maxf(hi,h)
    var spare:=20.+.5*(hi-lo)
    return Vector2(maxf(0.,lo)-spare,maxf(0.,hi)+spare+24.)

func _fit(t:Tier,n:int,ground:Vector2,altitude:float)->void:
    var node:=t.nodes[n]
    var edge:=t.spacing*t.cells
    var depth:=ground.y-ground.x
    t.middle[n]=(ground.x+ground.y)*.5
    node.custom_aabb=AABB(Vector3(-edge*.5-24.,-depth*.5,-edge*.5-24.),Vector3(edge+48.,depth,edge+48.))
    # Skip a block only when all of it lies outside the ring.
    var reach:=Vector2((edge+48.)*.7072,depth*.5).length()+slack
    node.visibility_range_begin=maxf(0.,t.inner-reach)
    node.visibility_range_end=t.outer+reach
    t.reach[n]=reach
    node.position.y=t.middle[n]-altitude

## Range of the last crowns for the picture that is drawn now.
func _range(eye:Camera3D,base:ShaderMaterial)->void:
    if not painted or eye==null:return
    var view:=eye.get_viewport()
    var size:Vector2=view.get_visible_rect().size*view.scaling_3d_scale
    var side:=size.y if eye.keep_aspect==Camera3D.KEEP_HEIGHT else size.x
    var focal:=.5*side/tan(deg_to_rad(eye.fov*.5))
    var far:=clampf(focal*FOCAL_LENGTHS,bounds.x,bounds.y)
    if absf(far-sink.y)<1.:return
    sink=SINK*far
    paint=PAINT*far
    base.set_shader_parameter("wood_range",sink)
    base.set_shader_parameter("wood_paint",paint)
    base.set_shader_parameter("wood_rise",RISING*far)
    for mat in surfaces:mat.set_shader_parameter("sink",sink)
    for i in [1,2]:surfaces[i].set_shader_parameter("merge",Vector2(single,MERGED*sink.y))
    surfaces[1].set_shader_parameter("depart",_change(far))
    surfaces[2].set_shader_parameter("arrive",_change(far))
    if far<=fitted and far>fitted*.88:return
    # Blocks follow in steps, a little beyond the crowns.
    fitted=minf(far*1.06,bounds.y)
    var last:Tier=tiers[2]
    last.outer=fitted/.95
    for n in last.nodes.size():last.nodes[n].visibility_range_end=last.outer+last.reach[n]
    var near:=_change(.88*fitted)
    var late:=_change(fitted)
    last.inner=(near.x-near.y)/1.05
    for n in last.nodes.size():last.nodes[n].visibility_range_begin=maxf(0.,last.inner-last.reach[n])
    var middle:Tier=tiers[1]
    middle.outer=(late.x+late.y)/.95
    for n in middle.nodes.size():middle.nodes[n].visibility_range_end=middle.outer+middle.reach[n]

func place(geo:RefCounted,eye:Vector3,provider:RefCounted)->void:
    var began:=Time.get_ticks_usec()
    while not waiting.is_empty() and Time.get_ticks_usec()-began<SURVEY_US:
        var job:Array=waiting.pop_front()
        var tier:Tier=job[0]
        if tier.held[job[1]]==job[2]:_fit(tier,job[1],_bounds(tier,job[2],provider),geo.alt)
    # Assign lattice blocks around the observer. A block is addressed by
    # its index modulo the ring width, so moving one block only touches the
    # row that wraps around. The nodes carry positions for culling alone.
    var origin:=Vector2(geo.world_x,geo.world_z)
    var metric:=Vector2(100120./geo.east_scale,110790./geo.north_scale)
    var at:=origin+Vector2(eye.x,eye.z)*metric
    var datum:=Vector4(origin.x,origin.y,metric.x,geo.alt)
    var moved:=datum!=placed
    placed=datum
    for t in tiers:
        var edge:=t.spacing*t.cells
        var first:=Vector2i(floori(at.x/edge-t.across*.5+.5),floori(at.y/edge-t.across*.5+.5))
        if first==t.first and not moved:continue
        t.first=first
        for n in t.nodes.size():
            var slot:=Vector2i(n%t.across,n/t.across)
            var index:=first+Vector2i(posmod(slot.x-first.x,t.across),posmod(slot.y-first.y,t.across))
            var fresh:=t.held[n]!=index
            if not fresh and not moved:continue
            var node:=t.nodes[n]
            if fresh:
                t.held[n]=index
                if Time.get_ticks_usec()-began<SURVEY_US:_fit(t,n,_bounds(t,index,provider),geo.alt)
                else:
                    waiting.append([t,n,index])
                    _fit(t,n,ANY_GROUND,geo.alt)
                node.set_instance_shader_parameter("block",Vector2(index*t.cells))
            var centre:=((Vector2(index)+Vector2(.5,.5))*edge-origin)/metric
            node.position=Vector3(centre.x,t.middle[n]-geo.alt,centre.y)

func sync(terrain:Node,geo:RefCounted)->void:
    var base:ShaderMaterial=terrain.ground_material
    var changed:bool=previous_map!=terrain.landcover
    var streets:Texture2D=base.get_shader_parameter("local_streets")
    var moved:=road_map!=streets
    if changed:
        previous_map=terrain.landcover
        base.set_shader_parameter("wood_range",sink)
        base.set_shader_parameter("wood_paint",paint)
        base.set_shader_parameter("wood_rise",RISING*sink.y)
        base.set_shader_parameter("wood_shade",floor_shade)
        base.set_shader_parameter("wood_cell",tiers[0].spacing)
        # Width of the terrain mesh per metre of range, from _mesh in terrain.gd.
        base.set_shader_parameter("wood_grid",1.4/terrain.size_m)
    if moved:
        road_map=streets
        base.set_shader_parameter("tree_clearance",terrain.tree_clearance)
    base.set_shader_parameter("grid_origin",Vector2(geo.world_x,geo.world_z))
    var eye:=terrain.get_viewport().get_camera_3d() as Camera3D
    _range(eye,base)
    for mat in surfaces:
        if changed:
            for key in ["detailed","landcover","rivers","water_map","grain","satellite","streets","city_origin","wood_grid"]:
                mat.set_shader_parameter(key,base.get_shader_parameter(key))
        if changed or moved:
            mat.set_shader_parameter("local_streets",streets)
            mat.set_shader_parameter("littoral",base.get_shader_parameter("littoral"))
            mat.set_shader_parameter("tree_clearance",terrain.tree_clearance)
            mat.set_shader_parameter("grounds",base.get_shader_parameter("grounds"))
            mat.set_shader_parameter("has_grounds",base.get_shader_parameter("has_grounds"))
        for key in ["street_map","patch","haze","extinction","origin_height","scales","latitude_factor",
                    "runway_origin","runway_dims","runway_axis","sim_clock","breeze","night","sunlight",
                    "cloud_cover","surface_wetness"]:
            mat.set_shader_parameter(key,base.get_shader_parameter(key))
        mat.set_shader_parameter("grid_origin",Vector2(geo.world_x,geo.world_z))
    visible=previous_map!=null
    if visible:place(geo,eye.global_position if eye!=null else Vector3.ZERO,terrain.provider)
