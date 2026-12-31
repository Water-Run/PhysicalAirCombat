# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Transonic condensation in the real scene. The pressure field may travel
## with the aircraft, the water inside it has to travel with the air.
## Follows the texture of the cloud from a parked and a chasing camera, then
## shows one record after playing forwards, stepping back and seeking.
const SCENE=preload("res://flight_scene.gd")
const TAPE=preload("res://flight_tape.gd")
const REPLAY=preload("res://replay.gd")
const RIG_SCRIPT=preload("res://rig.gd")
const RATE:=480.
const SIZE:=Vector2i(1280,720)
const RANGE_M:=64.
const FOV:=24.
var data:=ProjectSettings.globalize_path("res://../data")
var output:=ProjectSettings.globalize_path("res://../build/pictures/")
var runtime:RefCounted
var stage:SubViewport
var active:=SCENE.new()
var failed:=0
var craft:="F-20"

func _initialize()->void:
    DirAccess.make_dir_recursive_absolute(output)
    create_timer(100.,true,false,true).timeout.connect(func():
        push_error("condensation watchdog")
        quit(4))
    runtime=ClassDB.instantiate("FlightRuntime")
    if runtime==null or not runtime.open(data):quit(1);return
    stage=SubViewport.new()
    stage.size=SIZE
    stage.own_world_3d=true
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(stage)
    stage.add_child(active)
    call_deferred("_test")

func check(ok:bool,text:String)->void:
    if not ok:
        failed+=1
        push_error(text)

func layer()->Node3D:
    return active.fx.mist if "mist" in active.fx else active.fx.pressure_sheet

func fly(speed:float,rh:float,steps:int,count:int,wind:=0.)->Array:
    var config:={"aircraft":craft,"scenario":0,"runway":0,"loadout":0,"weather":0,"assist":false,"assistLevel":0,
        "hour":14.5,"humidity":rh,"physicsHz":int(RATE),"sandbox":1,"testHeight":1100.,"testSpeed":speed,"testSink":0.,"testPitch":1.}
    if wind!=0.:config.merge({"wind_north":0.,"wind_east":wind,"temperature":26.,"pressure_msl":1012.},true)
    var first:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"start","config":config})))
    if not first.get("ok",false):
        push_error("start "+str(first).left(200))
        quit(1)
        return []
    if not active.setup_ok:
        if not active.open(data,first,config,{"quality":2}):quit(2);return []
        active.physical=runtime
    var out:=[]
    for i in count:
        var frame:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"frame","steps":24 if i==0 else steps,
            "axes":{"pitch":0.,"throttle":1.,"source":2}})))
        frame["recorded_fields"]={0:runtime.skin_field(0)}
        out.append(frame)
    return out

func show(frame:Dictionary,dt:float)->void:
    active.present(frame,dt,"",false,dt)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw

func park(frame:Dictionary)->void:
    active.reset_camera()
    active.switch(2)
    active.geo.anchor_cell(frame.own.position)
    var seat:Vector3=active.geo.local(frame.own.position)
    var pose:=active.RIG.orientation(frame.own.angles)
    var side:=pose.x
    side=Vector3(side.x,0.,side.z).normalized()
    active.replay_anchor=active.geo.geo(seat+side*RANGE_M)
    active.replay_basis=Basis.looking_at(-side,Vector3.UP)
    active.replay_fov=FOV
    active.follow_replay=false

func chase()->void:
    active.reset_camera()
    active.switch(2)
    active.replay_anchor=[]
    active.replay_fov=FOV
    active.follow_transform=Transform3D(Basis.looking_at(Vector3.LEFT,Vector3.UP),Vector3(RANGE_M,0.,0.))
    active.follow_replay=true

# What the cloud alone adds to the picture, as luminance.
# The airframe and the ground are taken away while sampling: their edges show
# through thin cloud and would count as texture that stands still.
func cloud()->Array:
    var node:=layer()
    var hidden:=[]
    for other in [active.ownship,active.ground,active.city]:
        if other.visible:hidden.append(other)
        other.visible=false
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var on:=stage.get_texture().get_image()
    var was:=node.visible
    node.visible=false
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var off:=stage.get_texture().get_image()
    node.visible=was
    for other in hidden:other.visible=true
    return [on,off]

