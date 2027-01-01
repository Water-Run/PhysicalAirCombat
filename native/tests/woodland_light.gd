# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/woodland_pass.gd"
## Light of one wood, taken apart. From every side and slope of view it stores
## what each way to draw the trees shows: the normals, the leaf tone and the
## height of every visible piece of crown, and the same picture in sunlight
## alone with cast shadows, without them, and as painted on the ground.
##   -s res://tests/woodland_light.gd -- <quality> <label> <site>
## tools/wood_light.py sorts the rows by slope, aspect and cover.
## Results go to build/pictures/woodland/<label>/light/.
const HOURS:=[6.5,8.,10.5,13.,15.5,17.]
var probe:=0
var only_sun:=false
var only_sky:=false
var lamp:=Vector3.UP
var flat_:=Environment.new()

func _probe_code()->void:
    for mat:ShaderMaterial in land.woodland.surfaces:
        if not originals.has(mat) or "probe_h" in mat.shader.code:continue
        var code:String=mat.shader.code
        code=code.replace("uniform int part=0;","uniform int part=0;uniform int probe=0;varying float probe_h;")
        code=code.replace("foliage_coord=v+vec3(j.x,0.,j.y);","foliage_coord=v+vec3(j.x,0.,j.y);probe_h=v.y*height;")
        var tail:="    if(probe==1){ALBEDO=vec3(0.);EMISSION=mat3(INV_VIEW_MATRIX)*NORMAL*.5+.5;}\n"
        tail+="    if(probe==2){ALBEDO=vec3(0.);EMISSION=vec3(dot(leaf*local,vec3(.2126,.7152,.0722))/.16,probe_h/25.,1.);}\n"
        var copy:=Shader.new()
        copy.code=_finish(code,tail)
        mat.shader=copy
    var m:ShaderMaterial=land.ground_material
    if "uniform int probe" in m.shader.code:return
    var code:String=m.shader.code.replace("uniform int part=0;","uniform int part=0;uniform int probe=0;")
    var tail:="    if(probe>0){ALBEDO=vec3(0.);SPECULAR=0.;specular_here=0.;EMISSION=probe==1?world_n*.5+.5:vec3(0.,0.,0.);if(probe==3)EMISSION=vec3(crowned,trees,ecology.a);}\n"
    var copy:=Shader.new()
    copy.code=_finish(code,tail)
    m.shader=copy

func _draw(frames:int)->void:
    for i in frames:
        air.sync(geo,0.)
        air.parameters.breeze=Vector2.ZERO
        air.parameters.extinction=0.
        land.sync(geo,0.,air.parameters)
        port.sync(geo,air.parameters)
        city.sync(geo,air.parameters)
        if only_sky:air.sun.light_energy=0.
        if only_sun:air.sun.light_energy=2.
        # An energy of zero does not silence the light of the sky.
        flat_.ambient_light_source=Environment.AMBIENT_SOURCE_DISABLED if only_sun else Environment.AMBIENT_SOURCE_SKY
        flat_.ambient_light_energy=air.environment.ambient_light_energy
        for mat:ShaderMaterial in land.woodland.surfaces+[land.ground_material]:
            mat.set_shader_parameter("probe",probe)
        await RenderingServer.frame_post_draw

func _grab(frames:int)->Image:
    await _draw(frames)
    var image:=scene.get_texture().get_image()
    image.convert(Image.FORMAT_RGB8)
    return image

## Draw the wood with one mesh alone, at any range. -1 leaves the ground.
func _only(k:int)->void:
    var woods:=land.woodland
    for i in woods.tiers.size():
        var t:=woods.tiers[i]
        # The shadows of the first mesh come from a copy of it.
        var used:bool=i==k or k==0 and i==3
        t.root.visible=used
        t.material.set_shader_parameter("arrive",Vector2(-1.,1.))
        t.material.set_shader_parameter("depart",Vector2(1e6,1.))
        if used:
            for node in t.nodes:
                node.visibility_range_begin=0.
                node.visibility_range_end=0.
    var ground_:ShaderMaterial=land.ground_material
    ground_.set_shader_parameter("wood_paint",0. if k<0 else 1e5)
    ground_.set_shader_parameter("wood_range",Vector2(0.,1.) if k<0 else Vector2(1e5,2e5))

