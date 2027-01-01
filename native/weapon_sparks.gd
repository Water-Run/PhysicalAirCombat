# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://round_contacts.gd"
## One additional batch for muzzle flashes, spall, spray and soil grains.
## World-space origins survive rebasing and the age is always the tape age.
var impulses:Array[Dictionary]=[]
var marks:Array[Dictionary]=[]
var bed:=MultiMesh.new()
var paint:=ShaderMaterial.new()

func _ready()->void:
    super._ready()
    name="WeaponTransients"
    var plane:=PlaneMesh.new()
    plane.size=Vector2(2.,2.)
    plane.subdivide_width=31
    plane.subdivide_depth=31
    paint.shader=preload("res://shaders/impact.gdshader")
    plane.material=paint
    bed.mesh=plane
    bed.transform_format=MultiMesh.TRANSFORM_3D
    bed.use_custom_data=true
    bed.use_colors=true
    bed.instance_count=96
    bed.visible_instance_count=0
    var layer:=MultiMeshInstance3D.new()
    layer.name="ContactPlanes"
    layer.multimesh=bed
    layer.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(layer)

func reset()->void:
    impulses.clear()
    marks.clear()

func mark(e:Dictionary,at:float,size:float,tint:Color)->void:
    var g:Dictionary=e.ground
    var normal:=RIG.vec(g.normal).normalized()
    if normal.length_squared()<.9:return
    var along:=RIG.vec(g.incoming).normalized().slide(normal)
    var oblique:=along.length()
    if oblique<.001:along=normal.cross(Vector3.RIGHT if absf(normal.x)<.9 else Vector3.BACK)
    along=along.normalized()
    var wet:bool=g.material=="water"
    var radius:=(1.53 if wet else .18)*size
    var frame:=Basis(along,normal,along.cross(normal))
    var shape:=frame.scaled_local(Vector3(radius*(1.+oblique*(.16 if wet else 1.2)),radius,radius))
    marks.append({"at":at,"pos":e.position,"shape":shape,"n":normal,"tint":tint,
        "wet":wet,"life":minf(2.4,1.18*sqrt(size)) if wet else 2.4,"skew":oblique,"seed":int(e.get("seq",e.tick))*.17})
    if marks.size()>bed.instance_count:marks.pop_front()

func _paint_marks(geo:GEO,clock:float,day:float)->void:
    paint.set_shader_parameter("daylight",day)
    var shown:=0
    for i in range(marks.size()-1,-1,-1):
        var m:Dictionary=marks[i]
        var t:float=(clock-m.at)/m.life
        if t>=1.:
            marks.remove_at(i)
            continue
        if t<0.:continue
        var pos:=geo.local(m.pos)+Vector3(m.n)*(.045 if m.wet else .012)
        bed.set_instance_transform(shown,Transform3D(m.shape,pos))
        bed.set_instance_custom_data(shown,Color(t,1. if m.wet else 0.,m.skew,m.seed))
        bed.set_instance_color(shown,m.tint)
        shown+=1
    bed.visible_instance_count=shown

func emit(e:Dictionary,at:float,wind:Vector3)->void:
    var gun:bool=e.key=="gun"
    var work:=float(e.get("muzzleJ",0.)) if gun else float(e.get("workJ",0.))
    if work<=0.:return
    var g:Dictionary=e.get("ground",{})
    var axis:=RIG.vec(e.axis if gun else g.normal).normalized()
    if axis.length_squared()<.9:return
    var carrier:=RIG.vec(e.get("carrier",[0.,0.,0.])) if gun else RIG.vec(g.incoming)
    var normal_work:=float(g.get("normalJ",0.))+float(e.get("burstWorkJ",0.))
    var power:=pow((work if gun else .18*work+.82*normal_work)/24000.,.25)
    impulses.append({"time":at,"pos":e.position,"seed":int(e.get("seq",e.tick))*.711,
        "v":carrier,"wind":wind,"axis":axis,"size":clampf(power,.15,4.),
        "material":g.get("material","gun"),"loose":g.get("loose",0.),"rain":g.get("rain",0.),
        "life":.044 if gun else clampf(.26*power,.12,.74)})
    if impulses.size()>96:impulses.pop_front()

func draw_at(geo:GEO,clock:float,lamp:OmniLight3D,day:float)->void:
    count=0
    _paint_marks(geo,clock,day)
    for i in range(impulses.size()-1,-1,-1):
        var q:Dictionary=impulses[i]
        var t:=clock-float(q.time)
        if t>=q.life:
            impulses.remove_at(i)
            continue
        if t<0.:continue
        var p:=geo.local(q.pos)
        var n:Vector3=q.axis
        var u:=n.cross(Vector3.UP if absf(n.y)<.9 else Vector3.RIGHT).normalized()
        var v:=n.cross(u)
        var size:=float(q.size)
        var wind:Vector3=q.wind
        var velocity:Vector3=q.v
        if q.material=="gun":
            # Unburnt gases expand out of the moving muzzle. The first
            # lobe is attached briefly, the rest travels down the axis.
            var flash:=exp(-t*126./size)
            var root:=p+velocity*t
            var length_:=size*(.22+.64*(1.-exp(-t*405.)))
            var head:=root+n*length_*.41
            _light(head,n,size*.122,length_,.99,flash)
            _light(head+n*length_*.17,n,size*.246,length_*1.12,.52,flash*.54)
            for j in 5:
                var a:=float(q.seed)+j*2.39996
                var direction:=(n+(u*cos(a)+v*sin(a))*.34).normalized()
                _light(root+direction*length_*.45,direction,.054*size,length_*.84,.38,flash*.54)
            if flash*size*6.>lamp.light_energy:
                lamp.position=head
                lamp.light_energy=flash*size*6.
                lamp.omni_range=3.4*size
            continue
        var wet:bool=q.material=="water"
        var hardness:=1.-float(q.loose)
        var skid:=velocity-n*velocity.dot(n)
        var skew:=skid/maxf(1.,velocity.length())
        var grains:=clampi(ceili(size*(39. if wet else 13.)),5,66)
        for k in grains:
            var angle:=float(q.seed)+k*2.399963
            var share:=fposmod(angle*4.047,1.)
            var age:=t/(float(q.life)*(.46+.54*share))
            if age>=1.:continue
            var side:=u*cos(angle)+v*sin(angle)
            var luminous:=not wet and hardness>.45 and share<hardness*.56
            var speed:=(6.+12.*share)*sqrt(size)
            var eject:=(n*(.36+share)+side*.83+skew*.92).normalized()*speed
            if wet:eject=(n*(.38+share*(1.+.44*side.x))+side*.52+skew*.48)*speed*.86
            if luminous:eject*=2.1
            var drag:=4.+3.*share
            var retain:=exp(-drag*t)
            var terminal:=wind+Vector3.DOWN*(9.80665/drag)
            var delta:=terminal*t+(eject-terminal)*((1.-retain)/drag)
            if delta.dot(n)<-.001:continue
            var tangent:=terminal+(eject-terminal)*retain
            var radius:=size*(.013+.011*share)
            var length_:=radius+minf(.33,tangent.length()*minf(t,.005))
            var tint:=Color(.49,.72,1.) if wet else Color(.47,.44,.41)
            var glow:=.13*day
            if wet:
                glow=.49*day
                length_*=1.6
            if luminous:
                tint=Color.WHITE
                glow=exp(-11.*t-.09*float(q.rain))
            _light(p+delta,tangent.normalized(),radius,length_,1.-age if luminous else 1.,
                glow*(1.-age),tint)
    _submit()
    visible=count>0 or bed.visible_instance_count>0
