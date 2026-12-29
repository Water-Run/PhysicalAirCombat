# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Keep the same camera, lighting and page warm-up for each comparison.
## The sample includes streaming, offscreen rendering and postprocessing.
var failed:=false

func road_image(key_:String,point:Array,azimuth:float,pitch:float,forecast:int=1,hour:float=15.1,fov:float=54.) -> void:
    geo.set_origin(point)
    air.setup({"weather":forecast,"hour":hour})
    camera.rotation_degrees=Vector3(pitch,-azimuth,0)
    camera.fov=fov
    var status:=land.prepare_position(geo.origin)
    for frame in 1200:
        if status!=0:break
        await process_frame
        status=land.prepare_position(geo.origin)
    if status<=0:
        push_error("Terrain pages did not match "+key_)
        failed=true
        return
    var dt:=PackedFloat64Array()
    var t0:=0
    for i in 180:
        var seconds:=i/60.
        air.sync(geo,seconds)
        land.sync(geo,seconds,air.parameters)
        port.sync(geo,air.parameters)
        city.sync(geo,air.parameters)
        await RenderingServer.frame_post_draw
        var now:=Time.get_ticks_usec()
        if i>=140:dt.append((now-t0)/1000.)
        t0=now
    dt.sort()
    var ms:=0.
    for sample in dt:ms+=sample/dt.size()
    var nr:=0
    var nv:=0
    for zone in city.districts.values():
        for page in zone.pages:
            if page.network and page.node!=null:
                nr+=1
                if page.node.visible:
                    nv+=1
                    if page.node.visibility_range_end>0.:
                        push_error("Road has a second slant-distance gate")
                        failed=true
    if nr<1 or nv<1:
        push_error("Missing roads in "+key_)
        failed=true
    print(key_," loaded ",nr," visible ",nv," p95 ms ",dt[37])
    var frame:=scene.get_texture().get_image()
    if frame.save_png(base+key_+".png")!=OK:failed=true
    print(key_," frames ms ",snappedf(ms,.01)," draws ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))


func crossing_views(tag:String,hour:float)->void:
    await road_image(tag+"-interchange",[26.042,119.293,232],87,-31,0,hour)
    await road_image(tag+"-close",[26.05186,119.29661,54],132,-19,0,hour)
    await road_image(tag+"-city",[26.067,119.283,125],63,-22,0,hour)
    await road_image(tag+"-portal",[25.82325554,118.88845825,155.4],44.585,-13.626,0,hour)
    await road_image(tag+"-strait",[24.42398,117.95029,198],62,-10,0,hour)
    await road_image(tag+"-valley",[25.8412644,118.9492626,229.48],-5.27,-20.21,0,hour)
    await road_image(tag+"-cruise",[26.022,119.297,13400],18,-79,0,hour)
    await road_image(tag+"-coast",[24.488,118.042,10600],4,-57,0,hour)
    await road_image(tag+"-taiwan",[25.069,121.473,10240],-142,-60,0,hour)

func banks(tag:String)->void:
    await road_image(tag+"-nanmen",[25.8648933,118.9299527,91.24],-27.93,-19.74,0,15.1,49.)
    await road_image(tag+"-left",[25.865158,118.928832,73.4],-43.6,-56,0,15.1,49.)
    await road_image(tag+"-right",[25.866296,118.93018,77.6],-61.4,-50,0,15.1,49.)
    await road_image(tag+"-overhead",[25.865815,118.92950,395],-27,-85,0,15.1,49.)
    await road_image(tag+"-approach",[25.865027,118.928748,49.61],-14.5,-6.15,0,15.1,49.)
    await road_image(tag+"-distant",[25.863752,118.930943,162],327,-24.9,0,15.1,49.)
    await road_image(tag+"-through",[25.866205,118.92993606,41.75],-49.26,0,0,15.1,49.)
    await road_image(tag+"-below",[25.86662762,118.92941668,41.69],130.74,-2,0,15.1,49.)
    await road_image(tag+"-cross",[25.86623385,118.93017421,52.85],-70,-14,0,15.1,49.)
    await road_image(tag+"-fork",[25.8654279,118.92847199,68.55],72,-52,0,15.1,49.)
    await road_image(tag+"-both",[25.86600931,118.92988143,52.83],-25,-14,0,15.1,49.)
    await road_image(tag+"-putian",[25.379641,118.922905,76.73],-19,-57,0,15.1,49.)
    await road_image(tag+"-tw050900",[23.24599,120.6945,638.61],-5,-62,0,15.1,49.)
    await road_image(tag+"-st0924",[25.06652,117.708112,458],-12,-62,0,15.1,49.)
    await road_image(tag+"-st1030",[26.01447,117.84657,426],9,-61,0,15.1,49.)
    await road_image(tag+"-st1133",[26.44584,118.14379,401.59],-12.83,-58,0,15.1,49.)
    await road_image(tag+"-yong",[25.82198,118.886876,196],-21,-59,0,15.1,49.)
    await road_image(tag+"-yongR",[25.8235,118.88511,228],140,-26,0,15.1,49.)

func islands(tag:String)->void:
    await road_image(tag+"-yilan",[24.8502525,121.7980841,570.58],248,-36.1,0,15.1,49.)
    await road_image(tag+"-gaox",[22.6321039,120.3432457,674.04],314,-36.1,0,15.1,49.)
    await road_image(tag+"-hills",[24.6040801,120.8237912,426.67],200,-36.1,0,15.1,49.)
    await road_image(tag+"-puan",[23.9879862,120.9815999,764.42],164,-36.1,0,15.1,49.)
    await road_image(tag+"-taipei2",[25.0456444,121.4836787,654.5],325,-36.1,0,15.1,49.)
    await road_image(tag+"-southBay",[22.0019,120.7392,397],32,-46,0,15.1,49.)
    await road_image(tag+"-suhua",[24.49782,121.84297,767.28],-101,-42,0,15.1,49.)
    await road_image(tag+"-northRoad",[25.1908,121.4516,457],198,-38,0,15.1,49.)
    await road_image(tag+"-kenting",[21.9462,120.7904,325],249,-40,0,15.1,49.)
    await road_image(tag+"-beiganTown",[26.2152,119.9898,537],304,-46,0,15.1,49.)
    await road_image(tag+"-kinmen",[24.4346,118.3185,410],321,-44,0,15.1,49.)
    await road_image(tag+"-penghu",[23.567,119.565,318],18,-34,0,15.1,49.)
    await road_image(tag+"-matsu",[26.15186,119.9292,393],124,-49,0,15.1,49.)
    await road_image(tag+"-kinspan",[24.4419391,118.2842575,187],11.241,-16,0,15.1,49.)
    await road_image(tag+"-taiwanhigh",[25.069,121.473,10240],-142,-60,0,15.1,49.)
    await road_image(tag+"-fuzhou",[26.0733,119.306,481],115,-55,0,15.1,49.)
    await road_image(tag+"-xiamen",[24.488,118.042,1534],4,-57,0,15.1,49.)

func run()->void:
    var args:=OS.get_cmdline_user_args()
    if args.has("banks") or args.has("islands"):
        var case_tag:="road-review"
        if args.size()>1 and args[1].is_valid_filename():case_tag=args[1]
        if args.has("banks"):await banks(case_tag)
        if args.has("islands"):await islands(case_tag)
        quit(2 if failed else 0)
        return
    if args.has("crossings"):
        var label:="road-night" if args.has("night") else "road-day"
        if args.size()>1 and args[1].is_valid_filename():label=args[1]
        await crossing_views(label,21. if args.has("night") else 14.5)
        quit(2 if failed else 0)
        return
    var tag:="roads-low" if OS.get_cmdline_user_args().has("0") else "roads"
    await road_image(tag+"-fuzhou",[26.022,119.297,13400.],18.,-79.,0,13.)
    await road_image(tag+"-yongtai",[25.878,118.933,7600.],18.,-68.,0,10.)
    await road_image(tag+"-xiamen",[24.488,118.042,10600.],4.,-57.,0,13.)
    await road_image(tag+"-taiwan",[25.069,121.473,10240.],-142.,-60.,0,13.)
    await road_image(tag+"-bridge",[26.05186,119.29661,54.],132.,-19.,0,15.2)
    quit(2 if failed else 0)
