# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Original museum models. Dimensions and internal routing are visual fits.
## Coordinates are local to the exhibit. The nose or front faces -Z.
const STEEL="82909c"
const LIGHT="c3cbd1"
const DARK="32404b"
const BLACK="161e28"
const COPPER="ae714c"
const GOLD="c69e62"
const RED="cb4937"
const YELLOW="eab246"
const FABRIC="5c6650"
var cover:=Node3D.new()
var chassis:=Node3D.new()
var moving:=Node3D.new()
var finishes:Dictionary={}
var mode:=0
var parts:=0
var home:=Vector2(-.76,.22)
var labels:=[]
var bounds:=AABB()
var _geometries:Dictionary={}

func _init()->void:
    cover.name="Covers"
    chassis.name="Assembly"
    moving.name="Moving"
    add_child(chassis)
    add_child(cover)
    add_child(moving)

func display_mode(which:int)->void:
    mode=which
    cover.visible=which!=1
    for group in [cover,chassis,moving]:
        for piece in group.get_children():
            piece.material_override=_finish("dae2ec",false) if which==2 else null

func _finish(tone:String,metal:=true)->StandardMaterial3D:
    var key:=tone+str(metal)
    if finishes.has(key):return finishes[key]
    var paint:=StandardMaterial3D.new()
    paint.albedo_color=Color(tone)
    paint.roughness=.56 if metal else .82
    paint.metallic=.51 if metal else .045
    paint.cull_mode=BaseMaterial3D.CULL_DISABLED
    finishes[key]=paint
    return paint

# Batch rigid pieces by material and transform group. No per-frame rebuild.
func _put(group:Node3D,shape:Mesh,paint:String,pos:Vector3,basis:=Basis.IDENTITY,metal:=true)->void:
    if not _geometries.has(group):_geometries[group]={}
    var batch:Dictionary=_geometries[group]
    var mat:=_finish(paint,metal)
    if not batch.has(mat):
        var tool:=SurfaceTool.new()
        tool.begin(Mesh.PRIMITIVE_TRIANGLES)
        tool.set_material(mat)
        batch[mat]=tool
    var pose:=Transform3D(basis,pos)
    batch[mat].append_from(shape,0,pose)
    var box:=pose*shape.get_aabb()
    bounds=box if parts==0 else bounds.merge(box)
    parts+=1

func _seal()->void:
    for group in _geometries:
        for mat in _geometries[group]:
            var piece:=MeshInstance3D.new()
            var tool:SurfaceTool=_geometries[group][mat]
            piece.mesh=tool.commit()
            group.add_child(piece)
    _geometries.clear()
    var lo:=bounds.position
    var hi:=bounds.end
    set_meta("extent",[[lo.x,lo.y,lo.z],[hi.x,hi.y,hi.z]])

func _box(group:Node3D,tone:String,pos:Vector3,dims:Vector3,rot:=Vector3.ZERO,metal:=true)->void:
    var shape:=BoxMesh.new()
    shape.size=dims
    _put(group,shape,tone,pos,Basis.from_euler(rot),metal)

func _rod(group:Node3D,tone:String,a:Vector3,b:Vector3,r:float,end:=-1.,n:=16,metal:=true)->void:
    var axis:=b-a
    if axis.length_squared()<1e-10:return
    var tube:=CylinderMesh.new()
    tube.height=axis.length()
    tube.bottom_radius=r
    tube.top_radius=r if end<0. else end
    tube.radial_segments=n
    tube.rings=1
    var rot:=Basis(Quaternion(Vector3.UP,axis.normalized()))
    _put(group,tube,tone,(a+b)*.5,rot,metal)

func _ring(group:Node3D,tone:String,pos:Vector3,r:float,wire:float,rot:=Vector3(PI*.5,0,0))->void:
    var hoop:=TorusMesh.new()
    hoop.inner_radius=r-wire
    hoop.outer_radius=r+wire
    hoop.rings=48 if r>.12 else 24
    hoop.ring_segments=8
    _put(group,hoop,tone,pos,Basis.from_euler(rot))

func _hose(group:Node3D,tone:String,path:Array,r:float,metal:=true)->void:
    for i in range(1,path.size()):_rod(group,tone,path[i-1],path[i],r,r,10,metal)

func _polar(rad:float,angle:float,z:float)->Vector3:
    return Vector3(cos(angle)*rad,sin(angle)*rad,z)

# A ruled grid with shared normals for blades, ducts and shaped cushions.
func _sheet(group:Node3D,tone:String,rows:Array,metal:=true)->void:
    var st:=SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var stride:int=rows[0].size()
    for j in rows.size():
        for i in stride:
            st.set_uv(Vector2(float(i)/(stride-1),float(j)/(rows.size()-1)))
            st.add_vertex(rows[j][i])
            if i>0 and j>0:
                var k:=j*stride+i
                for idx in [k-stride-1,k-stride,k,k-stride-1,k,k-1]:st.add_index(idx)
    st.generate_normals()
    _put(group,st.commit(),tone,Vector3.ZERO,Basis.IDENTITY,metal)

func _shell(group:Node3D,tone:String,profile:Array,start:=0.,sweep:=TAU)->void:
    var n:=maxi(8,ceili(sweep*12.))
    var rows:=[]
    for sec in profile:
        var pts:=[]
        for i in n+1:pts.append(_polar(sec[1],start+sweep*i/n,sec[0]))
        rows.append(pts)
    _sheet(group,tone,rows)
