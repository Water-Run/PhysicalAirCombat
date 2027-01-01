# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Section the *baked pressure wall*. Works with a saddle, two separate
## intersections, or a hole around an intake. A fan about a polygon centre
## would fill the duct. Only built for the paused viewer on explicit request.
const GLASS=preload("res://shaders/fuel_section.gdshader")

# Return the same intersection for either orientation of an indexed edge.
static func _point(a:int,b:int,vertices:PackedVector3Array,h:PackedFloat64Array)->Vector3:
    var lo:=mini(a,b)
    var hi:=maxi(a,b)
    if h[lo]==0.:return vertices[lo]
    if h[hi]==0.:return vertices[hi]
    return vertices[lo].lerp(vertices[hi],h[lo]/(h[lo]-h[hi]))

static func _add(triangles:PackedVector3Array,a:Vector3,b:Vector3,c:Vector3)->void:
    if (b-a).cross(c-a).length_squared()<1.e-20:return
    triangles.append(a)
    triangles.append(b)
    triangles.append(c)

static func _edge_x(edge:Vector4,y:float)->float:
    return lerpf(edge.x,edge.z,(y-edge.y)/(edge.w-edge.y))

static func _key(point:Vector3,across:Vector3,along:Vector3)->Vector2:
    return Vector2(point.dot(across),point.dot(along))

static func section(vertices:PackedVector3Array,indices:PackedInt32Array,plane:Vector4)->PackedVector3Array:
    var triangles:=PackedVector3Array()
    var n:=Vector3(plane.x,plane.y,plane.z)
    if n.length_squared()<1.e-9:return triangles
    var origin:=-plane.w*n/n.length_squared()
    n=n.normalized()
    var across:=n.cross(Vector3.FORWARD if absf(n.z)<.92 else Vector3.RIGHT).normalized()
    var along:=n.cross(across)
    var h:=PackedFloat64Array()
    h.resize(vertices.size())
    for i in vertices.size():h[i]=n.dot(vertices[i]-origin)
    var starts:={}
    var stops:={}
    var marks:={}
    var edges:=PackedVector4Array()
    for k in range(0,indices.size(),3):
        var a:=indices[k]
        var b:=indices[k+1]
        var c:=indices[k+2]
        var x:=h[a]>=0.
        var y:=h[b]>=0.
        var z:=h[c]>=0.
        if x==y and y==z:continue
        # Isolate the vertex on one side of the plane. Use a half-open
        # convention on coplanar edges and keep the original topology.
        if x==y:
            var old:=a
            a=c
            c=old
        elif x==z:
            var old:=a
            a=b
            b=old
        var p:=_key(_point(a,b,vertices,h),across,along)
        var q:=_key(_point(a,c,vertices,h),across,along)
        if q.y==p.y:continue
        if p.y>q.y:
            var swap:=p
            p=q
            q=swap
        if not starts.has(p.y):starts[p.y]=[]
        if not stops.has(q.y):stops[q.y]=[]
        marks[p.y]=true
        marks[q.y]=true
        starts[p.y].append(edges.size())
        stops[q.y].append(edges.size())
        edges.append(Vector4(p.x,p.y,q.x,q.y))
    var active:={}
    var cuts:=marks.keys()
    cuts.sort()
    for i in range(1,cuts.size()):
        var low:float=cuts[i-1]
        var high:float=cuts[i]
        for j in stops.get(low,[]):active.erase(j)
        for j in starts.get(low,[]):active[j]=true
        if high-low<1.e-8:continue
        var span:=active.keys()
        var middle:=(low+high)*.5
        span.sort_custom(func(a,b):return _edge_x(edges[a],middle)<_edge_x(edges[b],middle))
        # Even-odd rule across each slab, including inner rings with the
        # opposite winding. A broken wall must never bridge a missing edge.
        if span.size()%2!=0:continue
        var lower:=origin+along*low
        var upper:=origin+along*high
        for j in range(0,span.size(),2):
            var l:=edges[span[j]]
            var r:=edges[span[j+1]]
            var a:=lower+across*_edge_x(l,low)
            var b:=lower+across*_edge_x(r,low)
            var c:=upper+across*_edge_x(r,high)
            var d:=upper+across*_edge_x(l,high)
            _add(triangles,a,b,c)
            _add(triangles,a,c,d)
    return triangles

static func rest_transform(node:MeshInstance3D)->Transform3D:
    var coat:ShaderMaterial=node.material_override
    var q:Projection=coat.get_shader_parameter("reference")
    return Transform3D(Basis(Vector3(q.x.x,q.x.y,q.x.z),Vector3(q.y.x,q.y.y,q.y.z),
        Vector3(q.z.x,q.z.y,q.z.z)),Vector3(q.w.x,q.w.y,q.w.z))

static func local_plane(basis_:Transform3D,plane:Vector4)->Vector4:
    var n:=Vector3(plane.x,plane.y,plane.z)
    var dir:=basis_.basis.transposed()*n
    return Vector4(dir.x,dir.y,dir.z,plane.w+n.dot(basis_.origin))

static func attach(node:MeshInstance3D,slice:Vector4,liquid:Vector4,fill:float)->Array:
    var caps:=[]
    if fill<=0.:return caps
    var ref:=rest_transform(node)
    # The telemetry uses each baffle's own longitudinal origin, as does
    # the wet-wall shader. Clip in body axes before transforming to the
    # selected mesh's local space, never in the current camera axes.
    liquid.w-=liquid.z*ref.origin.z
    var free:=local_plane(ref,liquid)
    var face:=local_plane(ref,slice)
    if free==Vector4.ZERO and fill<1.:return caps
    var source:=node.mesh.surface_get_arrays(0)
    var vertices:PackedVector3Array=source[Mesh.ARRAY_VERTEX]
    var indices:PackedInt32Array=source[Mesh.ARRAY_INDEX]
    for horizontal in [true,false]:
        var contour:=section(vertices,indices,free if horizontal else face)
        if contour.is_empty():continue
        var arrays:=[]
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX]=contour
        var shape:=ArrayMesh.new()
        shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
        var cap:=MeshInstance3D.new()
        cap.name="Free surface" if horizontal else "Liquid section"
        cap.mesh=shape
        cap.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        var coat:=ShaderMaterial.new()
        coat.shader=GLASS
        coat.set_shader_parameter("limit_plane",face if horizontal else -free)
        coat.set_shader_parameter("exposed",horizontal)
        coat.render_priority=3 if horizontal else 4
        cap.material_override=coat
        node.add_child(cap)
        caps.append(cap)
    return caps
