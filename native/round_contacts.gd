# SPDX-License-Identifier: GPL-3.0-or-later
extends MultiMeshInstance3D
## Brief light from material already charged by the solver. No secondary
## projectile, opening or damage event is produced by the display.
const GEO=preload("res://geo.gd")
const RIG=preload("res://rig.gd")
const LIGHT=preload("res://shaders/contact_light.gdshader")
var records:=PackedFloat32Array()
var count:=0
# The aircraft shader projects a cut on the first three sections along
# the radial line from the section centre. Locate that same painted
# surface, once per face. Material coordinates and energy are unchanged.
var offsets:Dictionary={}
var updated:Dictionary={}

func _paint(rig:RIG,part:int,rest:Vector3,centre:Vector3)->Vector3:
    if not rig.surfaces.has(part):return Vector3.ZERO
    var radial:=rest-centre
    if radial.length_squared()<.0001:return Vector3.ZERO
    var span:=radial.length()
    radial/=span
    var start:=rest+radial*span
    var best:=span
    for node:MeshInstance3D in rig.surfaces[part]:
        if not is_instance_valid(node) or node.get_meta("inside_part",false) or node.get_meta("spar",false):continue
        var coat:=node.get_surface_override_material(0) as ShaderMaterial
        if not coat or coat.shader!=RIG.SKIN or coat.get_shader_parameter("under_skin")==true:continue
        var transform:=Transform3D(Projection(coat.get_shader_parameter("reference")))
        var inverse:=transform.affine_inverse()
        var origin:=inverse*start
        var direction:=-(inverse.basis*radial).normalized()
        var bounds:=node.get_aabb()
        if bounds.intersects_ray(origin,direction)==null:continue
        if not node.has_meta("contact_faces"):
            var tri:=node.mesh.generate_triangle_mesh()
            if tri==null:continue
            node.set_meta("contact_faces",tri)
        var solid:=node.get_meta("contact_faces") as TriangleMesh
        var hit:=solid.intersect_ray(origin,direction)
        if hit.is_empty():continue
        var d:=radial.dot(transform*Vector3(hit.position)-rest)
        if absf(d)<absf(best):best=d
    return radial*best if absf(best)<span else Vector3.ZERO

func _offset(row:Array,aircraft:Dictionary)->Vector3:
    if row.size()<9 or row[7].size()!=5:return Vector3.ZERO
    var ref:Array=row[7]
    var rig:=aircraft.get(int(ref[0])) as RIG
    if not is_instance_valid(rig):return Vector3.ZERO
    var key:=int(row[0])*16+(int(row[9])+1 if row.size()==11 else int(row[8]))
    var cached:Array=offsets.get(key,[])
    if cached.is_empty() or cached[0]!=rig.get_instance_id() or cached[1]!=ref:
        var rest:=RIG.vec(ref[2])
        var local:=_paint(rig,int(ref[1]),rest,Vector3(ref[3],ref[4],rest.z))
        cached=[rig.get_instance_id(),ref,local]
    updated[key]=cached
    return rig.global_transform.basis*Vector3(cached[2])


func _ready()->void:
    name="MaterialGlints"
    var batch:=MultiMesh.new()
    batch.transform_format=MultiMesh.TRANSFORM_3D
    batch.use_colors=true
    var strip:=SphereMesh.new()
    strip.radius=.5
    strip.height=1.
    strip.radial_segments=10
    strip.rings=5
    var paint:=ShaderMaterial.new()
    paint.shader=LIGHT
    strip.material=paint
    batch.mesh=strip
    multimesh=batch
    cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    hide()

func _light(point:Vector3,axis:Vector3,radius:float,length_:float,heat:float,brightness:float,tint:=Color.WHITE)->void:
    if brightness<=.002 or axis.length_squared()<.5:return
    if count*16>=records.size():records.resize(maxi(256,records.size()*2))
    var up:=Vector3.UP if absf(axis.y)<.93 else Vector3.RIGHT
    var u:=axis.cross(up).normalized()*radius
    var v:=axis.cross(u)
    var w:=axis*length_
    var i:=count*16
    records[i]=u.x
    records[i+1]=v.x
    records[i+2]=w.x
    records[i+3]=point.x
    records[i+4]=u.y
    records[i+5]=v.y
    records[i+6]=w.y
    records[i+7]=point.y
    records[i+8]=u.z
    records[i+9]=v.z
    records[i+10]=w.z
    records[i+11]=point.z
    records[i+12]=tint.r
    records[i+13]=tint.g*(.24+.64*heat)
    records[i+14]=tint.b*(.035+.66*heat*heat)
    records[i+15]=clampf(brightness,0.,1.)
    count+=1

