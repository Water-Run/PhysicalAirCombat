# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Rivers, lakes, estuaries, harbours and the sea under chosen winds, and a
## check that the drawn waves are the ones the contacts feel.
## -- <quality> <series> [name ...]
## WATER_TIME=1 also times the picture on the GPU, with the surface of the
## fallback material and with this one in turn, twice each. Tenth percentile.
const NORTHEASTER:={"weather":0,"weatherSeed":20,"day":20706,"wind_east":-8.5,"wind_north":-8.5}
const BREEZE:={"weather":0,"weatherSeed":20,"day":20706,"wind_east":2.4,"wind_north":-1.8}
const CALM:={"weather":0,"weatherSeed":20,"day":20706,"wind_east":0.,"wind_north":0.}
const RAIN:={"weather":3,"weatherSeed":20,"seed":20,"day":20706}
# Place and height, heading, pitch, local hour, weather.
const VIEWS:={
    "min":[[26.0479,119.3031,211.],246.,-23.,14.7,BREEZE],
    "min-low":[[26.0479,119.297,16.],75.,-9.,10.5,BREEZE],
    "min-mouth":[[26.10,119.60,1800.],70.,-24.,10.5,BREEZE],
    "min-plume":[[26.12,119.72,9000.],300.,-55.,11.,BREEZE],
    "lake":[[23.846,120.926,1220.],38.,-20.,14.4,BREEZE],
    "lake-low":[[23.858,120.915,760.],40.,-10.,10.,BREEZE],
    "beach":[[25.5032,119.8092,57.],314.,-16.,14.2,BREEZE],
    "beach-storm":[[25.5032,119.8092,57.],314.,-16.,14.2,NORTHEASTER],
    "quay":[[24.4400,118.0245,240.],340.,-24.,14.2,NORTHEASTER],
    "islet-shore":[[25.3300,119.7640,160.],345.,-20.,14.2,NORTHEASTER],
    "islet-low":[[25.3325,119.7630,28.],345.,-8.,14.2,NORTHEASTER],
    "islet-breeze":[[25.3325,119.7630,60.],345.,-14.,14.2,BREEZE],
    "islet-night":[[25.3325,119.7630,60.],345.,-14.,22.,NORTHEASTER],
    "rocks":[[25.6120,119.8300,260.],225.,-30.,14.2,NORTHEASTER],
    "flats":[[24.4640,118.3830,300.],345.,-26.,14.2,NORTHEASTER],
    "islets":[[25.6620,119.8060,260.],340.,-22.,14.2,NORTHEASTER],
    "pond":[[26.1492,119.9360,230.],0.,-30.,14.2,NORTHEASTER],
    "pond-shore":[[26.1588,119.9222,190.],0.,-28.,14.2,NORTHEASTER],
    "harbor":[[24.453,118.027,562.],31.,-17.,17.1,BREEZE],
    "strait-calm":[[24.60,119.30,40.],60.,-9.,10.5,CALM],
    "strait-breeze":[[24.60,119.30,40.],60.,-9.,10.5,BREEZE],
    "strait-storm":[[24.60,119.30,40.],60.,-9.,10.5,NORTHEASTER],
    "strait-low":[[24.60,119.30,9.],200.,-10.,10.5,NORTHEASTER],
    "strait-high":[[24.60,119.30,3000.],140.,-30.,10.5,NORTHEASTER],
    "lee":[[24.10,120.20,900.],240.,-22.,10.5,{"weather":0,"weatherSeed":20,"day":20706,"wind_east":-12.,"wind_north":2.}],
    "rain-low":[[24.60,119.30,3.5],60.,-24.,12.,RAIN],
}
func _place(seconds:float)->void:
    air.sync(geo,seconds)
    land.sync(geo,seconds,air.parameters)
    port.sync(geo,air.parameters)
    city.sync(geo,air.parameters)

## The wave trains in the material, summed here, against the contact surface.
func _agree(plan:Dictionary,at:Array,seconds:float)->float:
    var m:ShaderMaterial=land.ground_material
    var trains:PackedVector4Array=m.get_shader_parameter("wave_train")
    var share:PackedVector4Array=m.get_shader_parameter("wave_share")
    var worst:=0.
    for k in 24:
        var p:=Vector3(fposmod(k*37.7,160.)-80.,0.,fposmod(k*61.3,160.)-80.)
        var where:=geo.geo(p)
        var solid:PackedFloat64Array=land.provider.water_at(plan,where[0],where[1],seconds)
        var sea:Dictionary=land.sea
        var x:float=(where[1]-sea.west)*sea.cells-.5
        var y:float=(where[0]-sea.south)*sea.cells-.5
        var state:=[0.,0.,0.]
        for j in 4:
            var w:=(fposmod(x,1.) if j&1 else 1.-fposmod(x,1.))*(fposmod(y,1.) if j&2 else 1.-fposmod(y,1.))
            for q in 3:state[q]+=w*sea.state[4*((int(y)+(j>>1))*int(sea.width)+int(x)+(j&1))+q]
        var grade:=clampf(log(maxf(state[1],.8)/.8)/log(20.),0.,1.)*23.
        var g:=mini(int(grade),22)
        var height:=0.
        for i in 32:
            var a:float=lerpf(share[g*8+i/4][i%4],share[g*8+8+i/4][i%4],grade-g)*(state[0] if i<24 else state[2])
            var wave:=trains[2*i]
            var groups:=trains[2*i+1]
            height+=sqrt(2.)*a*cos(wave.x*p.x+wave.y*p.z+wave.z)*cos(groups.x*p.x+groups.y*p.z+groups.z)
        worst=maxf(worst,absf(height-solid[2]))
    return worst

