# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Tree handover along a fixed low pass, flown out and back over one wood.
##   -s res://tests/woodland_pass.gd -- <quality> <label> [site] [lag metres]
##   -s res://tests/woodland_pass.gd -- <quality> <label> <site> 75 --cost [--tall]
##   -s res://tests/woodland_pass.gd -- <quality> <label> <site> 75 --flight
##   -s res://tests/woodland_pass.gd -- <quality> <label> <site> 75 --parts
##   -s res://tests/woodland_pass.gd -- <quality> <label> <site> 75 --heights
## "--heights" is the check for things that appear within sight: 300, 1500 and
## 5000 m above the ground, straight on and in a turn, with the angle that one
## pixel has on a 3200 x 2000 screen at 64 degrees. It fails above the limits
## in HEIGHT_LIMITS.
##   -s res://tests/woodland_pass.gd -- <quality> <label> <site> 75 --descent
## "--descent" flies one unbroken dive from 5000 to 60 m at 200 m/s towards a
## fixed spot of the wood. At every stop it compares the picture with the one
## whose LOD centre is a frame behind, with the one after the loaders have come
## to rest, and the mean colour of the same ground with that of the last stop.
## "--also=7,10@3,22@0@20722" looks at every stop again at that hour, weather
## and day. The last is a clear night with a full moon.
## "--fault=tier" and "--fault=trail" prove that this check can fail: the middle
## mesh is missing until the camera stops, or every range follows 33 m behind.
## "--tones" compares the light of the meshes with that of the painted canopy
## from every side of the sun. Sites in WOODS have spots in closed wood.
## "--hour=9" sets the local time of any of these, "--shadow=6700" the range of
## the shadows of the sun in metres, "--weather=2" the kind of weather.
## "--parts" lets one mechanism trail at a time to tell the causes apart. With
## "--single" it uses the 300 m view and the one-frame step of "--heights".
## "--flight" is what a player sees: ordinary shaders, TAA, 150 m/s at 60
## frames a second. It counts pixels that leave both neighbours in time in
## the same direction, and keeps a run of consecutive frames.
## Every station is drawn twice from the identical pose. In the second
## picture only the LOD centre trails by the given distance, so parallax,
## wind, shadows and exposure cancel and the remaining difference is what
## the pilot sees appear during that stretch. A third pass paints crowns by
## true range. Results go to build/pictures/woodland/<label>/.
## Spots in closed wood for "--tones", metres ahead and to the right.
const WOODS:={
    "foothill":[[1500.,-700.],[2300.,200.]],
    "guling":[[900.,0.],[2300.,-600.]],
    "daiyun":[[900.,0.],[2300.,600.]],
}
const SITES:={
    "guling":[26.11105,119.40504,23.,95.],
    "gushan":[26.0100,119.3970,350.,1479.],
    "foothill":[26.0622,119.3852,77.,80.],
    "daiyun":[25.6500,118.2000,40.,110.],
    "meihua":[25.3000,116.8500,130.,110.],
    "alishan":[23.5100,120.8000,60.,120.],
    # Low ground, chosen from the land cover along every landing course so
    # that trees fill a fair share of the view. Fuzhou 21 and Nanchang 21
    # cross woods on the landward side, as does Kinmen 24. A city park and
    # fields between belts of trees follow.
    "zsfz":[25.9807,119.6893,207.,100.],
    "zscn":[28.9146,115.9269,203.2,100.],
    "rcbs":[24.4515,118.4098,243.,100.],
    "citypark":[26.0880,119.2830,20.,90.],
    "farmland":[23.4713,116.1447,60.,90.],
}
const KINDS:=preload("res://weather_kinds.gd")
const STATIONS:=13
const STRIDE:=130.
var folder:String
var label:String
var shift:=Vector3.ZERO
var painted:=false
var part:=0
var grounded:=[] # take the light at this place, not at the camera
var clear:=false
var hour:=14.6
var fault:=""
var skies:=[] # hour, weather and day
var reach:=0.
var weather:=0
var plain:=Environment.new()
var originals:Dictionary={}
var report:FileAccess

static func _finish(code:String,tail:String)->String:
    # The end of fragment(). A light() of its own may follow it.
    var last:=code.find("\nvoid light(")
    var end:=(code if last<0 else code.substr(0,last)).rstrip(" \n\t")
    return end.substr(0,end.length()-1)+tail+"}\n"+("" if last<0 else code.substr(last))

