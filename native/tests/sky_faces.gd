# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## The light on matt white faces in 26 directions at the place of the aircraft: from
## the engine, which lights the aircraft, and by received_light.gdshaderinc, which
## lights everything on the ground. Both are meant to be the same. Otherwise an
## aircraft on its stand and the building behind it stand in different light.
## Five places at the ground, and at the first of them also higher up.
## The engine blurs its dome over some twenty degrees, which lets the sky into faces
## that look down, and it sees the gaps in the clouds of this one place. The table
## has the plain integral under an even cover. Below the clouds the means have to
## agree within MEAN, each face within FACE and the sun within SUN. In and above them
## the line is only printed: nothing but mountain tops stands there.
##   godot --path native -s res://tests/sky_faces.gd -- QUALITY [--list]
const KINDS:=preload("res://weather_kinds.gd")
const VIEWS:=preload("res://tests/received_light.gd").VIEWS
const SKIES:=[[12.,20813],[17.2,20813],[22.,20722]]
## Parts of the mean light of all faces, sun and sky together.
const MEAN:=.07
const FACE:=.16
## Of the sun alone, on the face turned to it, and a thousandth of all light on top.
## Next to nothing of the sun is left below a thick deck, and the graphics unit reads
## the map in steps of 1/256 between two cells.
const SUN:=.03
const STEP:=.001
var eye:=GEO.new()
## Row 0 and 1 are in the light of the sky, 2 and 3 in that of the sun as well. The
## engine lights 0 and 2.
const PATCH:="""shader_type spatial;
render_mode cull_disabled,shadows_disabled;
#include "res://shaders/received_light.gdshaderinc"
instance uniform vec3 face=vec3(0.,1.,0.);
instance uniform float height_m=0.;
instance uniform int row=0;
void fragment(){
    NORMAL=normalize(mat3(VIEW_MATRIX)*face);
    ALBEDO=vec3(1.);
    ROUGHNESS=1.;
    SPECULAR=0.;
    sun_here=vec3(1.);
    if((row&1)==1){
        RECEIVE(vec2(0.),height_m);
        IRRADIANCE=vec4(sky_light(normalize(face),sky_entry),1.);
    }
}
void light(){
    if(row>1)DIFFUSE_LIGHT+=LIGHT_COLOR*ATTENUATION*sun_here*max(0.,dot(NORMAL,LIGHT))/PI;
}
"""

func run()->void:
    scene.use_taa=false
    scene.use_hdr_2d=true
    scene.size=Vector2i(260,80)
    land.visible=false
    city.visible=false
    port.visible=false
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.size=4.
    camera.keep_aspect=Camera3D.KEEP_HEIGHT
    var code:=Shader.new()
    code.code=PATCH
    var paint:=ShaderMaterial.new()
    paint.shader=code
    var faces:Array[Vector3]=[]
    for x in [-1,0,1]:
        for y in [1,0,-1]:
            for z in [-1,0,1]:
                if x!=0 or y!=0 or z!=0:faces.append(Vector3(x,y,z).normalized())
    var patches:Array[MeshInstance3D]=[]
    for row in 4:
        for i in faces.size():
            var patch:=MeshInstance3D.new()
            var quad:=QuadMesh.new()
            quad.size=Vector2(.5,.95)
            patch.mesh=quad
            patch.material_override=paint
            patch.position=Vector3(.5*(i+.5)-6.5,1.5-row,-5.)
            patch.set_instance_shader_parameter("face",faces[i])
            patch.set_instance_shader_parameter("row",row)
            scene.add_child(patch)
            patches.append(patch)
    camera.position=Vector3.ZERO
    camera.rotation=Vector3.ZERO
    var good:=true
    var begun:=false
    for site:String in VIEWS:
        var at:=[VIEWS[site][0],VIEWS[site][1],0.]
        var ground:=maxf(0.,land.provider.elevation(at[0],at[1]))+2.
        at[2]=ground
        geo.set_origin(at)
        for kind in KINDS.NAMES.size():
            for sky_:Array in SKIES:
                air.setup({"weather":kind,"weatherSeed":20,"runway":0,"hour":sky_[0],"day":sky_[1],"wind_east":0.,"wind_north":0.})
                air.shell.visible=false
                var layer:Dictionary=air.local_column(at[1],at[0])
                var heights:=[ground]
                if site==VIEWS.keys()[0]:heights.append_array([maxf(300.,.5*layer.base),.5*(layer.base+layer.top),layer.top+2000.])
                for height:float in heights:
                    eye.set_origin([at[0],at[1],height])
                    for patch in patches:patch.set_instance_shader_parameter("height_m",height)
                    for i in 30 if begun else 70:
                        if i<2:air.last_reflection=-99.
                        air.sync(geo,0.,eye)
                        air.environment.tonemap_mode=Environment.TONE_MAPPER_LINEAR
                        air.environment.tonemap_exposure=1.
                        air.environment.volumetric_fog_enabled=false
                        air.environment.fog_enabled=false
                        air.environment.ssao_enabled=false
                        air.environment.adjustment_enabled=false
                        air.environment.glow_enabled=false
                        await RenderingServer.frame_post_draw
                    begun=true
                    var passed:=_compare(site,kind,sky_[0],height,height<=maxf(300.,.5*layer.base),faces)
                    good=good and passed
    print("sky on faces ","ok" if good else "FAILED")
    quit(0 if good else 1)