# Rows of the cloud's own contribution, in columns fixed to the aircraft.
func rows(pair:Array)->Array:
    var middle:=active.camera.unproject_position(active.ownship.global_position)
    var out:=[]
    for y in range(-150,151,10):
        var line:=PackedFloat32Array()
        for x in range(-REACH,REACH):
            var a:=Vector2i(int(roundf(middle.x))+x,int(roundf(middle.y))+y)
            if a.x<0 or a.x>=SIZE.x or a.y<0 or a.y>=SIZE.y:line.append(0.)
            else:line.append(pair[0].get_pixelv(a).get_luminance()-pair[1].get_pixelv(a).get_luminance())
        out.append(line)
    return out

# Convection speed from two stations GAP pixels apart along the flight path:
# the delay, in frames, at which the aft one repeats what the forward one
# showed. Normalising each station removes the weight of the envelope.
# Returns the median delay and its quartiles over the pairs that repeat with a
# correlation of at least .75, and the share of textured pairs that do.
const GAP:=56
static func delay(all:Array)->Dictionary:
    var lags:=9
    var textured:=0
    var found:=PackedFloat32Array()
    for r in all[0].size():
        for x in range(GAP,all[0][0].size(),7):
            var a:=PackedFloat32Array()
            var b:=PackedFloat32Array()
            for frame in all:
                a.append(frame[r][x])
                b.append(frame[r][x-GAP])
            if minf(deviation(a),deviation(b))<.012:continue
            textured+=1
            var score:=PackedFloat32Array()
            for lag in range(-lags,lags+1):
                var from:=maxi(0,-lag)
                var to:=mini(a.size(),a.size()-lag)
                score.append(pearson(a.slice(from,to),b.slice(from+lag,to+lag)))
            var best:=1
            for i in range(1,score.size()-1):
                if score[i]>score[best]:best=i
            if score[best]<.75:continue
            var part:=.5*(score[best-1]-score[best+1])/minf(-1.e-9,score[best-1]-2.*score[best]+score[best+1])
            found.append(best-lags+clampf(part,-.5,.5))
    if found.size()<12:return {"textured":textured,"pairs":found.size()}
    found.sort()
    var n:=found.size()
    return {"textured":textured,"pairs":n,"frames":found[n/2],"low":found[n/4],"high":found[n*3/4]}

static func deviation(v:PackedFloat32Array)->float:
    var mean:=0.
    var square:=0.
    for u in v:
        mean+=u/v.size()
        square+=u*u/v.size()
    return sqrt(maxf(0.,square-mean*mean))

static func pearson(a:PackedFloat32Array,b:PackedFloat32Array)->float:
    var ma:=0.
    var mb:=0.
    for i in a.size():
        ma+=a[i]/a.size()
        mb+=b[i]/a.size()
    var c:=0.
    for i in a.size():c+=(a[i]-ma)*(b[i]-mb)/a.size()
    return c/maxf(1.e-9,deviation(a)*deviation(b))

# One picture row per frame. Water that travels with the air draws lines
# sloping aft at the airspeed, water fixed to the airframe vertical ones.
func streaks(tag:String,all:Array)->void:
    var picks:=[int(all[0].size()*.27),int(all[0].size()*.4),int(all[0].size()*.62)]
    var out:=Image.create(all[0][0].size(),(all.size()*6+6)*picks.size(),false,Image.FORMAT_RGB8)
    for k in picks.size():
        for x in all[0][0].size():
            var mean:=0.
            for i in all.size():mean+=all[i][picks[k]][x]/all.size()
            for i in all.size():
                var v:=clampf(.5+(all[i][picks[k]][x]-mean)*6.,0.,1.)
                for j in 6:out.set_pixel(x,k*(all.size()*6+6)+i*6+j,Color(v,v,v))
    out.save_png(output+"mist-streaks-"+tag+".png")