static func _behind(code:String)->String:
    # Range terms in the pixel stage must follow the same observer as the
    # meshes. Otherwise a shadow is taken away without the tone that
    # replaces it. Haze belongs to the real distance and stays.
    code=code.replace("float d=length(VERTEX);","float d=length(VERTEX-(VIEW_MATRIX*vec4(lod_shift,0.)).xyz);")
    return code.replace("exp(-d*extinction","exp(-length(VERTEX)*extinction")

## The separate causes of a change with range. --parts moves one at a time.
const PARTS:=["all","mesh exchange","shadow and its tone","leaf detail","far sinking","ground detail","ground rise","nothing"]

static func _separate(code:String)->String:
    var pick:="(part==0||part==%d?lagged:still)"
    code=code.replace("smoothstep(wood_range.x,wood_range.y,d)","smoothstep(wood_range.x,wood_range.y,%s)"%(pick%4))
    code=code.replace("crown_gone(wood_share(ecology),d,","crown_gone(wood_share(ecology),%s,"%(pick%4))
    for row in [["sink","dist",4],["cast","dist",2],["cast","d",2],["shade","d",2],["wood_shade","d",2]]:
        code=code.replace("clamp((%s-%s.x)"%[row[1],row[0]],"clamp((%s-%s.x)"%[pick%row[2],row[0]])
    var here:="length(origin-(MAIN_CAM_INV_VIEW_MATRIX[3].xyz+lod_shift))*range_spread(rng);"
    code=code.replace("float dist="+here,"float lagged="+here+"float still="+here.replace("+lod_shift","")+"float dist="+pick%1+";")
    here="length(VERTEX-(VIEW_MATRIX*vec4(lod_shift,0.)).xyz);"
    return code.replace("float d="+here,"float lagged="+here+"float still=length(VERTEX);float d="+pick%(5 if "wood_range" in code else 3)+";")

func _instrument()->void:
    for mat:ShaderMaterial in land.woodland.surfaces:
        if originals.has(mat):continue
        var code:String=mat.shader.code
        var shared:="res://shaders/woodland.gdshaderinc"
        code=code.replace('#include "'+shared+'"',FileAccess.get_file_as_string(shared) if FileAccess.file_exists(shared) else "")
        var copy:=Shader.new()
        # Uniforms must follow render_mode, so put them after its semicolon.
        var at:=code.find(";",code.find("render_mode"))+1
        code=code.substr(0,at)+"\nuniform vec3 lod_shift=vec3(0.);uniform bool paint=false;uniform int part=0;\n"+code.substr(at)
        code=code.replace("MAIN_CAM_INV_VIEW_MATRIX[3].xyz","(MAIN_CAM_INV_VIEW_MATRIX[3].xyz+lod_shift)")
        code=_separate(_behind(code))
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
        code=code.replace("float wood_range_m=length(vec3(p.x,source-origin_height,p.y));","float wood_range_m=length(vec3(p.x,source-origin_height,p.y)-(part==0||part==6?lod_shift:vec3(0.)));")
        copy.code=_finish(_separate(_behind(code.substr(0,at)+"\nuniform vec3 lod_shift=vec3(0.);uniform bool paint=false;uniform int part=0;\n"+code.substr(at))),"    if(paint){ALBEDO=vec3(0.);EMISSION=vec3(0.);SPECULAR=0.;specular_here=0.;}\n")
        m.shader=copy
        originals[m]=true

# The light and the haze belong to where the eye is, as in the game. The origin
# of the scene alone is off by up to 256 m.
var eye:=GEO.new()

func _settle(frames:int)->void:
    for i in frames:
        eye.set_origin(geo.geo(camera.position,false) if grounded.is_empty() else grounded)
        air.sync(geo,0.,eye)
        air.parameters.breeze=Vector2.ZERO
        # The fog volume keeps four fifths of itself from frame to frame.
        air.environment.volumetric_fog_enabled=not clear and air.fidelity>=2
        if clear:air.parameters.extinction=0.
        land.sync(geo,0.,air.parameters)
        port.sync(geo,air.parameters)
        city.sync(geo,air.parameters)
        for mat:ShaderMaterial in land.woodland.surfaces:
            mat.set_shader_parameter("lod_shift",shift)
            mat.set_shader_parameter("paint",painted)
            mat.set_shader_parameter("part",part)
        land.ground_material.set_shader_parameter("paint",painted)
        land.ground_material.set_shader_parameter("lod_shift",shift)
        land.ground_material.set_shader_parameter("part",part)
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