func _compare(site:String,kind:int,hour:float,height:float,judged:bool,faces:Array[Vector3])->bool:
    var image:=scene.get_texture().get_image()
    var mean:=[0.,0.,0.,0.]
    var got:=[[],[],[],[]]
    for row in 4:
        for i in faces.size():
            var tone:=image.get_pixel(5+10*i,10+20*row)
            got[row].append(tone)
            mean[row]+=tone.get_luminance()/faces.size()
    var worst:=0.
    var which:=0
    var lit:=0
    for i in faces.size():
        var change:float=(got[3][i].get_luminance()-got[2][i].get_luminance())/maxf(1e-5,mean[2])
        if absf(change)>absf(worst):
            worst=change
            which=i
        if faces[i].dot(air.sun.basis.z)>faces[lit].dot(air.sun.basis.z):lit=i
    var beam:float=got[2][lit].get_luminance()-got[0][lit].get_luminance()
    var here:float=got[3][lit].get_luminance()-got[1][lit].get_luminance()
    var sun_off:=here/maxf(1e-6,beam)-1.
    var mean_off:float=mean[3]/mean[2]-1.
    var passed:bool=absf(worst)<=FACE and absf(mean_off)<=MEAN and absf(here-beam)<=SUN*beam+STEP*mean[2]
    print("%s %s %04.1f h %5.0f m  mean %.4f, %+.1f%%  largest %+.1f%% facing %s  sun %.4f, %+.1f%%  %s"%[site,KINDS.NAMES[kind],hour,height,
        mean[2],100.*mean_off,100.*worst,faces[which].snappedf(.1),beam,100.*sun_off,"not judged" if not judged else "ok" if passed else "ABOVE LIMIT"])
    # The wall that faces a low sun, as tools/low_sun.py has it.
    var side:=Vector3(air.sun_direction.x,0.,air.sun_direction.z).normalized()
    var wall:=0
    for i in faces.size():
        if absf(faces[i].y)<.01 and faces[i].dot(side)>faces[wall].dot(side):wall=i
    if "--list" in OS.get_cmdline_user_args():
        for row in 2:
            var sky_:Color=got[row][wall]
            var all:Color=got[row+2][wall]
            print("    wall to the sun, %s: sky (%.4f %.4f %.4f), direct over diffuse %.3f %.3f %.3f"%["received" if row else "engine",sky_.r,sky_.g,sky_.b,
                all.r/sky_.r-1.,all.g/sky_.g-1.,all.b/sky_.b-1.])
    return passed or not judged
