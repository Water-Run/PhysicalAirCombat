# SPDX-License-Identifier: GPL-3.0-or-later
extends MeshInstance3D
## Diagnostic overlay. All anchors, force and relative-velocity samples
## come from the same field as the skin, including paused and replay frames.
var lines:=ImmediateMesh.new()
var field:=PackedFloat32Array()
var radius:=1.
var samples:=0
var last_time:=-1.
var last_mode:=-1

func _init()->void:
    name="SurfaceLoads"
    mesh=lines
    var ink:=StandardMaterial3D.new()
    ink.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    ink.vertex_color_use_as_albedo=true
    ink.cull_mode=BaseMaterial3D.CULL_DISABLED
    material_override=ink
    cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _xyz(x:int,row:int)->Vector3:
    var at:=(row*64+x)*4
    return Vector3(field[at],field[at+1],field[at+2])

func _value(x:int,row:int)->float:
    return field[4*(row*64+x)+3]

func _tri(a:Vector3,b:Vector3,c:Vector3,color:Color)->void:
    lines.surface_set_color(color)
    lines.surface_add_vertex(a)
    lines.surface_add_vertex(b)
    lines.surface_add_vertex(c)

func _segment(a:Vector3,b:Vector3,half:float,ink:Color,arrow:=false)->void:
    var dir:=a.direction_to(b)
    if dir.length_squared()<.01:return
    var cross:=dir.cross(Vector3.UP if absf(dir.y)<.9 else Vector3.RIGHT).normalized()*half
    for side in [cross,dir.cross(cross)]:
        var edge:Vector3=b-dir*half*6. if arrow else b
        _tri(a-side,a+side,edge+side,ink)
        _tri(a-side,edge+side,edge-side,ink)
        if arrow:_tri(edge-side*3.4,edge+side*3.4,b,ink)

func _flow(point:Vector3,relative:Vector3,force:Vector3,area:float,time:float)->void:
    var speed:=relative.length()
    if speed<.3 or area<=.0001:return
    var air:=-relative/speed
    var span:=clampf(sqrt(area)*1.63,radius*.16,radius*.58)
    var center:=point-air*span*.44
    var end:=center+air*span
    var w:=radius*.00123
    _segment(center,end,w,Color(.17,.68,.92))
    # A short moving arrow samples the tangent, not a CFD streamline.
    # The visual time scale is reduced so individual directions are legible.
    var offset:=fposmod(speed*time*.036,span*.68)
    _segment(center+air*offset,center+air*(offset+span*.30),w*2.,Color(.84,.97,1.),true)
    if force.length()>.5:
        var pressure:=force.length()/area
        _segment(point,point+force.normalized()*radius*(.04+.223*tanh(pressure/8500.)),w*1.85,Color(1.,.76,.21),true)
    samples+=1

func _lamp(point:Vector3,demand:float)->void:
    var hue:=Color(.15,.92,.72).lerp(Color(1.,.76,.19),clampf(demand,0.,1.))
    if demand>=1.:hue=Color(1.,.12,.045)
    var r:=radius*.010
    var rim:=[Vector3.LEFT,Vector3.FORWARD,Vector3.RIGHT,Vector3.BACK]
    for i in 4:
        var a:Vector3=point+rim[i]*r
        var b:Vector3=point+rim[(i+1)%4]*r
        _tri(a,b,point+Vector3.UP*r,hue)
        _tri(b,a,point-Vector3.UP*r,hue*.72)
    samples+=1

func paint(data:PackedFloat32Array,which:int,time:float,size_m:float)->void:
    visible=which in [4,6] and data.size()==16384
    if not visible:return
    if last_time==time and last_mode==which:return
    last_time=time
    last_mode=which
    field=data
    radius=maxf(2.,size_m)
    lines.clear_surfaces()
    samples=0
    lines.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
    for part in 16:
        var area:=_value(10+part,32)
        if area<=.0001:continue
        var point:=_xyz(0,part)
        var h:=_xyz(1,part)
        var force:=_xyz(10+part,32)
        var air:=_xyz(10+part,33)
        var sign_:=1. if point.x>=0. else -1.
        if which==6:
            var marker:=point+Vector3.UP*(h.y+radius*.025)
            if part in [11,12]:marker=point+Vector3.RIGHT*sign_*(h.x+radius*.041)
            var stress:=maxf(_xyz(2,part).x,_value(10+part,33))
            _segment(point,marker,radius*.0013,Color(.59,.72,.86))
            _lamp(marker,stress)
        elif part not in [3,4,5,6,13,14,15]:
            var normal:=Vector3.RIGHT*sign_ if part in [11,12] else Vector3.UP
            for side in [-1.,1.]:
                var tip:Vector3=point+normal*side*(absf(h.dot(normal))+radius*.024)
                _flow(tip,air,force,area,time)
    if which==4:
        for side in 2:
            for i in range(0,10,2):
                var area:=_value(i+10,34+side)*_value(i,34+side)
                if area<.001:continue
                var pressure:=_xyz(i,32+side)
                var point:=_xyz(i,34+side)
                var air:=_xyz(i+10,34+side)
                _flow(point+Vector3.UP*radius*.03,air,Vector3(0,pressure.x,pressure.y)*area,area,time)
    if samples==0:
        _tri(Vector3.ZERO,Vector3.ZERO,Vector3.ZERO,Color.BLACK)
        visible=false
    lines.surface_end()