static func _coloured(a:Image,b:Image)->float:
    # Share of pixels whose strongest channel moves by more than 24/255.
    var x:=a.get_data()
    var y:=b.get_data()
    var n:=0
    for i in range(0,x.size(),6):
        if absi(x[i]-y[i])>24 or absi(x[i+1]-y[i+1])>24 or absi(x[i+2]-y[i+2])>24:n+=1
    return n*6./x.size()

static func _flips(a:Image,b:Image)->float:
    # Share of the screen where a tree stands in one picture and not in
    # the other. This is the literal amount of vegetation popping in.
    var x:=a.get_data()
    var y:=b.get_data()
    var n:=0
    for i in range(1,x.size(),3):
        if (x[i]>128)!=(y[i]>128):n+=1
    return n*3./x.size()

func _parts(home:GEO,course:float,height:float,site:String,lag:float,single:bool)->void:
    if "slack" in land.woodland:land.woodland.slack=lag+20.
    if single:
        height=300.
        lag=200./60.
        scene.size=Vector2i(1600,1000)
        camera.fov=rad_to_deg(2.*atan(tan(deg_to_rad(32.))*.5))
    var forward:=GEO.bearing(course)
    var totals:=PackedFloat64Array()
    var tone:=PackedFloat64Array()
    totals.resize(PARTS.size())
    tone.resize(PARTS.size())
    for n in STATIONS:
        var at:=home.geo(forward*n*STRIDE,false)
        at[2]=maxf(0.,land.provider.elevation(at[0],at[1]))+height
        geo.set_origin(at)
        camera.position=Vector3.ZERO
        camera.rotation_degrees=Vector3(-4. if single else -9.,-course,0.)
        await _settle(2)
        _instrument()
        await _settle(90 if n==0 else 12)
        part=0
        var here:=await _frame(Vector3.ZERO,false)
        for k in PARTS.size():
            part=k
            var behind:=await _frame(-forward*lag,false)
            totals[k]+=_coloured(here,behind)/STATIONS
            tone[k]+=_compare(here,behind).net/STATIONS
        part=0
    for k in PARTS.size():
        print("%s %s part %-20s coloured %.4f%%  net %.3f%%"%[label,site,PARTS[k],100.*totals[k],100.*tone[k]])

## Largest accepted share of the picture, in per cent, that changes by more than
## 24 of 255 in one frame at 200 m/s, and mean change of 12 px tiles in 75 m.
const HEIGHT_LIMITS:=Vector2(.05,1.)

func _heights(home:GEO,course:float,site:String,lag:float)->bool:
    if "slack" in land.woodland:land.woodland.slack=lag+20.
    scene.size=Vector2i(1600,1000)
    camera.fov=rad_to_deg(2.*atan(tan(deg_to_rad(32.))*.5))
    var good:=true
    for view in [[300.,-4.],[1500.,-14.],[5000.,-38.]]:
        for turn in [0.,20.]:
            var sums:=PackedFloat64Array([0.,0.,0.,0.])
            var peak:=0.
            for n in 5:
                var heading:float=course+turn*n
                var at:=home.geo(GEO.bearing(course+turn*n*.5)*n*420.,false)
                at[2]=maxf(0.,land.provider.elevation(at[0],at[1]))+float(view[0])
                geo.set_origin(at)
                camera.position=Vector3.ZERO
                camera.rotation_degrees=Vector3(view[1],-heading,0.)
                await _settle(2)
                _instrument()
                await _settle(90 if n==0 else 12)
                var forward:=GEO.bearing(heading)
                var here:=await _frame(Vector3.ZERO,false)
                var next:=await _frame(-forward*200./60.,false)
                var behind:=await _frame(-forward*lag,false)
                var d:=_compare(here,behind)
                var one:=_coloured(here,next)
                sums[0]+=one*20.
                sums[1]+=_coloured(here,behind)*20.
                sums[2]+=d.net*20.
                sums[3]+=d.mean/5.
                peak=maxf(peak,one*100.)
                if n==1:
                    here.save_png(folder+"%s-%d-%d.png"%[site,view[0],turn])
                    behind.save_png(folder+"%s-%d-%d-lagged.png"%[site,view[0],turn])
            var passed:bool=peak<=HEIGHT_LIMITS.x and sums[3]<=HEIGHT_LIMITS.y
            good=good and passed
            print("%s %s %4.0f m turn %2.0f  one frame %.4f%% (peak %.4f%%)  in %.0f m: pixels %.2f%%  tone %.2f%%  mean %.2f/255  %s"%[
                label,site,view[0],turn,sums[0],peak,lag,sums[1],sums[2],sums[3],"ok" if passed else "ABOVE LIMIT"])
    return good

