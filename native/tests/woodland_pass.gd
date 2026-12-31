# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Tree handover along a fixed low pass, flown out and back over one wood.
##   -s res://tests/woodland_pass.gd -- <quality> <label> [site] [lag metres]
##   -s res://tests/woodland_pass.gd -- <quality> <label> <site> 75 --cost
## Every station is drawn twice from the identical pose. In the second
## picture only the LOD centre trails by the given distance, so parallax,
## wind, shadows and exposure cancel and the remaining difference is what
## the pilot sees appear during that stretch. A third pass paints crowns by
## true range. Results go to build/pictures/woodland/<label>/.
const SITES:={
    "guling":[26.11105,119.40504,23.,95.],
    "foothill":[26.0622,119.3852,77.,80.],
    "daiyun":[25.6500,118.2000,40.,110.],
    "meihua":[25.3000,116.8500,130.,110.],
    "alishan":[23.5100,120.8000,60.,120.],
}
const STATIONS:=13
const STRIDE:=130.
var folder:String
var label:String
var shift:=Vector3.ZERO
var painted:=false
var plain:=Environment.new()
var originals:Dictionary={}
var report:FileAccess

static func _finish(code:String,tail:String)->String:
    var end:=code.rstrip(" \n\t")
    return end.substr(0,end.length()-1)+tail+"}\n"

func _instrument()->void:
    for mat:ShaderMaterial in land.woodland.surfaces:
        if originals.has(mat):continue
        var code:String=mat.shader.code
        var shared:="res://shaders/woodland.gdshaderinc"
        code=code.replace('#include "'+shared+'"',FileAccess.get_file_as_string(shared) if FileAccess.file_exists(shared) else "")
        var copy:=Shader.new()
        # Uniforms must follow render_mode, so put them after its semicolon.
        var at:=code.find(";",code.find("render_mode"))+1
        code=code.substr(0,at)+"\nuniform vec3 lod_shift=vec3(0.);uniform bool paint=false;\n"+code.substr(at)
        code=code.replace("MAIN_CAM_INV_VIEW_MATRIX[3].xyz","(MAIN_CAM_INV_VIEW_MATRIX[3].xyz+lod_shift)")
        # Sixteen ranges of 125 m, stored as an sRGB code that survives
        # the linear buffer. Green marks every visible piece of a tree.
        copy.code=_finish(code,"    if(paint){ALBEDO=vec3(0.);float k=(1.+floor(min(length(VERTEX)/125.,14.)))/16.;EMISSION=vec3(pow((k+.055)/1.055,2.4),1.,0.);ROUGHNESS=1.;}\n")
        mat.shader=copy
        originals[mat]=true
    var m:ShaderMaterial=land.ground_material
    if not originals.has(m):
        var code:String=m.shader.code
        var at:=code.find(";",code.find("render_mode"))+1
        var copy:=Shader.new()
        copy.code=_finish(code.substr(0,at)+"\nuniform bool paint=false;\n"+code.substr(at),"    if(paint){ALBEDO=vec3(0.);EMISSION=vec3(0.);SPECULAR=0.;}\n")
        m.shader=copy
        originals[m]=true

func _settle(frames:int)->void:
    for i in frames:
        air.sync(geo,0.)
        air.parameters.breeze=Vector2.ZERO
        land.sync(geo,0.,air.parameters)
        port.sync(geo,air.parameters)
        city.sync(geo,air.parameters)
        for mat:ShaderMaterial in land.woodland.surfaces:
            mat.set_shader_parameter("lod_shift",shift)
            mat.set_shader_parameter("paint",painted)
        land.ground_material.set_shader_parameter("paint",painted)
        await RenderingServer.frame_post_draw

func _frame(offset:Vector3,mask:bool)->Image:
    shift=offset
    painted=mask
    camera.environment=plain if mask else null
    city.visible=not mask
    port.visible=not mask
    await _settle(3)
    var image:=scene.get_texture().get_image()
    image.convert(Image.FORMAT_RGB8)
    return image

static func _compare(a:Image,b:Image)->Dictionary:
    # "changed" counts 12 px tiles whose pixels differ by more than 6/255 on
    # average, which includes an edge that moves by one pixel. "net" compares
    # tile averages, so only tone or cover that appears is counted there.
    var x:=a.get_data()
    var y:=b.get_data()
    var w:=a.get_width()
    var h:=a.get_height()
    var hit:=0
    var net:=0
    var worst:=0.
    var total:=0.
    var tiles:=0
    for ty in h/12:
        for tx in w/12:
            var acc:=0.
            var bias:=0.
            for j in range(0,12,2):
                var row:=((ty*12+j)*w+tx*12)*3
                for i in range(0,36,6):
                    var e:=.3*(x[row+i]-y[row+i])+.59*(x[row+i+1]-y[row+i+1])+.11*(x[row+i+2]-y[row+i+2])
                    acc+=absf(e)
                    bias+=e
            acc/=36.
            if absf(bias)/36.>6.:net+=1
            total+=acc
            worst=maxf(worst,acc)
            if acc>6.:hit+=1
            tiles+=1
    return {"changed":float(hit)/tiles,"net":float(net)/tiles,"mean":total/tiles,"worst":worst}

static func _bands(img:Image)->PackedInt32Array:
    var out:=PackedInt32Array()
    out.resize(16)
    var raw:=img.get_data()
    for i in range(0,raw.size(),3):
        if raw[i+1]>128:out[clampi(roundi(raw[i]/255.*16.)-1,0,15)]+=1
    return out

