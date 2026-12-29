# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Short camera exposures for physical propellers. Each instance uses the
## actual blade mesh, the hub's instantaneous angular velocity and that
## frame's bearing pitch. There is no second animation clock or disc sprite.
var taps:=PackedFloat32Array()
var rows:Array=[]

func bind(actions:Array,quality:int)->void:
    var half:=8 if quality>=3 else 4
    for k in range(-half,half+1):
        if k!=0:taps.append(float(k)/(2*half+1))
    for a in actions:
        if a.label!="propeller":continue
        var hub:Node3D=a.node
        var blades:Array=[]
        for cuff in hub.get_children():
            if cuff.get_meta("label","")!="pitch bearing":continue
            for pin in cuff.get_children():
                if pin.get_meta("label","")!="blade pitch":continue
                for face in pin.get_children():
                    if face is MeshInstance3D:
                        blades.append([cuff,pin,face])
        if blades.size()!=4:continue
        var samples:=MultiMesh.new()
        samples.transform_format=MultiMesh.TRANSFORM_3D
        samples.use_custom_data=true
        samples.mesh=blades[0][2].mesh
        samples.instance_count=blades.size()*taps.size()
        var veil:=MultiMeshInstance3D.new()
        veil.name="Shutter"
        veil.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        veil.multimesh=samples
        var film:=ShaderMaterial.new()
        film.shader=preload("res://shaders/propeller_exposure.gdshader")
        veil.material_override=film
        veil.visible=false
        hub.add_child(veil)
        rows.append({"engine":int(a.engine),"blades":blades,"veil":veil,"film":film,
            "pitch":-1.,"sweep":-1.,"part":int(a.part),"radii":[]})

func update(motors:Array,seconds:float,broken:Dictionary)->void:
    for row in rows:
        var motor:Array=motors[row.engine] if row.engine<motors.size() else []
        var sweep:=0.
        if motor.size()>10 and seconds>0. and not broken.has(row.part):
            sweep=minf(.52,absf(float(motor[8]))*TAU/60.*seconds)
        var pitch:=float(motor[9]) if motor.size()>9 else 0.
        var radii:Array=motor[16] if motor.size()>16 else []
        if row.radii==radii and absf(float(row.sweep)-sweep)<.0003 and absf(float(row.pitch)-pitch)<.01:continue
        row.radii=radii
        row.sweep=sweep
        row.pitch=pitch
        var blend:=smoothstep(.03,.233,sweep)
        var veil:MultiMeshInstance3D=row.veil
        veil.visible=blend>.001
        var at:=0
        for item in row.blades:
            var surface:MeshInstance3D=item[2]
            surface.transparency=blend*(1.-1.49/(1.+taps.size()))
            if not veil.visible:continue
            var base:Transform3D=item[0].transform*item[1].transform*surface.transform
            var length:=float(item[1].get_meta("tip_limit",0.))
            for t in taps:
                veil.multimesh.set_instance_transform(at,Transform3D(Basis(Vector3.BACK,sweep*t),Vector3.ZERO)*base)
                veil.multimesh.set_instance_custom_data(at,Color(length,0.,0.,1.))
                at+=1
        row.film.set_shader_parameter("exposure_weight",blend*1.26/(1.+taps.size()))