func _contact(row:Array,geo:GEO,wind:Vector3,aircraft:Dictionary)->void:
    if not row.size() in [8,9,11]:return
    var t:=float(row[1])
    var work:=float(row[5])
    if work<=0. or t<0. or t>=.18:return
    var fragment:=row.size()==11
    var heat:=float(row[10]) if fragment else 0.
    var strength:=1.-exp(-sqrt((work+heat)*.00031))
    var normal:=RIG.vec(row[4]).normalized()
    if normal.length_squared()<.5:return
    var carrier:=RIG.vec(row[3])
    var start:=geo.local(row[2])+_offset(row,aircraft)
    var width:=float(row[6])*.001
    var duration:=.18*sqrt(strength)
    if t>=duration:return
    var rear:=bool(row[8] if fragment else row[-1])
    var seed:=float(int(row[0])%991)*.739+(1.45 if rear else 0.)+(.413*int(row[9]) if fragment else 0.)
    var right:=normal.cross(Vector3.UP if absf(normal.y)<.95 else Vector3.RIGHT).normalized()
    var up:=right.cross(normal)
    # An optical envelope at the first or last paid face. Exit delay
    # and receiver motion are already in the recorded sample.
    var flash:=strength*exp(-t*79.)
    var center:=start+normal*.015+carrier*t
    _light(center,normal,width*(1.+3.3*flash),width*2.35,1.,flash*1.43)
    # A broad, short reflection from the disturbed face, followed by
    # finer, faster streaks. Neither layer changes the opening radius.
    if not fragment:
        _light(center,normal,width*(2.7+5.*strength),width*.85,.46,flash*.61)
    if heat>0.:
        var glow:=(1.-exp(-heat*.014))*exp(-t*22.)
        _light(center,normal,width*(1.7+glow),width*1.4,.42,glow)
    var samples:=ceili(strength*(5. if fragment else 18.))
    for k in samples:
        var u:=(float(k)+.5)/samples
        var age:=t/(duration*(.48+.52*u))
        if age>=1.:continue
        var angle:=seed+2.39996323*k
        var cosine:=sqrt(u) if rear else .22+.74*u
        var direction:=normal*cosine+(right*cos(angle)+up*sin(angle))*sqrt(1.-cosine*cosine)
        var strand:=fposmod(.429*k+seed,1.)
        var relative:=carrier-wind+direction*(strength*(9.+48.*strand*strand))
        # A small luminous trail subject to air damping. Position and
        # velocity come from the same closed form even on a reverse seek.
        var damping:=4.+6.*u
        var retain:=exp(-damping*t)
        var travel:=(1.-retain)/damping
        var drift:=Vector3.DOWN*(9.80665/damping)
        var point:=start+(wind+drift)*t+(relative-drift)*travel
        var tangent:=(relative-drift)*retain+wind+drift-carrier*retain
        var length_:=width+minf(.27,tangent.length()*minf(.006,t))
        var fade:=strength*(1.-age)*(1.-age)
        _light(point,tangent.normalized(),width*(.24+.54*fade),length_,1.-age,fade*(.96+strand))

func sync(rows:Array,geo:GEO,breeze:Array,aircraft:Dictionary)->void:
    count=0
    updated={}
    if not rows.is_empty():
        var wind:=Vector3(breeze[1],breeze[2],-breeze[0])
        for row in rows:_contact(row,geo,wind,aircraft)
    offsets=updated
    _submit()

func _submit()->void:
    visible=count>0
    if count==0:
        multimesh.visible_instance_count=0
        return
    var capacity:=records.size()>>4
    if multimesh.instance_count!=capacity:multimesh.instance_count=capacity
    multimesh.buffer=records
    multimesh.visible_instance_count=count
