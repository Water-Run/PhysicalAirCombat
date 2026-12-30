# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Tapered tower sections use exactly the corner sequence collected by
## Scenery. Cable diameters and lamp radii are in metres, never UI pixels.
const GEO=preload("res://geo.gd")
const CORE=preload("res://shaders/bridge_tower.gdshader")
const FONT=preload("res://fonts/NotoSansSC.ttf")
const LIGHT=preload("res://shaders/bridge_wire.gdshader")
const TRIANGLES:=[0,1,2,2,3,0]
const CORNERS:=[Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]
var catalogue:Array[Dictionary]=[]
var tower:=ShaderMaterial.new()
var fine:=ShaderMaterial.new()
var low:=false
var members:=0
var cables:=0

static func _xyz(row:Array,j:=0)->Vector3:
    return Vector3(row[j],row[j+1],row[j+2])

static func _beam(st:SurfaceTool,data:Array,paint:int)->void:
    var corners:=PackedVector3Array()
    for p in data:corners.append(_xyz(p))
    st.set_uv2(Vector2(paint,0.))
    for axis in 3:
        var a:=1<<axis
        var b:=1<<((axis+1)%3)
        var c:=1<<((axis+2)%3)
        for side in [0,a]:
            var q:=[side,side|b,side|b|c,side|c]
            var u:=corners[q[1]]-corners[q[0]]
            var v:=corners[q[3]]-corners[q[0]]
            var normal:=u.cross(v).normalized()*(1. if side else -1.)
            st.set_normal(normal)
            var size:=Vector2(u.length(),v.length())
            for index in TRIANGLES:
                var j:int=index if not side else 3-index
                st.set_uv((CORNERS[j]*.5+Vector2.ONE*.5)*size)
                st.add_vertex(corners[q[j]])

static func _wire(st:SurfaceTool,row:Array)->void:
    var a:=_xyz(row)
    var b:=_xyz(row,3)
    var axis:=b-a
    st.set_normal(axis.normalized())
    st.set_uv2(Vector2(row[7],row[6]))
    for i in TRIANGLES:
        var uv:Vector2=CORNERS[i]
        st.set_uv(Vector2(uv.x,axis.length() if uv.y>0 else 0.))
        st.add_vertex(b if uv.y>0 else a)

static func _mark(st:SurfaceTool,row:Array)->void:
    var pos:=_xyz(row)
    st.set_normal(Vector3.UP)
    st.set_uv2(Vector2(row[4],-row[3]))
    for i in TRIANGLES:
        st.set_uv(CORNERS[i])
        st.add_vertex(pos)

func _object(parent:Node3D,surface:SurfaceTool,material:ShaderMaterial,label:String,casts:bool)->void:
    var item:=MeshInstance3D.new()
    item.name=label
    item.mesh=surface.commit()
    item.material_override=material
    item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if casts else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    item.extra_cull_margin=148. if casts else 64.
    item.visibility_range_end=(36000. if low else 51000.) if casts else (13200. if low else 25000.)
    parent.add_child(item)

func open(root:String,compact:bool)->bool:
    low=compact
    var path:=root+"/city/bridge-markers.json"
    if not FileAccess.file_exists(path):return true
    var raw=JSON.parse_string(FileAccess.get_file_as_string(path))
    if not raw is Dictionary or int(raw.get("format",0))!=1 or not raw.get("sites") is Array:return false
    tower.shader=CORE
    fine.shader=LIGHT
    # Cables and obstruction lamps may lie below dense cloud.
    # Compose them before the integrated atmospheric pass.
    fine.render_priority=-89
    for site in raw.sites:
        if not site is Dictionary or site.hulls.size()!=site.paint.size() or site.hulls.is_empty():return false
        var basis_:=GEO.new()
        basis_.set_origin([site.lat,site.lon,site.base])
        var parent:=Node3D.new()
        parent.name=site.key
        add_child(parent)
        var body:=SurfaceTool.new()
        body.begin(Mesh.PRIMITIVE_TRIANGLES)
        for k in site.hulls.size():
            if site.hulls[k].size()!=8:return false
            _beam(body,site.hulls[k],int(site.paint[k]))
            members+=1
        _object(parent,body,tower,"Structure",true)
        # Inscription plates are rigidly tied to the crossbeam; both
        # sides are front-facing from their respective carriageways.
        for tag in site.get("labels",[]):
            var letters:=Label3D.new()
            var direction:=_xyz(tag.axis)
            letters.font=FONT
            letters.text=tag.text
            letters.font_size=100
            letters.pixel_size=tag.h/100.
            letters.position=_xyz(tag.p)
            letters.rotation.y=atan2(direction.x,direction.z)
            letters.outline_size=4
            letters.alpha_cut=Label3D.ALPHA_CUT_DISCARD
            letters.modulate=Color("dc2818")
            letters.outline_modulate=Color("a32316")
            letters.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            letters.double_sided=false
            letters.visibility_range_end=1780.
            parent.add_child(letters)
        var wires:=SurfaceTool.new()
        wires.begin(Mesh.PRIMITIVE_TRIANGLES)
        for row in site.wires:
            if row.size()!=8:return false
            _wire(wires,row)
            cables+=1
        for row in site.marks:
            if row.size()!=5:return false
            _mark(wires,row)
        _object(parent,wires,fine,"Stays",false)
        catalogue.append({"geo":basis_,"node":parent})
    return true

func sync(geo:GEO,air:Dictionary)->void:
    if catalogue.is_empty():return
    var convergence:=tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale)
    for mat in [tower,fine]:
        mat.set_shader_parameter("convergence",convergence)
        for key in ["night","haze","extinction"]:mat.set_shader_parameter(key,air[key])
    var reach:=37700. if low else 52700.
    for entry in catalogue:
        var ref:GEO=entry.geo
        var node:Node3D=entry.node
        var delta:=Vector3((ref.lon-geo.lon)*geo.east_scale,ref.alt-geo.alt,(geo.lat-ref.lat)*geo.north_scale)
        node.visible=delta.length_squared()<reach*reach
        if not node.visible:continue
        node.position=delta
        node.scale=Vector3(geo.east_scale/ref.east_scale,1.,geo.north_scale/ref.north_scale)
