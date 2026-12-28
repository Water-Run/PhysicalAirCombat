# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run under an isolated user data directory. No live player's recent list
## is loaded or written by this test.
const GALLERY=preload("res://flight_gallery.gd")
const ALBUM=preload("res://flight_album.gd")
const SCREEN=preload("res://loading.gd")
const C=preload("res://carbon.gd")
var failures:=0
var checks:=0
var catalog:Array=[]
var folder:=ProjectSettings.globalize_path("res://../build/pictures/album/")
var game:=GALLERY.new()

func check(ok:bool,what:String)->void:
    checks+=1
    if not ok:
        failures+=1
        if failures<10:push_error(what)

func _initialize()->void:
    catalog=JSON.parse_string(FileAccess.get_file_as_string("res://../data/airfields.json"))
    game.rng.seed=14773
    call_deferred("run")

func conditions()->void:
    var frame:={"own":{"id":"MiG-29A","position":[26.002,119.30,1400.],
                 "mounts":[[5,0],[6,3],[4,2],[7,1],[0,0],[8,4]],"centerTank":18},
        "peers":[{"id":"F-15C","position":[24.53,118.13,1.],"wingTanks":[17,17],"mounts":[[3,0]]}],
        "objects":[{"type":14}]}
    var s:=game.subjects(frame,catalog[0])
    for name_ in ["air:MiG-29A","air:F-15C","map:fuzhou","field:YIXU","store:5","store:7","store:18",
            "MiG-29A:5","store:17","store:3","store:14"]:
        check(s.has(name_),"Missing "+name_)
    for name_ in ["map:xiamen","field:ZSAM","store:4","store:6","store:8","store:0","air:J-12"]:
        check(not s.has(name_),"Leaked "+name_)
    frame.own.position=[24.5346,118.115,14.]
    s=game.subjects(frame,catalog[0])
    check(s.has("map:xiamen") and not s.has("map:fuzhou") and not s.has("field:YIXU"),"Used menu geography")
    frame.own.position=[23.09,120.58,490.]
    s=game.subjects(frame,catalog[0])
    for label in s:check(not str(label).begins_with("field:") and not str(label).begins_with("map:"),"Unreviewed city")
    frame.own.erase("position")
    s=game.subjects(frame,catalog[0])
    check(not s.has("map:fuzhou") and not s.has("field:YIXU"),"Invented missing position")
    check(game.eligible([{"subject":"air:F-15C","requires":"F-15C:5"}],s).is_empty(),"Paired with wrong carrier")
    check(game.phase(20620,12.,26.,119.)==2 and game.phase(20620,0.,26.,119.)==0,"Noon vs night")
    check(game.draw([]).is_empty(),"Empty collection")
    game.light=0
    game.weather=4
    var wet:={"id":"test-rain","day":20620,"hour":23.,"weather":4,"lat":26.,"lon":119.}
    var clear:={"id":"test-sun","day":20620,"hour":12.,"weather":0,"lat":26.,"lon":119.}
    check(game._fit(wet)>game._fit(clear),"Ignored weather and sunlight")
    game.light=-1

func shuffle_test()->void:
    for count in [1,2,3,4,5,8,15,31]:
        var matches:Array=[]
        var sampler:=GALLERY.new()
        sampler.rng.seed=42+count
        for i in count:matches.append({"id":str(i),"subject":str(i%3),"scene":str(i)})
        var last:=""
        for round_ in 32:
            var unique:Dictionary={}
            for i in count:
                var p:=sampler.draw(matches)
                check(not unique.has(p.id),"Repeated before cycle ended")
                check(p.id!=last or count==1,"Repeated across cycle boundary")
                unique[p.id]=true
                sampler.remember(p)
                last=p.id
            check(unique.size()==count,"Incomplete cycle")
    var first:=GALLERY.new()
    var path:="user://qa-album.cfg"
    var still:=ALBUM.PHOTOS.front() as Dictionary
    first.remember(still)
    check(first.save(path)==OK,"No history")
    var other:=GALLERY.new()
    other.restore(path)
    check(other.draw(ALBUM.PHOTOS).id!=still.id and other.last_subject==still.subject,"Forgot picture on restart")
    DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func run()->void:
    conditions()
    shuffle_test()
    var counts:Dictionary={}
    var pictures:Dictionary={}
    for img in ALBUM.PHOTOS:
        var key:String=img.subject
        counts[key]=counts.get(key,0)+1
        if not pictures.has(key):pictures[key]=img
        var path:="res://gallery/"+str(img.id)+".webp"
        var tex:=load(path) as Texture2D
        check(tex!=null and tex.get_width()>=1600 and tex.get_height()>=900,"Unavailable or small "+path)
        check(img.focus.x>=0. and img.focus.x<=1. and img.focus.y>=0. and img.focus.y<=1.,"Crop centre")
    if "--full" in OS.get_cmdline_user_args():
        var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://../data/fleet.json"))
        for id in data:
            if id=="F-5E" or not ResourceLoader.exists("res://generated/"+id+".scn"):continue
            check(int(counts.get("air:"+id,0))>=4,"Missing flight scenes for "+str(id))
    if DisplayServer.get_name()!="headless":
        DirAccess.make_dir_recursive_absolute(folder)
        var viewport:=SubViewport.new()
        root.add_child(viewport)
        viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
        var page:=SCREEN.new()
        page.theme=C.theme()
        viewport.add_child(page)
        for light in [true,false]:
            C.apply_palette(light,3 if light else 0)
            for dims in [Vector2i(1600,1000),Vector2i(1112,620),Vector2i(1600,668)]:
                viewport.size=dims
                page.size=dims
                for key in ["brand","air:MiG-29A","air:J-8I","air:Tu-154","field:YIXU","map:fuzhou","store:5"]:
                    var p:Dictionary={}
                    if key!="brand":
                        if not pictures.has(key):continue
                        p=pictures[key].duplicate()
                        p.title=GALLERY.title(p,catalog[0],2)
                        p.image=load("res://gallery/"+str(p.id)+".webp")
                    page.open(p,"福州义序   /   08", "正在装载机场和地景",6)
                    page.advance(3,"正在装载机场和地景")
                    var file:="%s-%d-%s.png"%["light" if light else "dark",dims.y,key.replace(":","-")]
                    await RenderingServer.frame_post_draw
                    await RenderingServer.frame_post_draw
                    check(viewport.get_texture().get_image().save_png(folder+file)==OK,"Cannot save "+file)
        viewport.free()
    print("Gallery ",ALBUM.PHOTOS.size()," photographs  ",checks," checks  ",failures," errors")
    quit(int(failures>0))
