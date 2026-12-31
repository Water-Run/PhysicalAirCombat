# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Low level round over ten places and two landing approaches, for finding
## floating or buried buildings, broken roads, shore gaps and seams.
##   -s res://tests/patrol_views.gd -- <quality> <label> [place ...]
##   -s res://tests/patrol_views.gd -- <quality> <label> ZSAM bay
## The second form also loads the buildings of that airport.
## Position, metres above the ground or sea, course, pitch, local hour.
const PLACES:={
    "fuzhou":[26.0700,119.3130,300.,150.,-20.,15.],
    "xiamen":[24.4460,118.0740,330.,120.,-18.,15.],
    "quanzhou":[24.8960,118.6030,330.,335.,-18.,15.],
    "kinmen":[24.4280,118.3160,280.,60.,-16.,15.],
    "taipei":[25.0330,121.5700,420.,290.,-18.,14.],
    "kaohsiung":[22.6080,120.2880,330.,30.,-17.,14.],
    "houhai":[22.5120,113.9280,360.,55.,-20.,15.],
    "qianhai":[22.5140,113.8830,420.,15.,-20.,15.],
    "hongkong":[22.2960,114.1600,420.,100.,-16.,15.],
    "nanchang":[28.6750,115.8760,330.,320.,-18.,15.],
    "wuyi":[27.6600,117.9700,380.,330.,-14.,10.],
    "dongyin":[26.3600,120.4800,300.,40.,-14.,14.],
}

func run()->void:
    var cli:=OS.get_cmdline_user_args()
    var stamp:String="patrol" if cli.size()<2 else cli[1]
    if not stamp.is_valid_filename():quit(2);return
    var shots:={}
    for key in PLACES:
        var v:Array=PLACES[key]
        shots[key]=[[v[0],v[1],0.],v[2],v[3],v[4],v[5]]
    if cli.has("bay"):
        # Three kilometres before the threshold on a three degree path.
        var course:=deg_to_rad(float(airport.heading))
        var parallel:=111320.*cos(deg_to_rad(float(airport.lat)))
        shots[airport.id]=[[float(airport.lat)-cos(course)*3000./110790.,float(airport.lon)-sin(course)*3000./parallel,
            float(airport.alt)+157.],-1.,float(airport.heading),-3.,15.]
    var names:Array=shots.keys() if cli.size()<3 else Array(cli.slice(2))
    names.erase("bay")
    for key in names:
        if not shots.has(key):push_error("Unknown place "+str(key));quit(2);return
        var who:Array=shots[key]
        var at:Array=who[0].duplicate()
        if who[1]>=0.:at[2]=maxf(0.,land.provider.elevation(at[0],at[1]))+who[1]
        geo.set_origin(at)
        air.setup({"weather":0,"weatherSeed":20,"day":20706,"hour":who[4],"wind_east":4.,"wind_north":-2.})
        camera.position=Vector3.ZERO
        camera.rotation_degrees=Vector3(who[3],-who[2],0.)
        camera.fov=54.
        var result:=land.prepare_position(at)
        for _k in 900:
            if result!=0:break
            await process_frame
            result=land.prepare_position(at)
        if result<=0:push_error("Pages missing at "+str(key));quit(3);return
        for i in 45:
            air.sync(geo,i/60.)
            land.sync(geo,i/60.,air.parameters)
            port.sync(geo,air.parameters)
            city.sync(geo,air.parameters)
            await RenderingServer.frame_post_draw
        var path:=ProjectSettings.globalize_path("res://../build/pictures/%s-%s.png"%[stamp,key])
        if scene.get_texture().get_image().save_png(path)!=OK:quit(4);return
        print(key," ground %.1f"%land.provider.elevation(at[0],at[1]))
    quit()