static func _flips(a:Image,b:Image)->float:
    # Share of the screen where a tree stands in one picture and not in
    # the other. This is the literal amount of vegetation popping in.
    var x:=a.get_data()
    var y:=b.get_data()
    var n:=0
    for i in range(1,x.size(),3):
        if (x[i]>128)!=(y[i]>128):n+=1
    return n*3./x.size()

func _cost(home:GEO,course:float,height:float,site:String)->void:
    # Continuous flight at 150 m/s with the ordinary shaders. GPU time is
    # that of the scene viewport alone, so window and driver waits stay out.
    scene.size=Vector2i(1920,1080)
    scene.use_taa=true
    var rid:=scene.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(rid,true)
    var gpu:=PackedFloat64Array()
    var script_:=PackedFloat64Array()
    var level:=0.
    for i in range(-90,360):
        var at:=home.geo(GEO.bearing(course)*maxf(0.,i*2.5),false)
        var wanted:=maxf(0.,land.provider.elevation(at[0],at[1]))+height
        level=wanted if i==-90 else lerpf(level,wanted,.04)
        at[2]=level
        geo.anchor_cell(at)
        var watch:=GEO.new()
        watch.set_origin(at)
        camera.position=geo.local(at,false)
        camera.rotation_degrees=Vector3(-9.,-course,0.)
        air.sync(geo,i/60.,watch)
        var t0:=Time.get_ticks_usec()
        land.sync(geo,i/60.,air.parameters)
        var spent:=(Time.get_ticks_usec()-t0)*.001
        port.sync(geo,air.parameters)
        city.sync(geo,air.parameters)
        await RenderingServer.frame_post_draw
        if i<0:continue
        gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
        script_.append(spent)
    gpu.sort()
    script_.sort()
    print("%s %s cost  gpu ms p50 %.2f p95 %.2f max %.2f  terrain script ms p50 %.3f p95 %.3f max %.3f  primitives %d draws %d"%[
        label,site,gpu[180],gpu[342],gpu[359],script_[180],script_[342],script_[359],
        RenderingServer.viewport_get_render_info(rid,RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
        RenderingServer.viewport_get_render_info(rid,RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)])

func run()->void:
    var cli:=OS.get_cmdline_user_args()
    label=cli[1] if cli.size()>1 else "pass"
    var site:String=cli[2] if cli.size()>2 else "guling"
    var lag:=float(cli[3]) if cli.size()>3 else 75.
    if not label.is_valid_filename() or not SITES.has(site):quit(2);return
    folder=base+"woodland/"+label+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    report=FileAccess.open(folder+site+".jsonl",FileAccess.WRITE)
    scene.size=Vector2i(1280,720)
    scene.use_taa=false
    plain.background_mode=Environment.BG_COLOR
    plain.background_color=Color.BLACK
    plain.ambient_light_source=Environment.AMBIENT_SOURCE_DISABLED
    plain.reflected_light_source=Environment.REFLECTION_SOURCE_DISABLED
    var row:Array=SITES[site]
    var start:=[row[0],row[1],0.]
    geo.set_origin(start)
    var ready:=land.prepare_position(start)
    for _k in 900:
        if ready!=0:break
        await process_frame
        ready=land.prepare_position(start)
    if ready<=0:push_error("woodland pages");quit(3);return
    air.setup({"weather":0,"weatherSeed":20,"day":20706,"hour":14.6,"wind_east":0.,"wind_north":0.})
    camera.fov=54.
    var home:=GEO.new()
    home.set_origin(start)
    if cli.has("--cost"):
        await _cost(home,row[2],row[3],site)
        quit()
        return
    if "slack" in land.woodland:land.woodland.slack=lag+20.
    var sums:={"changed":0.,"net":0.,"flipped":0.,"mean":0.,"worst":0.}
    var peaks:=sums.duplicate()
    for leg in 2:
        var course:float=row[2]+180.*leg
        var forward:=GEO.bearing(course)
        for n in STATIONS:
            var along:=(n if leg==0 else STATIONS-1-n)*STRIDE
            var at:=home.geo(GEO.bearing(row[2])*along,false)
            at[2]=maxf(0.,land.provider.elevation(at[0],at[1]))+float(row[3])
            geo.set_origin(at)
            camera.position=Vector3.ZERO
            camera.rotation_degrees=Vector3(-9.,-course,0.)
            await _settle(2)
            _instrument()
            var here:=await _frame(Vector3.ZERO,false)
            var before:=await _frame(-forward*lag,false)
            var cover:=await _frame(Vector3.ZERO,true)
            var trailing:=await _frame(-forward*lag,true)
            var seen:=_bands(cover)
            var earlier:=_bands(trailing)
            var d:=_compare(here,before)
            d.flipped=_flips(cover,trailing)
            for key in sums:
                sums[key]+=float(d[key])
                peaks[key]=maxf(peaks[key],d[key])
            report.store_line(JSON.stringify({"site":site,"leg":leg,"along_m":along,"agl_m":row[3],"lag_m":lag,
                "changed":d.changed,"net":d.net,"flipped":d.flipped,"mean":d.mean,"worst":d.worst,"crown_px":seen,"crown_px_lagged":earlier}))
            if n in [2,6]:
                here.save_png(folder+"%s-%d-%02d.png"%[site,leg,n])
                before.save_png(folder+"%s-%d-%02d-lagged.png"%[site,leg,n])
    var count:=STATIONS*2.
    var text:=label+" "+site+" lag "+str(lag)+" m"
    for key in ["changed","net","flipped"]:text+="  %s %.2f%% (peak %.2f%%)"%[key,sums[key]/count*100.,peaks[key]*100.]
    print(text,"  mean luma %.2f  worst tile %.0f"%[sums.mean/count,peaks.worst])
    report.close()
    # Release instrumented materials before the loader threads close.
    quit()