const REACH:=260
func follow(tag:String,frames:Array,parked:bool)->void:
    if parked:park(frames[frames.size()/2])
    else:chase()
    var pixels:=float(SIZE.y)/(2.*RANGE_M*tan(deg_to_rad(FOV*.5)))
    var step:=float(int(frames[2].tick)-int(frames[1].tick))/RATE
    var all:=[]
    for i in frames.size():
        await show(frames[i],step)
        var pair:=await cloud()
        if i==frames.size()/2:pair[0].save_png(output+"mist-"+tag+".png")
        all.append(rows(pair))
    streaks(tag,all)
    var t:=delay(all)
    var s:Dictionary=frames[1].state
    var way:=RIG_SCRIPT.vec(frames[1].own.velocity)
    var travel:=way.length()
    var breeze:=Vector3(s.wind[1],s.wind[2],-s.wind[0]).dot(way.normalized())
    results[tag]={"tas":s.tas,"textured":t.textured,"pairs":t.pairs,"travel":travel,"breeze":breeze}
    if not t.has("frames"):
        print("MIST %s  %d textured station pairs, %d of them repeat: no water moving through the envelope (airspeed %.1f)"%[tag,t.textured,t.pairs,s.tas])
        return
    var unit:=GAP/pixels/step
    var aft:float=unit/t.frames
    results[tag].merge({"aft":aft,"ground":travel-aft})
    print("MIST %s  %d textured station pairs, %d repeat, delay %.2f frames (quartiles %.2f to %.2f): water passes the airframe at %.1f m/s, over the ground %.1f m/s (airspeed %.1f, tailwind %.1f)"%[tag,t.textured,t.pairs,t.frames,t.low,t.high,aft,travel-aft,s.tas,breeze])
var results:={}

# Difference between what the cloud adds to two pictures, where it adds
# anything: the largest in luminance, and the sum of what exceeds one 8 bit
# step relative to the cloud itself. The burner next to it flickers.
static func differ(a:Array,b:Array)->Vector2:
    var worst:=0.
    var sum:=0.
    var whole:=1.e-9
    for y in range(0,SIZE.y,2):
        for x in range(0,SIZE.x,2):
            var u:float=a[0].get_pixel(x,y).get_luminance()-a[1].get_pixel(x,y).get_luminance()
            var v:float=b[0].get_pixel(x,y).get_luminance()-b[1].get_pixel(x,y).get_luminance()
            if maxf(absf(u),absf(v))<.02:continue
            worst=maxf(worst,absf(u-v))
            sum+=maxf(0.,absf(u-v)-1.5/255.)
            whole+=absf(u)
    return Vector2(worst,sum/whole)

# Trails of condensed water as they lie in the air.
func ribbons()->Dictionary:
    var out:={}
    for key in active.fx.tracks:
        if key.begins_with("lift") or key.begins_with("ice"):
            out[key]=active.fx.tracks[key].points.map(func(p):return [p[0].duplicate(),p[1],p[3]])
    return out

# How far the played trails run beside the rebuilt ones [m], and the share of
# their length in time that is there at all.
func beside(played:Dictionary,rebuilt:Dictionary)->Vector2:
    var worst:=0.
    var had:=0.
    var has_:=0.
    for key in played:
        var a:Array=played[key]
        if a.size()<2:continue
        had+=a[-1][1]-a[0][1]
        var b:Array=rebuilt.get(key,[])
        if b.size()<2:continue
        has_+=minf(a[-1][1],b[-1][1])-maxf(a[0][1],b[0][1])
        for p in a:
            for i in range(1,b.size()):
                if p[1]<b[i-1][1] or p[1]>b[i][1]:continue
                var from:Vector3=active.geo.local(b[i-1][0])
                var to:Vector3=active.geo.local(b[i][0])
                var on:=from.lerp(to,(p[1]-b[i-1][1])/maxf(1.e-6,b[i][1]-b[i-1][1]))
                worst=maxf(worst,on.distance_to(active.geo.local(p[0])))
                break
    return Vector2(worst,has_/maxf(1.e-6,had))

func shot()->Image:
    return stage.get_texture().get_image()