func _shading(real:bool)->void:
    air.sun.shadow_enabled=real
    for mat:ShaderMaterial in land.woodland.surfaces:
        for key in ["shade","cast"]:mat.set_shader_parameter(key,Vector2(1e5,2e5) if real else Vector2(-2.,-1.))

func run()->void:
    if not await _prepare():return
    var cli:=OS.get_cmdline_user_args()
    var site:String=cli[2]
    folder+="light/"
    DirAccess.make_dir_recursive_absolute(folder)
    var home:=GEO.new()
    home.set_origin([SITES[site][0],SITES[site][1],0.])
    flat_=air.environment.duplicate()
    flat_.tonemap_mode=Environment.TONE_MAPPER_LINEAR
    flat_.tonemap_exposure=1.
    flat_.glow_enabled=false
    flat_.ssao_enabled=false
    flat_.volumetric_fog_enabled=false
    camera.environment=flat_
    camera.fov=rad_to_deg(2.*atan(tan(deg_to_rad(32.))*.5))
    city.visible=false
    port.visible=false
    air.shell.visible=false
    var rows:=FileAccess.open(folder+site+".jsonl",FileAccess.WRITE)
    var shot:=0
    for spot in WOODS.get(site,[[900.,0.]]):
        var aim:=home.geo(GEO.bearing(SITES[site][2])*spot[0]+GEO.bearing(SITES[site][2]+90.)*spot[1],false)
        aim[2]=maxf(0.,land.provider.elevation(aim[0],aim[1]))+8.
        var base_:=GEO.new()
        base_.set_origin(aim)
        for dive in [18.,35.,65.]:
            for turn in 6:
                var ahead:=GEO.bearing(turn*60.)
                var along:=(ahead*cos(deg_to_rad(dive))+Vector3.DOWN*sin(deg_to_rad(dive))).normalized()
                geo.set_origin(base_.geo(along*-480.,false))
                # Ground that hides the view of this side gives no row.
                if geo.alt<land.provider.elevation(geo.lat,geo.lon)+30.:continue
                camera.position=Vector3.ZERO
                camera.look_at(geo.local(aim,false),Vector3.UP)
                scene.size=Vector2i(1200,750)
                only_sun=false
                only_sky=false
                _only(0)
                await _settle(30)
                _instrument()
                _probe_code()
                await _settle(4)
                var name_:="%s-%02d"%[site,shot]
                var suns:=[]
                _only(-1)
                for p in [1,3]:
                    probe=p
                    (await _grab(3)).save_png(folder+name_+"-ground%d.png"%p)
                for k in 3:
                    _only(k)
                    _shading(false)
                    for p in [1,2]:
                        probe=p
                        (await _grab(3)).save_png(folder+name_+"-mesh%d-probe%d.png"%[k,p])
                probe=0
                for h in HOURS.size():
                    air.hour=HOURS[h]
                    only_sun=true
                    only_sky=false
                    _only(0)
                    _shading(true)
                    (await _grab(6)).save_png(folder+name_+"-sun%d-cast.png"%h)
                    for k in [0,1,2,-1]:
                        _only(k)
                        _shading(false)
                        (await _grab(3)).save_png(folder+name_+"-sun%d-%s.png"%[h,"paint" if k<0 else "mesh%d"%k])
                    suns.append([air.sun_direction.x,air.sun_direction.y,air.sun_direction.z])
                only_sun=false
                only_sky=true
                for k in [0,1,2,-1]:
                    _only(k)
                    (await _grab(40 if k==0 else 3)).save_png(folder+name_+"-sky-%s.png"%["paint" if k<0 else "mesh%d"%k])
                var b:=camera.global_basis
                rows.store_line(JSON.stringify({"name":name_,"spot":spot[0],"dive":dive,"turn":turn*60.,"suns":suns,
                    "basis":[b.x.x,b.x.y,b.x.z,b.y.x,b.y.y,b.y.z,b.z.x,b.z.y,b.z.z],"fov":camera.fov}))
                rows.flush()
                shot+=1
    print(label," ",site," ",shot," views")
    quit()
