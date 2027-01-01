# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## An airliner over the city, off the shore and above broken cloud, at noon and with
## the sun 4 degrees and half a degree high. tools/low_sun.py checks the ratio of
## direct and diffuse light. These pictures show what it does to the scene.
##   godot --path native -s res://tests/low_sun_views.gd -- QUALITY LABEL
const RIG:=preload("res://rig.gd")
const EPHEMERIS:=preload("res://ephemeris.gd")
const DAY:=20813
## Weather, place, metres above the sea, course off the sun, pitch.
const VIEWS:={
    "city":[0,26.0560,119.3060,420.,118.,-13.],
    "shore":[0,25.9050,119.7300,380.,62.,-10.],
    "cloud":[1,26.0700,119.3130,2600.,48.,-9.],
}
## Elevations of the sun in degrees. The first stands for noon.
const SUNS:=[90.,4.,.5]

func _hour(at:Array,elevation:float)->float:
    if elevation>=90.:return 12.
    var early:=12.
    var late:=19.
    for i in 30:
        var middle:=.5*(early+late)
        if EPHEMERIS.solve(DAY,middle,at[0],at[1]).sun.y>sin(deg_to_rad(elevation)):early=middle
        else:late=middle
    return early

func run()->void:
    var cli:=OS.get_cmdline_user_args()
    var label:=cli[1] if cli.size()>1 else "new"
    if not label.is_valid_filename():quit(2);return
    base+="low_sun/"+label+"/"
    DirAccess.make_dir_recursive_absolute(base)
    scene.size=Vector2i(1280,720)
    camera.fov=50.
    var hull:=RIG.new()
    scene.add_child(hull)
    if not hull.open("B737-800",false):quit(3);return
    for key:String in VIEWS:
        var view:Array=VIEWS[key]
        var at:=[view[1],view[2],view[3]]
        geo.set_origin(at)
        var ok:=land.prepare_position(at)
        for i in 900:
            if ok!=0:break
            await process_frame
            ok=land.prepare_position(at)
        if ok<=0:push_error("Missing terrain");quit(3);return
        for elevation:float in SUNS:
            var hour:=_hour(at,elevation)
            air.setup({"weather":view[0],"weatherSeed":20,"runway":0,"hour":hour,"day":DAY,"wind_east":0.,"wind_north":0.})
            var sun:Vector3=EPHEMERIS.solve(DAY,hour,at[0],at[1]).sun
            # Every picture looks the same way, or they could not be compared.
            var low:Vector3=EPHEMERIS.solve(DAY,_hour(at,4.),at[0],at[1]).sun
            camera.position=Vector3.ZERO
            camera.rotation=Vector3(deg_to_rad(view[5]),atan2(-low.x,-low.z)-deg_to_rad(view[4]),0.)
            hull.position=camera.basis*Vector3(-7.,-5.,-52.)
            hull.rotation=Vector3(0.,camera.rotation.y+1.05,0.)
            for i in 90:
                air.city_lighting(land,geo)
                air.ground_below=land.ground_below(geo)
                air.sync(geo,i/60.)
                land.sync(geo,i/60.,air.parameters)
                port.sync(geo,air.parameters)
                city.sync(geo,air.parameters)
                await RenderingServer.frame_post_draw
            var image:=scene.get_texture().get_image()
            if image.save_png(base+"%s-%s.png"%[key,"noon" if elevation>=90. else str(elevation)])!=OK:quit(4);return
            print("%s %05.2f h  sun %.2f deg  cover %.2f, %.0f to %.0f m  direct light %.3f"%[key,hour,rad_to_deg(asin(sun.y)),
                air.local_cover,air.local_base,air.local_top,air.sun.light_energy])
    quit()