## Mean colour of the ground within 150 m of the target, as far as it is in sight.
## The samples are fixed to the ground. A box of whole pixels is 48 by 24 from
## 5,000 m, and rounding its edges takes in more or less of a bright road.
func _patch(image:Image,target:Vector3)->Vector3:
    return _patches(image,target,camera.global_transform)[0]

## The same, and the mean of the part that will be in sight from the next stop too.
## Below 185 m the near edge of that ground leaves the picture, a road with it.
func _patches(image:Image,target:Vector3,next:Transform3D)->PackedVector3Array:
    const SIDE:=150
    var size_:=image.get_size()
    var scale_:=size_.y*.5/tan(deg_to_rad(camera.fov*.5))
    var right:=camera.global_basis.x*2.
    var ahead:=Vector3.UP.cross(camera.global_basis.x).normalized()*2.
    var here:=camera.global_transform.affine_inverse()
    var there:=next.affine_inverse()
    var wide:=size_.x*.5/scale_
    var tall:=size_.y*.5/scale_
    var raw:=image.get_data()
    var sums:=PackedVector3Array([Vector3.ZERO,Vector3.ZERO])
    var counts:=PackedInt32Array([0,0])
    for m in SIDE:
        for n in SIDE:
            var spot:=target+right*(n-SIDE*.5+.5)+ahead*(m-SIDE*.5+.5)
            var at:=here*spot
            if at.z>-1.:continue
            var x:=size_.x*.5-.5-scale_*at.x/at.z
            var y:=size_.y*.5-.5+scale_*at.y/at.z
            if x<0. or y<0. or x>=size_.x-1. or y>=size_.y-1.:continue
            var k:=(int(y)*size_.x+int(x))*3
            var below:=k+size_.x*3
            var u:=x-int(x)
            var v:=y-int(y)
            var tone:=Vector3(raw[k],raw[k+1],raw[k+2]).lerp(Vector3(raw[k+3],raw[k+4],raw[k+5]),u).lerp(
                Vector3(raw[below],raw[below+1],raw[below+2]).lerp(Vector3(raw[below+3],raw[below+4],raw[below+5]),u),v)
            sums[0]+=tone
            counts[0]+=1
            at=there*spot
            if at.z>-1. or absf(at.x)>-at.z*wide or absf(at.y)>-at.z*tall:continue
            sums[1]+=tone
            counts[1]+=1
    return PackedVector3Array([sums[0]/maxi(1,counts[0]),sums[1]/maxi(1,counts[1])])

## Per cent of pixels in one frame, per cent that arrives late, and change of
## the mean colour between stops that are 12 per cent of the height apart.
const DESCENT_LIMITS:=Vector3(.05,.05,4.)

