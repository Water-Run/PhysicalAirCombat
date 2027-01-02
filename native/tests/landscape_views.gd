# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Identical sun, weather, sampling and geographic frames for a coast,
## river, lake, island, woodland and neighbourhood review. No proxy mesh.
const VIEWS:={
    "lulei":[[25.986286,119.377978,1540.],0.,-89.84,14.3],
    "luleiInner":[[25.98556,119.37573,172.],14.,-22.,14.3],
    "luleiNorth":[[25.98604,119.37794,318.],1.,-42.,14.3],
    "luleiWest":[[25.98363,119.3694,597.],339.,-70.,14.3],
    "luleiNight":[[25.986286,119.377978,940.],0.,-82.,20.1],
    "gulou":[[26.0786,119.2868,595.],24.,-30.,15.1,true],
    "dongjie":[[26.08041,119.2931,354.],10.,-24.,13.65,true],
    "school":[[25.9145016,119.5486073,166.4],30.,-27.,14.86,true],
    "rail":[[24.7967733,118.4511410,163.7],78.,-27.,14.86,true],
    "area_rail":[[24.0984064,117.5555199,163.7],75.,-27.,14.86,true],
    "library":[[24.5959435,118.0501660,166.4],54.,-27.,14.86,true],
    "academic":[[26.0679718,119.1594798,166.4],54.,-27.,14.86,true],
    "parktrack":[[25.0852216,119.1206965,151.0],82.,-27.,14.86,true],
    "jiang":[[26.1951499,119.5301231,172.2],34.,-27.,14.86,true],
    "river":[[26.0479,119.3031,211.],246.,-23.,14.7],
    "river-low":[[26.0450,119.3004,58.],235.,-12.,16.5],
    "woods":[[26.0622,119.3852,640.],77.,-21.,15.],
    "forest":[[25.9425,119.261,451.],22.,-33.,10.8],
    "yongtai":[[25.860,118.927,550.],45.,-27.,14.9],
    "county":[[25.8679,118.9301,106.],3.,-24.,14.9,true],
    "minhou":[[26.1532,119.125,88.],11.,-24.,11.2,true],
    "fuqing":[[25.6685,119.4401,90.],15.,-23.,16.,true],
    "changle":[[25.933,119.5243,109.],18.,-23.,16.,true],
    "jinjiang":[[24.8577,118.589,120.],13.,-27.,14.,true],
    "pingtan":[[25.5082,119.7843,97.],10.,-23.,14.,true],
    "changhua":[[23.9585,120.4799,93.],17.,-22.,12.5,true],
    "town":[[25.8709,118.9375,189.],11.,-20.,16.2],
    "songkou":[[25.80454,118.58828,350.],318.,-24.,15.1],
    "oldtown":[[25.80865,118.58381,435.],132.,-32.,13.7],
    "tower":[[25.861014,118.936672,118.],50.,-29.,13.4],
    "riverside":[[25.8574,118.9314,352.],53.,-26.,15.7],
    "village":[[25.9452,119.1587,307.],100.,-35.,16.1],
    "beach":[[25.502,119.8167,176.],297.,-13.,14.2],
    "sands":[[25.5032,119.8092,57.],314.,-16.,14.2],
    "dunes":[[25.516,119.8063,105.],322.,-20.,9.8],
    "hulishan":[[24.42825,118.1004,115.],36.,-20.,15.1],
    "sunlight":[[24.4379,118.0659,112.],14.,-21.,15.3],
    "guling":[[26.11105,119.40504,479.],23.,-31.,12.7,true],
    "shore":[[24.4274,118.101,138.],53.,-23.,14.7],
    "islets":[[24.437,118.044,1204.],49.,-25.,14.1],
    "harbor":[[24.453,118.027,562.],31.,-17.,17.1],
    "penghu":[[23.5509,119.526,1001.],74.,-23.,13.2],
    "lake":[[23.846,120.926,1220.],38.,-20.,14.4],
    "xia":[[24.465,118.07,147.],163.,-18.,17.6],
    "park":[[26.02805,119.27984,310.],180.,-32.,15.],
    "runway":[[26.001,119.317,139.],80.,-18.,14.],
    "suburbs":[[26.040,119.560,1500.],200.,-9.,14.],
    "plain":[[24.02,120.45,2200.],120.,-12.,10.],
    "high":[[26.022,119.297,13400.],18.,-79.,13.],
    "night":[[26.067,119.283,125.],74.,-12.,20.7],
}
func run()->void:
    var cli:=OS.get_cmdline_user_args()
    var stamp:="landscape" if cli.size()<2 else cli[1]
    if not stamp.is_valid_filename():quit(2);return
    var names:=VIEWS.keys() if cli.size()<3 else Array(cli.slice(2))
    for key in names:
        if not VIEWS.has(key):quit(2);return
        var who:Array=VIEWS[key]
        var at:Array=who[0].duplicate()
        if who.size()>4:at[2]+=land.provider.elevation(at[0],at[1])
        geo.set_origin(at)
        air.setup({"weather":0,"weatherSeed":20,"day":20706,"hour":who[3],"wind_east":4.,"wind_north":-2.})
        camera.rotation_degrees=Vector3(who[2],-who[1],0.)
        camera.fov=54.
        var result:=land.prepare_position(at)
        for _k in 900:
            if result!=0:break
            await process_frame
            result=land.prepare_position(at)
        if result<=0:push_error("Landscape pages "+key);quit(3);return
        var samples:=PackedFloat64Array()
        var prev:=0
        for i in 116:
            var t:=i/60.
            air.sync(geo,t)
            land.sync(geo,t,air.parameters)
            port.sync(geo,air.parameters)
            city.sync(geo,air.parameters)
            await RenderingServer.frame_post_draw
            var now:=Time.get_ticks_usec()
            if i>=86:samples.append(float(now-prev)*.001)
            prev=now
        samples.sort()
        var dst:String=base+stamp+"-"+key+".png"
        if scene.get_texture().get_image().save_png(dst)!=OK:quit(4);return
        print(key," frame p50/p95 ",samples[15]," ",samples[28]," draws ",
            RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
    quit()