# A pull through the transonic range, taped at 120 records per second.
func tape_pull()->RefCounted:
    var config:={"aircraft":"F-20","scenario":0,"runway":0,"loadout":0,"weather":0,"assist":false,"assistLevel":0,
        "hour":14.5,"humidity":92.,"physicsHz":int(RATE),"sandbox":1,"testHeight":1100.,"testSpeed":336.,"testSink":0.,"testPitch":1.}
    var raw:String=runtime.exchange(JSON.stringify({"op":"start","config":config,"archive":true}))
    var data_:Dictionary=JSON.parse_string(raw)
    var tape:=TAPE.new()
    if not tape.begin(config,"condensation",false,"user://condensation-fixture","",int(RATE)):return null
    tape.capture(data_,raw,runtime,{"op":"start"})
    for i in 300:
        var ask:={"op":"frame","steps":4,"archive":true,"packedDebris":true,"axes":{"pitch":.45,"throttle":1.,"source":2}}
        raw=runtime.exchange(JSON.stringify(ask,"",false,true))
        data_=JSON.parse_string(raw)
        if not data_.get("ok",false):return null
        tape.capture(data_,raw,runtime,ask)
    tape.finish()
    return tape if tape.load_index(tape.path) else null

# One record has one picture, however the replay got to it: played up to,
# stepped back to with the frame button, or sought from the start.
func order()->void:
    var tape:=tape_pull()
    if tape==null:
        check(false,"no tape")
        return
    var viewer:=REPLAY.new()
    var layer_:=CanvasLayer.new()
    layer_.visible=false
    stage.add_child(layer_)
    layer_.add_child(viewer)
    viewer.open(tape,active,true)
    viewer.set_process(false)
    viewer.playing=false
    var at:=110
    for parked in [true,false]:
        var tag:="parked" if parked else "chase"
        viewer.fixed=false
        viewer.seek(at)
        if parked:park(viewer.frame)
        else:chase()
        viewer.fixed=true
        # Scenery loads on its own clock.
        active.ground.visible=false
        active.city.visible=false
        viewer.seek(0)
        var got:={}
        for i in range(1,at+1):viewer._show(i,false,1./120.)
        got["forward"]=await water(tag+"-forward")
        for i in range(at+1,at+11):viewer._show(i,false,1./120.)
        got["later"]=await water(tag+"-later")
        var began:=Time.get_ticks_usec()
        for i in 10:viewer.advance(-1)
        var spent:=(Time.get_ticks_usec()-began)/10000.
        got["reverse"]=await water(tag+"-reverse")
        viewer.seek(0)
        began=Time.get_ticks_usec()
        viewer.seek(at)
        var jumped:=(Time.get_ticks_usec()-began)/1000.
        got["seek"]=await water(tag+"-seek")
        print("MIST order %s  one step back %.1f ms, one jump %.1f ms"%[tag,spent,jumped])
        for k in ["later","reverse","seek"]:
            var d:=differ(got.forward[0],got[k][0])
            var t:=beside(got.forward[1],got[k][1])
            var same:bool=not got.forward[2].is_empty() and got.forward[2]==got[k][2]
            print("MIST order %s  played against %s: cloud largest %.4f, mean %.2f %%; trails %.0f %% there, %.3f m aside; %d inputs %s"%[tag,k,d.x,100.*d.y,100.*t.y,t.x,got[k][2].size(),"equal" if same else "not equal"])
            if k=="later":check(d.y>.05,"the cloud does not change with time")
            else:check(same and d.y<.02 and t.y>.9 and t.x<.15,"%s: %s gives other water than playing"%[tag,k])
    active.ground.visible=true
    active.city.visible=true
    viewer.fixed=false
    active.pin_replay(false)
    active.reset_effects()
    layer_.queue_free()

func water(name_:String)->Array:
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    shot().save_png(output+"mist-order-"+name_+".png")
    var pair:=await cloud()
    var given:={}
    if "mist" in active.fx:
        for item in active.fx.mist_mat.shader.get_shader_uniform_list():
            given[item.name]=active.fx.mist_mat.get_shader_parameter(item.name)
        given["box"]=active.fx.mist.global_transform
        given["lens"]=active.camera.global_transform
    return [pair,ribbons(),given]