func _descent(home:GEO,course:float,site:String)->bool:
    if "slack" in land.woodland:land.woodland.slack=20.
    scene.size=Vector2i(1600,1000)
    camera.fov=rad_to_deg(2.*atan(tan(deg_to_rad(32.))*.5))
    const DIVE:=30.
    var ahead:=GEO.bearing(course)
    var aim:=home.geo(ahead*900.,false)
    aim[2]=maxf(0.,land.provider.elevation(aim[0],aim[1]))
    var along:=(ahead*cos(deg_to_rad(DIVE))+Vector3.DOWN*sin(deg_to_rad(DIVE))).normalized()
    var stops:=PackedFloat64Array()
    var h:=5000.
    while h>60.:
        stops.append(h)
        h*=.88
    stops.append(60.)
    var good:=true
    var past:=[]
    var below:=[]
    var worst:=[]
    for sky_ in skies:
        past.append(Vector3.ZERO)
        below.append(Vector3.ZERO)
        worst.append(Vector3.ZERO)
    var base_:=GEO.new()
    base_.set_origin(aim)
    var where:=func(height:float)->Array:
        # The slope may cross a ridge. Stay 40 m above it.
        var at:Array=base_.geo(along*(-height/sin(deg_to_rad(DIVE))),false)
        at[2]=maxf(float(aim[2])+height,land.provider.elevation(at[0],at[1])+40.)
        return at
    var place:=func(height:float)->void:
        var at:Array=where.call(height)
        geo.anchor_cell(at)
        camera.position=geo.local(at,false)
        camera.look_at(geo.local(aim,false),Vector3.UP)
    var height_now:=stops[0]
    place.call(height_now)
    # Clouds and rain in front of the wood would only hide what it does. Their
    # shade on it stays.
    air.shell.visible=false
    await _settle(2)
    _instrument()
    await _settle(120)
    if reach>0.:air.sun.directional_shadow_max_distance=reach
    var middle:Node3D=land.woodland.tiers[1].root
    for n in stops.size():
        middle.visible=fault!="tier"
        if fault=="trail":shift=-along*33.
        while height_now>stops[n]:
            height_now=maxf(stops[n],height_now-200./60.*sin(deg_to_rad(DIVE)))
            place.call(height_now)
            await _settle(1)
        # The picture has to be the one of this pose, not the one before it.
        var arrived:=scene.get_texture().get_image()
        arrived.convert(Image.FORMAT_RGB8)
        middle.visible=true
        shift=Vector3.ZERO
        await _settle(40)
        var target:=geo.local(aim,false)
        var next_eye:=Transform3D(Basis.IDENTITY,geo.local(where.call(stops[mini(n+1,stops.size()-1)]),false)).looking_at(target,Vector3.UP)
        # The same stop under every sky asked for. What arrives late depends on
        # the flight alone and is taken once, under the first of them.
        for m in skies.size():
            var tag:=""
            if skies.size()>1:
                air.setup(_sky(skies[m]))
                air.shell.visible=false
                air.last_reflection=-99.
                await _settle(90 if n==0 else 30)
                tag=" %04.1f h %s"%[skies[m].x,KINDS.NAMES[int(skies[m].y)]]
            var here:=await _frame(Vector3.ZERO,false)
            var next:=await _frame(-along*200./60.,false)
            shift=Vector3.ZERO
            var late:=100.*_coloured(here,arrived) if m==0 else 0.
            var one:=100.*_coloured(here,next)
            # Haze thins on the way down. Take it away to compare the wood itself.
            clear=true
            var tones:=_patches(await _frame(Vector3.ZERO,false),target,next_eye)
            var tone:=tones[0]
            # The light of sun and sky is that at the height of the eye, for the
            # ground below as well. It changes in a cloud and under a low sun.
            # Take the step again in the light at the ground, to tell what the
            # wood adds. The limit holds for both together.
            grounded=aim
            air.last_reflection=-99.
            await _settle(24)
            var alone:=_patches(await _frame(Vector3.ZERO,false),target,next_eye)
            grounded=[]
            air.last_reflection=-99.
            await _settle(24)
            clear=false
            var causes:=""
            if one>DESCENT_LIMITS.x:
                for k in range(1,PARTS.size()):
                    part=k
                    causes+="  %s %.3f"%[PARTS[k],100.*_coloured(here,await _frame(-along*200./60.,false))]
                part=0
            shift=Vector3.ZERO
            var jump:float=0. if n==0 else (tone-past[m]).length()
            var own:float=0. if n==0 else (alone[0]-below[m]).length()
            past[m]=tones[1]
            below[m]=alone[1]
            worst[m]=worst[m].max(Vector3(one,late,jump))
            var passed:bool=one<=DESCENT_LIMITS.x and late<=DESCENT_LIMITS.y and jump<=DESCENT_LIMITS.z
            good=good and passed
            var name_:=folder+"%s-descent-%02d%s"%[site,n,"" if m==0 else "-%d"%m]
            here.save_png(name_+".png")
            next.save_png(name_+"-lagged.png")
            if m==0 and not passed:
                arrived.save_png(name_+"-arrived.png")
            print("%s %s%s descent %4.0f m  one frame %.4f%%  late %.4f%%  colour (%.0f %.0f %.0f) step %.1f, in the light at the ground %.1f  %s"%[
                label,site,tag,stops[n],one,late,tone.x,tone.y,tone.z,jump,own,("ok" if passed else "ABOVE LIMIT")+causes])
        if skies.size()>1:
            air.setup(_sky(skies[0]))
            air.shell.visible=false
            air.last_reflection=-99.
            await _settle(30)
    for m in skies.size():
        print("%s %s %04.1f h %s descent worst: one frame %.4f%%  late %.4f%%  colour step %.1f"%[label,site,skies[m].x,KINDS.NAMES[int(skies[m].y)],worst[m].x,worst[m].y,worst[m].z])
    if fault!="":
        print("%s %s fault %s %s"%[label,site,fault,"reported" if worst[0].y>DESCENT_LIMITS.y else "MISSED"])
        return worst[0].y>DESCENT_LIMITS.y
    return good

