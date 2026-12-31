# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Every cockpit display page drawn from one flight state, without a cockpit.
## The pictures go beside photographs of the real panels. The checks look for
## strokes outside a cell and for attitude that stays after the gyro fails.
const SCREENS=preload("res://screens.gd")
const SPECIAL:={"B737-800":"res://ng_displays.gd","H-6N":"res://badger_displays.gd","Mirage-2000-5":"res://mirage_displays.gd"}
const TYPES:=["B737-800","F-20","F-15C","F-CK-1A","J-10A","J-7G","J-8I","J-12","Lightning-F6","Su-15TM","MiG-29A","H-6N","Mirage-2000-5"]
const CAPACITY:={"J-10A":3860.,"H-6N":39200.}
const TWINS:=["B737-800","F-15C","F-CK-1A","J-8I","J-12","Lightning-F6","Su-15TM","MiG-29A","H-6N"]
var failed:=false
var folder:=""

func check(ok:bool,why:String)->void:
    if not ok:
        failed=true
        print("FAILED ",why)

func _initialize()->void:call_deferred("_run")

func state(type:String,change:Dictionary={})->Dictionary:
    var engines:=[]
    for i in 2 if type in TWINS else 1:
        engines.append({"n1":86.4-i,"n2":92.6-i,"egt":642.-8.*i,"oil":46.+i,"flow":1890.+40.*i,"fire":0.,"run":true,
            "thrust":23000.,"health":1.,"nozzle":.18})
    var s:={"id":type,"time":4212.,"powered":true,"generator":true,"gyroReady":true,"airData":true,"gyroSpeed":1.,
        "roll":-18.,"pitch":6.,"heading":137.,"bearing":151.,"range":61500.,"cas":141.,"tas":196.,"altitude":3240.,"agl":640.,
        "mach":.585,"climb":7.4,"alpha":4.1,"beta":1.2,"nz":1.05,"fuel":1840.,"volts":28.2,"pressure":[.97,.96],
        "lowFuel":false,"parking":false,"brake":0.,"stalls":false,"overload":false,"level":false,"approach":false,
        "radar":false,"mode":1,"tracks":[],"cursor":[0.,0.],"scanAngle":0.,"targetHeight":3400.,"targetSpeed":190.,"wp":2,"tempC":-6.,
        "warning":false,"engines":engines,"electrical":{"loadW":4100.},"wind":[6.,-9.,0.],
        "tanks":[{"kg":3100.},{"kg":3060.},{"kg":5200.}]}
    if type=="B737-800":s.standbyGyro={"roll":s.roll,"pitch":s.pitch,"valid":true,"mounted":true};s.fuel=11360.
    s.merge(change,true)
    if type=="B737-800" and (change.has("roll") or change.has("pitch")):
        s.standbyGyro={"roll":s.roll,"pitch":s.pitch,"valid":true,"mounted":true}
    return s

func picture(type:String,s:Dictionary)->Image:
    var sheet:=SubViewport.new()
    sheet.size=Vector2i(1024,1536)
    sheet.disable_3d=true
    sheet.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(sheet)
    var page:Control=(load(SPECIAL[type]) if SPECIAL.has(type) else SCREENS).new()
    page.russian=type in ["MiG-29A","Su-15TM"]
    page.chinese=type in ["J-7G","J-10A","J-12","J-8I","H-6N"]
    page.paired_metric=type=="H-6N"
    page.metric=type in ["MiG-29A","J-7G","J-10A","J-12","J-8I","H-6N","Su-15TM"]
    if CAPACITY.has(type):page.metric_fuel_scale_kg=CAPACITY[type]
    page.size=Vector2(sheet.size)
    sheet.add_child(page)
    page.s=s
    page.p={"id":type,"velocity":[122.,7.4,145.],"gear":0.,"surfaces":[0.,0.,0.,0.,0.,0.],"mounts":[],"motors":[[.86,.12,0.],[.85,.12,0.]],"end":0}
    page.queue_redraw()
    for i in 3:await process_frame
    await RenderingServer.frame_post_draw
    var image:=sheet.get_texture().get_image()
    sheet.queue_free()
    return image

func changed(a:Image,b:Image,area:Rect2i)->int:
    var count:=0
    for y in range(area.position.y,area.end.y,2):for x in range(area.position.x,area.end.x,2):
        var u:=a.get_pixel(x,y)
        var v:=b.get_pixel(x,y)
        if absf(u.r-v.r)+absf(u.g-v.g)+absf(u.b-v.b)>.15:count+=1
    return count

func _run()->void:
    if DisplayServer.get_name()=="headless":
        print("display sheets need a renderer")
        quit(2)
        return
    var words:=OS.get_cmdline_user_args()
    folder=words[0] if words.size() else "user://"
    DirAccess.make_dir_recursive_absolute(folder)
    var cell:=Rect2i(0,0,512,512)
    for type in TYPES:
        var normal:Image=await picture(type,state(type))
        normal.save_png(folder.path_join(type+".png"))
        for extreme in [[0.,89.],[0.,-89.],[180.,0.],[75.,40.],[-120.,-55.]]:
            var turned:Image=await picture(type,state(type,{"roll":extreme[0],"pitch":extreme[1]}))
            turned.save_png(folder.path_join("%s_%d_%d.png"%[type,extreme[0],extreme[1]]))
            # Attitude may only move strokes inside its own cell. The Mirage
            # repeats it on the raised centre screen.
            if type!="B737-800":check(changed(normal,turned,Rect2i(512,0,512,512))<6,type+" attitude leaves its cell "+str(extreme))
            check(changed(normal,turned,cell)>900,type+" attitude does not move "+str(extreme))
        # A failed gyro must not look like a valid one.
        var lost:=state(type,{"gyroReady":false,"gyroSpeed":.2})
        if type=="B737-800":lost.standbyGyro.valid=false
        var dead:Image=await picture(type,lost)
        dead.save_png(folder.path_join(type+"_gyro.png"))
        check(changed(normal,dead,cell)>300,type+" shows no attitude failure")
        # Power off leaves no lit page.
        var dark:Image=await picture(type,state(type,{"powered":false}))
        dark.save_png(folder.path_join(type+"_dark.png"))
    print("display sheets failed" if failed else "display sheets passed")
    quit(1 if failed else 0)