func expect(tag:String)->void:
    var row:Dictionary=results[tag]
    if not row.has("aft"):
        check(false,tag+": no water moving through the envelope")
        return
    var want:float=row.travel-row.breeze
    check(absf(row.aft-want)<.08*want,"%s: water passes at %.1f m/s instead of %.1f"%[tag,row.aft,want])

# Damper air saturates at less suction, makes larger droplets and carries
# them farther before they are gone.
func drying()->void:
    var last:=[]
    for rh in [62.,78.,92.]:
        var frames:=fly(336.,rh,1,2)
        chase()
        await show(frames[1],1./RATE)
        var given:=active.fx.mist_mat
        var row:=[-float(frames[1].state.expansionOnset),given.get_shader_parameter("grain"),
            given.get_shader_parameter("extinction"),given.get_shader_parameter("evaporation")]
        print("MIST humidity %d %%  onset %.3f, droplet %.2f um, extinction %.3f /m, dry after %.2f m"%[int(rh),-row[0],row[1]*.55/TAU,row[2],row[3]])
        if not last.is_empty():
            for i in row.size():check(row[i]>last[i],"humidity response %d"%i)
        last=row

# Median cost of the cloud with every other frame drawn without it.
func cost()->void:
    fly(336.,92.,1,2)
    var frames:=fly(336.,92.,1,2)
    chase()
    active.replay_fov=9.
    await show(frames[1],1./RATE)
    var view:=stage.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(view,true)
    var ms:=[[],[]]
    for i in 240:
        # The figure read now belongs to an earlier frame, so hold each
        # state for four frames and read the last.
        active.fx.mist.visible=(i/4)%2==0
        await RenderingServer.frame_post_draw
        if i%4==3 and i>40:ms[(i/4)%2].append(RenderingServer.viewport_get_measured_render_time_gpu(view))
    for row in ms:row.sort()
    print("MIST GPU ms at %s, cloud across the picture: with %.2f, without %.2f (quartiles %.2f to %.2f, %.2f to %.2f)"%[SIZE,
        ms[0][ms[0].size()/2],ms[1][ms[1].size()/2],ms[0][ms[0].size()/4],ms[0][ms[0].size()*3/4],ms[1][ms[1].size()/4],ms[1][ms[1].size()*3/4]])

func dry()->void:
    var frames:=fly(336.,8.,1,4)
    chase()
    for frame in frames:await show(frame,1./RATE)
    var visible:=layer().visible
    print("MIST dry  water %s g/kg, cloud drawn %s"%[frames[-1].state.get("expansionWater",0.),visible])
    check(not visible,"cloud in dry air")

func _test()->void:
    var words:=OS.get_cmdline_user_args()
    if "--gallery" in words:
        # Pictures only. A type may follow, the default is the F-20.
        if words.size()>1:craft=words[1]
        for speed in [306.,336.,356.]:
            for rh in [62.,78.,92.]:
                var one:=fly(speed,rh,1,2)
                chase()
                await show(one[1],1./RATE)
                shot().save_png(output+"mist-%s-%d-%d.png"%[craft,int(speed),int(rh)])
        quit()
        return
    if "--cost" in words:
        await cost()
        quit()
        return
    if "--order" in words:
        fly(336.,92.,1,2)
        await order()
        quit(2 if failed else 0)
        return
    # The old layer has no volume and is only measured, not judged.
    var judged:="mist" in active.fx
    var fine:=fly(336.,92.,1,64)
    await follow("parked",fine,true)
    await follow("chase",fine,false)
    await order()
    await follow("slower",fly(312.,92.,1,110),false)
    await follow("tailwind",fly(336.,92.,1,110,70.),false)
    await follow("headwind",fly(336.,92.,1,110,-70.),false)
    if judged:for tag in results:expect(tag)
    if judged:
        await drying()
        await dry()
    print("MIST ","failed" if failed else "passed")
    quit(2 if failed else 0)