static func _luminance(code:Vector3)->float:
    var c:=Color(code.x/255.,code.y/255.,code.z/255.).srgb_to_linear()
    return .2126*c.r+.7152*c.g+.0722*c.b

## Largest accepted RMS of ln(mesh/painted) over all directions of view and
## sun, for single painted crowns and for the average of a stand.
const TONE_LIMIT:=.2

## The same wood as meshes alone and as painted ground alone, 2.4 km away, from
## six sides and three slopes of view at four times of day. A crown seen with
## the sun behind it is dark, so one matching pair of pictures proves little.
func _tones(home:GEO,course:float,site:String)->bool:
    camera.fov=rad_to_deg(2.*atan(tan(deg_to_rad(32.))*.5))
    clear=true
    var ground_:ShaderMaterial=land.ground_material
    var woods:=land.woodland
    var sums:=PackedFloat64Array([0.,0.])
    var least:=PackedFloat64Array([1e9,1e9])
    var most:=PackedFloat64Array([0.,0.])
    var count:=0
    var rows:=FileAccess.open(folder+site+"-tones.jsonl",FileAccess.WRITE)
    for spot in WOODS.get(site,[[900.,0.]]):
        var aim:=home.geo(GEO.bearing(course)*spot[0]+GEO.bearing(course+90.)*spot[1],false)
        aim[2]=maxf(0.,land.provider.elevation(aim[0],aim[1]))
        var base_:=GEO.new()
        base_.set_origin(aim)
        for dive in [15.,30.,60.]:
            for turn in 6:
                var ahead:=GEO.bearing(turn*60.)
                var along:=(ahead*cos(deg_to_rad(dive))+Vector3.DOWN*sin(deg_to_rad(dive))).normalized()
                geo.set_origin(base_.geo(along*-2400.,false))
                camera.position=Vector3.ZERO
                camera.look_at(geo.local(aim,false),Vector3.UP)
                scene.size=Vector2i(1200,750)
                woods.painted=true
                await _settle(40)
                # Keep the ranges of this picture for the coarse one.
                woods.painted=false
                for h in [7.,8.5,12.,15.5]:
                    air.hour=h
                    air.sun.shadow_enabled=false
                    # A cloud on the way to the wood would hide the difference.
                    air.shell.visible=false
                    var row:=[]
                    # Pixels of about 1 m show single crowns, of 6 m a stand.
                    for k in 4:
                        scene.size=Vector2i(1200,750) if k<2 else Vector2i(200,125)
                        for t in woods.tiers:t.root.visible=k%2==0
                        ground_.set_shader_parameter("wood_paint",0. if k%2==1 else 1e5)
                        ground_.set_shader_parameter("wood_range",Vector2(0.,1.) if k%2==1 else Vector2(1e5,2e5))
                        await _settle(4)
                        var image:=scene.get_texture().get_image()
                        image.convert(Image.FORMAT_RGB8)
                        row.append(_luminance(_patch(image,geo.local(aim,false))))
                    var sun:Vector3=air.sun_direction
                    rows.store_line(JSON.stringify({"spot":spot[0],"v":[-along.x,-along.y,-along.z],"s":[sun.x,sun.y,sun.z],"sunshine":air.sunshine,"l":row}))
                    count+=1
                    for k in 2:
                        var ratio:float=maxf(1e-4,row[2*k])/maxf(1e-4,row[2*k+1])
                        sums[k]+=log(ratio)*log(ratio)
                        least[k]=minf(least[k],ratio)
                        most[k]=maxf(most[k],ratio)
    var good:=true
    for k in 2:
        var spread:=sqrt(sums[k]/count)
        good=good and spread<=TONE_LIMIT
        print("%s %s tones %s  mesh/painted %.2f to %.2f  rms of log %.3f  %s"%[label,site,["single crowns","whole stand"][k],least[k],most[k],spread,"ok" if spread<=TONE_LIMIT else "ABOVE LIMIT"])
    return good