func _gpu(on:bool,seconds:float)->float:
    land.ground_material.set_shader_parameter("has_waters",on)
    var view:=scene.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(view,true)
    var all:=PackedFloat64Array()
    for k in 90:
        await process_frame
        _place(seconds+k/60.)
        if k>=30:all.append(RenderingServer.viewport_get_measured_render_time_gpu(view))
    all.sort()
    # Other work on the machine only ever adds time.
    return all[all.size()/10]

## The strip of surf starts on the rock's own water line and leads away from it.
func _bands()->bool:
    var seen:=0
    for node in city.islands.loaded.values():
        if node.mesh.get_surface_count()<2:continue
        var band:Array=node.mesh.surface_get_arrays(1)
        var points:PackedVector3Array=band[Mesh.ARRAY_VERTEX]
        var away:PackedVector2Array=band[Mesh.ARRAY_TEX_UV]
        var corners:={}
        for p in node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
            if p.y<=.001:corners[Vector2i(roundi(p.x*50.),roundi(p.z*50.))]=true
        var n:=points.size()/2
        for i in n:
            var out:=points[i+n]-points[i]
            if away[i].x!=0. or away[i+n].x<=0. or absf(out.y)>.001 or not corners.has(Vector2i(roundi(points[i].x*50.),roundi(points[i].z*50.))) \
                    or out.dot(band[Mesh.ARRAY_NORMAL][i])<29.9:
                printerr("Surf band ",node.position," ",points[i])
                return false
        seen+=n
    print("Surf bands ",seen," corners")
    return seen>0

func run()->void:
    var cli:=OS.get_cmdline_user_args()
    var series:="water" if cli.size()<2 else cli[1]
    if not series.is_valid_filename():quit(2);return
    var names:=VIEWS.keys() if cli.size()<3 else Array(cli.slice(2))
    for key in names:
        if not VIEWS.has(key):quit(2);return
        var who:Array=VIEWS[key]
        var at:Array=who[0].duplicate()
        var plan:Dictionary=who[4].duplicate()
        plan["hour"]=who[3]
        air.setup(plan)
        if plan.weather==3:
            # The nearest open water under a good shower.
            for k in 4000:
                var r:=.03*sqrt(k)
                var there:=[at[0]+r*sin(k*2.4),at[1]+r*cos(k*2.4)]
                if air.local_column(there[1],there[0]).rain>5. and land.provider.elevation(there[0],there[1])<=-6.:
                    at[0]=there[0]
                    at[1]=there[1]
                    break
        geo.set_origin(at)
        camera.rotation_degrees=Vector3(who[2],-who[1],0.)
        camera.fov=54.
        var result:=land.prepare_position(at)
        for _k in 900:
            if result!=0:break
            await process_frame
            result=land.prepare_position(at)
        if result<=0:push_error("Water pages "+key);quit(3);return
        _place(0.)
        land.settle_sea()
        var samples:=PackedFloat64Array()
        for k in 60:
            await process_frame
            var began:=Time.get_ticks_usec()
            _place(k/60.)
            samples.append((Time.get_ticks_usec()-began)*.001)
        await RenderingServer.frame_post_draw
        var dst:String=base+series+"-"+key+".png"
        if scene.get_texture().get_image().save_png(dst)!=OK:quit(4);return
        samples.sort()
        var state:PackedFloat64Array=land.provider.water_at(plan,at[0],at[1],1.)
        print("Water ",key," wet ",state[0]," wave ",snappedf(state[2],.01)," of ",snappedf(state[3],.01)," m, depth ",snappedf(state[9],.1),
            ", current ",Vector2(state[6],-state[8]).snapped(Vector2(.01,.01)),", fresh ",snappedf(state[10],.01),", silt ",snappedf(state[11],.01)," sync ms ",snappedf(samples[30],.01))
        if OS.get_environment("WATER_TIME")=="1":
            var times:=PackedStringArray()
            for k in 4:times.append("%s %.2f"%["new" if k&1 else "old",await _gpu(k&1==1,2.+k)])
            print("  GPU ms at ",scene.size,": ",", ".join(times))
            _place(59./60.)
        if key.begins_with("islet") and not _bands():quit(5);return
        if key.begins_with("strait"):
            var error:=_agree(plan,at,59./60.)
            print("  drawn against felt, worst ",snappedf(error,.0001)," m")
            if error>.02:push_error("Drawn waves differ from the contact surface");quit(5);return
    quit(0)