func _flight(home:GEO,course:float,height:float,site:String)->void:
    scene.size=Vector2i(1280,720)
    scene.use_taa=true
    var level:=0.
    var past:Array[PackedByteArray]=[]
    var blink:=PackedFloat64Array()
    var step_:=PackedFloat64Array()
    for i in range(-60,180):
        var at:=home.geo(GEO.bearing(course)*maxf(0.,300.+i*2.5),false)
        var wanted:=maxf(0.,land.provider.elevation(at[0],at[1]))+height
        level=wanted if i==-60 else lerpf(level,wanted,.04)
        at[2]=level
        geo.anchor_cell(at)
        var watch:=GEO.new()
        watch.set_origin(at)
        camera.position=geo.local(at,false)
        camera.rotation_degrees=Vector3(-9.,-course,0.)
        air.sync(geo,i/60.,watch)
        land.sync(geo,i/60.,air.parameters)
        port.sync(geo,air.parameters)
        city.sync(geo,air.parameters)
        await RenderingServer.frame_post_draw
        if i<0:continue
        var img:=scene.get_texture().get_image()
        img.convert(Image.FORMAT_RGB8)
        if i>=90 and i<98:img.save_png(folder+"%s-flight-%02d.png"%[site,i-90])
        img.convert(Image.FORMAT_L8)
        past.append(img.get_data())
        if past.size()<3:continue
        var a:=past[0]
        var b:=past[1]
        var c:=past[2]
        var n:=0
        var m:=0
        # Every third pixel is enough for a share of the picture.
        for k in range(0,b.size(),3):
            var u:=int(b[k])-int(a[k])
            var v:=int(b[k])-int(c[k])
            if absi(u)>24:m+=1
            if (u>16 and v>16) or (u<-16 and v<-16):n+=1
        blink.append(n*300./b.size())
        step_.append(m*300./b.size())
        past.pop_front()
    blink.sort()
    step_.sort()
    var q:=blink.size()
    print("%s %s flight  blinking %% p50 %.3f p95 %.3f max %.3f  frame to frame %% p50 %.2f p95 %.2f max %.2f"%[
        label,site,blink[q/2],blink[q*95/100],blink[q-1],step_[q/2],step_[q*95/100],step_[q-1]])

func _cost(home:GEO,course:float,height:float,site:String)->void:
    # Continuous flight at 150 m/s with the ordinary shaders. GPU time is
    # that of the scene viewport alone, so window and driver waits stay out.
    scene.size=Vector2i(1920,1080)
    # A screen on which every range of the trees is at its longest.
    if OS.get_cmdline_user_args().has("--tall"):
        scene.size=Vector2i(3200,2000)
        camera.fov=64.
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
    # Other work on the machine only ever adds time. Fly several times and
    # take the least of every frame from these rows.
    var rows:=FileAccess.open(folder+site+"-cost.jsonl",FileAccess.READ_WRITE)
    if rows==null:rows=FileAccess.open(folder+site+"-cost.jsonl",FileAccess.WRITE)
    rows.seek_end()
    rows.store_line(JSON.stringify(gpu))
    rows.close()
    gpu.sort()
    script_.sort()
    print("%s %s cost  gpu ms p50 %.2f p95 %.2f max %.2f  terrain script ms p50 %.3f p95 %.3f max %.3f  primitives %d draws %d"%[
        label,site,gpu[180],gpu[342],gpu[359],script_[180],script_[342],script_[359],
        RenderingServer.viewport_get_render_info(rid,RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
        RenderingServer.viewport_get_render_info(rid,RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)])

static func _sky(at:Vector3)->Dictionary:
    return {"weather":int(at.y),"weatherSeed":20,"day":int(at.z),"hour":at.x,"wind_east":0.,"wind_north":0.}

func _prepare()->bool:
    var cli:=OS.get_cmdline_user_args()
    label=cli[1] if cli.size()>1 else "pass"
    var site:String=cli[2] if cli.size()>2 else "guling"
    for word in cli:
        if word.begins_with("--hour="):hour=clampf(word.trim_prefix("--hour=").to_float(),0.,24.)
        if word.begins_with("--weather="):weather=clampi(word.trim_prefix("--weather=").to_int(),0,KINDS.NAMES.size()-1)
        if word.begins_with("--fault="):fault=word.trim_prefix("--fault=")
        if word.begins_with("--shadow="):reach=word.trim_prefix("--shadow=").to_float()
    if not label.is_valid_filename() or not SITES.has(site):quit(2);return false
    folder=base+"woodland/"+label+"/"
    DirAccess.make_dir_recursive_absolute(folder)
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
    # By the clock. Without vertical sync 900 frames are over before a busy disk answers.
    var limit:=Time.get_ticks_msec()+60000
    while ready==0 and Time.get_ticks_msec()<limit:
        await process_frame
        ready=land.prepare_position(start)
    if ready<=0:push_error("woodland pages");quit(3);return false
    skies=[Vector3(hour,weather,20706)]
    for word in cli:
        if word.begins_with("--also="):
            for item in word.trim_prefix("--also=").split(","):
                var pair:=item.split("@")
                skies.append(Vector3(clampf(pair[0].to_float(),0.,24.),clampi(pair[1].to_int(),0,KINDS.NAMES.size()-1) if pair.size()>1 else weather,pair[2].to_int() if pair.size()>2 else 20706))
    air.setup(_sky(skies[0]))
    camera.fov=54.
    return true

func run()->void:
    if not await _prepare():return
    var cli:=OS.get_cmdline_user_args()
    var site:String=cli[2] if cli.size()>2 else "guling"
    var lag:=float(cli[3]) if cli.size()>3 else 75.
    # Only the lagged pass writes rows. Opening the file in another mode
    # would empty the results of an earlier run.
    if not (cli.has("--flight") or cli.has("--parts") or cli.has("--cost") or cli.has("--heights") or cli.has("--descent") or cli.has("--tones")):
        report=FileAccess.open(folder+site+".jsonl",FileAccess.WRITE)
    var row:Array=SITES[site]
    var start:=[row[0],row[1],0.]
    var home:=GEO.new()
    home.set_origin(start)
    if cli.has("--flight"):
        await _flight(home,row[2],row[3],site)
        quit()
        return
    if cli.has("--heights"):
        var good:=await _heights(home,row[2],site,lag)
        quit(0 if good else 1)
        return
    if cli.has("--tones"):
        var good:=await _tones(home,row[2],site)
        quit(0 if good else 1)
        return
    if cli.has("--descent"):
        var good:=await _descent(home,row[2],site)
        quit(0 if good else 1)
        return
    if cli.has("--parts"):
        await _parts(home,row[2],row[3],site,lag,cli.has("--single"))
        quit()
        return
    if cli.has("--cost"):
        await _cost(home,row[2],row[3],site)
        quit()
        return
    if "slack" in land.woodland:land.woodland.slack=lag+20.
    var sums:={"changed":0.,"net":0.,"flipped":0.,"coloured":0.,"mean":0.,"worst":0.}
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
            # Buildings stream in at the first station. They are not trees.
            if leg==0 and n==0:await _settle(90)
            var here:=await _frame(Vector3.ZERO,false)
            var before:=await _frame(-forward*lag,false)
            var cover:=await _frame(Vector3.ZERO,true)
            var trailing:=await _frame(-forward*lag,true)
            var seen:=_bands(cover)
            var earlier:=_bands(trailing)
            var d:=_compare(here,before)
            d.flipped=_flips(cover,trailing)
            d.coloured=_coloured(here,before)
            for key in sums:
                sums[key]+=float(d[key])
                peaks[key]=maxf(peaks[key],d[key])
            report.store_line(JSON.stringify({"site":site,"leg":leg,"along_m":along,"agl_m":row[3],"lag_m":lag,
                "changed":d.changed,"net":d.net,"flipped":d.flipped,"coloured":d.coloured,"mean":d.mean,"worst":d.worst,"crown_px":seen,"crown_px_lagged":earlier}))
            if n in [2,6]:
                here.save_png(folder+"%s-%d-%02d.png"%[site,leg,n])
                before.save_png(folder+"%s-%d-%02d-lagged.png"%[site,leg,n])
    var count:=STATIONS*2.
    var text:=label+" "+site+" lag "+str(lag)+" m"
    for key in ["net","flipped","coloured"]:text+="  %s %.2f%% (peak %.2f%%)"%[key,sums[key]/count*100.,peaks[key]*100.]
    print(text,"  mean luma %.2f  worst tile %.0f"%[sums.mean/count,peaks.worst])
    report.close()
    # Release instrumented materials before the loader threads close.
    quit()
