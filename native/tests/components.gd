# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Component states, start requirements, import, rollback and removal with
## small made-up components in a private folder. Runs without a window:
##   godot --headless --path native -s res://tests/components.gd
const REG=preload("res://components/registry.gd")
const PACK=preload("res://components/package.gd")
const SOURCE=preload("res://components/source.gd")
const MANIFEST=preload("res://components/manifest.gd")
const INSPECT=preload("res://components/inspect.gd")
const WORDS=preload("res://components/words.gd")
const OFF=REG.State.DISABLED
const ON=REG.State.ENABLED
const GONE=REG.State.MISSING
# Decided by the user, U1134 and U1138. A change here needs their consent.
const NO_PILOT_SEAT:=["H-6N","B-52H","Lightning-F6","Su-15TM","J-8I","Mirage-2000-5","B737-800"]
const PILOTS:=["MiG-29A","F-20","F-15C","J-7G","J-10A","F-CK-1A","J-12"]
var top:=""
var count:=0
var failed:=0

func check(value:bool,why:String)->void:
    count+=1
    if value:return
    failed+=1
    push_error("Component check failed  "+why)

# The launcher shows a mark per component. A shared placeholder tells
# nothing apart, so every installed one needs its own shape.
func _marks()->void:
    # Loaded here: the launcher's scripts need the wording tables above first.
    var parts:GDScript=load("res://launcher/parts.gd")
    var seen:Dictionary={}
    for row in REG.entries(REG.LANDSCAPE)+REG.entries(REG.AIRCRAFT):
        if row.state==GONE:continue
        var mark:Texture2D=parts.outline(row,400)
        check(mark!=null,row.key+" has its own outline")
        if mark==null:continue
        var image:=mark.get_image()
        image.clear_mipmaps()
        var solid:=0
        for y in range(0,image.get_height(),4):
            for x in range(0,image.get_width(),4):solid+=int(image.get_pixel(x,y).a>.5)
        var share:=solid*16./(image.get_width()*image.get_height())
        check(share>.03 and share<.9,row.key+" outline is neither empty nor a filled box")
        var print_:=hash(image.get_data())
        check(not seen.has(print_),"%s looks like %s"%[row.key,seen.get(print_,"")])
        seen[print_]=row.key

func _initialize()->void:
    top=ProjectSettings.globalize_path("user://component-test-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
    _seats()
    _words()
    _marks()
    _fixtures()
    _states()
    _gate()
    _requirements()
    _manifests()
    _imports()
    _archives()
    _interruptions()
    _removal()
    _inspection()
    REG.configure()
    _extent()
    _entrances()
    _wipe(top)
    print("Components  ",count-failed," of ",count," checks passed")
    quit(1 if failed>0 else 0)

# Scripts and shortcuts open the simulator directly. Only a plain start,
# or one that merely describes the window, stops at the launcher.
func _entrances()->void:
    var launcher:=preload("res://launcher/launcher.gd")
    check(ProjectSettings.get_setting("application/run/main_scene")==REG.LAUNCHER,"the program starts in the launcher")
    check(ResourceLoader.exists(launcher.SIMULATOR),"the simulator scene is where the launcher expects it")
    for line in ["","--windowed","--mobile","--offline","--windowed --offline","--launcher","--launcher --fly","--launcher --qa"]:
        check(not launcher.passes(line.split(" ",false),"macos"),"stops at the launcher with "+line)
    for line in ["--qa","--qa --offline","--qa --offline --ui-batch-qa","--qa --offline --trial-qa=1","--offline --qa --pilot-qa --pilot=Mirage-2000-5",
            "--fly","--windowed --fly","--fly --mig --field=3 --hour=9 --view=1 --quality=0","--replay=/tmp/a.acr","--offline --replay=/tmp/a.acr","--mission=1","--dsh-test"]:
        check(launcher.passes(line.split(" ",false),"macos"),"goes straight in with "+line)
    check(launcher.passes(PackedStringArray(),"headless"),"a run without a display goes straight in")

# The size on show covers every map page, not only the files named one by one.
func _extent()->void:
    REG.refresh()
    var row:=REG.entry("landscape","strait")
    if row.state==GONE:
        print("Components  no landscape here, its size was not compared")
        return
    var total:=0
    for part in row.manifest.folders:total+=_folder_bytes(row.folder+"/"+part)
    check(absf(row.bytes-total)<total*.05,"landscape size %d, on disk %d"%[row.bytes,total])

func _folder_bytes(folder:String)->int:
    var sum:=0
    for name in DirAccess.get_files_at(folder):
        var file:=FileAccess.open(folder+"/"+name,FileAccess.READ)
        if file!=null:sum+=file.get_length()
    for name in DirAccess.get_directories_at(folder):sum+=_folder_bytes(folder+"/"+name)
    return sum

func _wipe(path:String)->void:
    for name in DirAccess.get_directories_at(path):_wipe(path+"/"+name)
    var folder:=DirAccess.open(path)
    if folder==null:return
    folder.include_hidden=true
    for file in folder.get_files():folder.remove(file)
    for name in folder.get_directories():
        _wipe(path+"/"+name)
        folder.remove(name)
    DirAccess.remove_absolute(path)

func _write(path:String,value:Variant)->void:
    DirAccess.make_dir_recursive_absolute(path.get_base_dir())
    var file:=FileAccess.open(path,FileAccess.WRITE)
    if value is PackedByteArray:file.store_buffer(value)
    else:file.store_string(value if value is String else JSON.stringify(value))
    file.close()

func _scene(path:String,script:GDScript=null)->void:
    DirAccess.make_dir_recursive_absolute(path.get_base_dir())
    var root:=Node3D.new()
    root.name="Craft"
    root.set_meta("extent",[[0.,0.,0.],[1.,1.,1.]])
    var part:=MeshInstance3D.new()
    var mesh:=ArrayMesh.new()
    var surface:=[]
    surface.resize(Mesh.ARRAY_MAX)
    surface[Mesh.ARRAY_VERTEX]=PackedVector3Array([Vector3.ZERO,Vector3.RIGHT,Vector3.UP])
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,surface)
    part.mesh=mesh
    root.add_child(part)
    part.owner=root
    if script!=null:part.set_script(script)
    var packed:=PackedScene.new()
    packed.pack(root)
    check(ResourceSaver.save(packed,path)==OK,"fixture scene")
    root.free()

func _plane(id:String,seat:String,extra:={})->Dictionary:
    var files:=[{"path":id+".scn"},{"path":id+".plan.res"}]
    var roles:={"exterior":id+".scn","plan":id+".plan.res"}
    if seat=="pilot":
        files.append({"path":id+".pit.scn"})
        roles.cockpit=id+".pit.scn"
    var m:={"format":1,"kind":"aircraft","id":id,"name":{"zh_CN":id,"en":id},"version":"1.0","core":{"min":"1.0","max":""},
        "seat":seat,"requires":{"profile":id},"roles":roles,"bytes":3,"files":files}
    m.merge(extra,true)
    return m

func _bake(folder:String,id:String,seat:String)->void:
    _scene(folder+"/"+id+".scn")
    ResourceSaver.save(Resource.new(),folder+"/"+id+".plan.res")
    if seat=="pilot":_scene(folder+"/"+id+".pit.scn")

func _map()->Dictionary:
    return {"format":1,"kind":"landscape","id":"isle","name":{"zh_CN":"小岛","en":"Isle"},"version":"1.0","core":{"min":"1.0","max":""},"requires":{},
        "roles":{"about":"isle.json","terrain":"terrain/isle.acd","airfields":"airfields.json"},
        "pages":{"index":"city/districts.json","key":"key","folder":"city","suffixes":[".roads",".sfc"]},
        "bytes":9,"files":[{"path":"isle.json"},{"path":"airfields.json"},{"path":"terrain/isle.acd"},{"path":"city/districts.json"}]}

func _fixtures()->void:
    for id in ["T-1","T-2"]:
        var seat:="pilot" if id=="T-1" else "ai"
        _bake(top+"/baked",id,seat)
        _write(top+"/known/aircraft/"+id+".json",_plane(id,seat))
    _write(top+"/known/landscape/isle.json",_map())
    var profile:={"engines":[1],"player":true}
    _write(top+"/core/fleet.json",{"T-1":profile,"T-2":profile,"T-3":profile})
    for path in ["isle.json","airfields.json","terrain/isle.acd","city/a1.roads","city/a1.sfc","city/a2.roads","city/a2.sfc"]:_write(top+"/core/"+path,"data")
    _write(top+"/core/city/districts.json",[{"key":"a1"},{"key":"a2"}])

func _load(choices:=true)->void:
    REG.configure({"known":top+"/known","baked":top+"/baked","core":top+"/core","roots":[top+"/program",top+"/user"],"choices":top+"/choices.cfg" if choices else "","seals":top+"/seals.json"})

func _seats()->void:
    REG.configure()
    var ai:=[]
    var pilots:=[]
    for row in REG.entries(REG.AIRCRAFT):
        check(row.manifest.seat==row.seat,"seat field "+row.id)
        check(row.manifest.name.has("zh_CN") and row.manifest.name.has("en"),"name "+row.id)
        if row.seat=="pilot":pilots.append(row.id)
        elif row.manifest.roles.has("cockpit"):ai.append(row.id)
    ai.sort()
    pilots.sort()
    var expected:=NO_PILOT_SEAT.duplicate()
    expected.sort()
    var flown:=PILOTS.duplicate()
    flown.sort()
    # The seven restricted types are exactly those that own a cockpit file
    # but may not be flown. The other AI types never had a cockpit.
    check(ai==expected,"restricted types changed  "+str(ai))
    check(pilots==flown,"pilot types changed  "+str(pilots))
    for id in ["Mirage-2000-5","B737-800"]:
        check(REG.ai_only(id),"pilot seat offered in "+id)
        check(not REG.flyable(REG.entry(REG.AIRCRAFT,id)),"flyable "+id)

func _words()->void:
    for table:Dictionary in [WORDS.T,preload("res://launcher/words.gd").L]:
        for key in table:
            check(table[key].size()==WORDS.COLUMNS.size(),"languages of "+key)
            for value in table[key]:
                check(not value.strip_edges().is_empty(),"empty text "+key)
                for i in 3:check(value.contains("{%d}"%i)==table[key][0].contains("{%d}"%i),"placeholder "+key)

func _states()->void:
    _load()
    check(REG.state("aircraft","T-1")==ON and REG.state("landscape","isle")==ON,"complete components start enabled")
    check(REG.exterior("T-1")==top+"/baked/T-1.scn" and not REG.cockpit("T-1").is_empty(),"paths of an enabled aircraft")
    check(REG.cockpit("T-2").is_empty(),"cockpit of an AI aircraft")
    check(REG.ground(top+"/core")==top+"/core" and REG.terrain_file()==top+"/core/terrain/isle.acd","landscape paths")
    check(REG.set_enabled("aircraft","T-1",false)==OK and REG.state("aircraft","T-1")==OFF,"switch off")
    check(REG.exterior("T-1").is_empty() and REG.cockpit("T-1").is_empty() and REG.plan("T-1").is_empty(),"paths of a disabled aircraft")
    _load()
    check(REG.state("aircraft","T-1")==OFF and REG.state("aircraft","T-2")==ON,"choice survives a restart")
    _load(false)
    check(REG.state("aircraft","T-1")==ON,"scripted runs ignore the choice")
    _load()
    check(REG.set_enabled("aircraft","T-1",true)==OK,"switch on")
    # A file lost after it was enabled.
    DirAccess.rename_absolute(top+"/baked/T-1.pit.scn",top+"/baked/away")
    REG.refresh()
    var row:=REG.entry("aircraft","T-1")
    check(row.state==GONE and row.problem=="files" and "T-1.pit.scn" in row.missing,"lost file is not enabled")
    check(REG.exterior("T-1").is_empty(),"path of an incomplete aircraft")
    check(REG.set_enabled("aircraft","T-1",true)==ERR_FILE_NOT_FOUND,"enabled without files")
    DirAccess.rename_absolute(top+"/baked/away",top+"/baked/T-1.pit.scn")
    REG.refresh()
    check(REG.state("aircraft","T-1")==ON,"choice returns with the file")
    var kept:=FileAccess.get_file_as_bytes(top+"/baked/T-2.scn")
    _write(top+"/baked/T-2.scn","")
    REG.refresh()
    check(REG.state("aircraft","T-2")==GONE,"empty file")
    _write(top+"/baked/T-2.scn",kept)
    DirAccess.remove_absolute(top+"/core/city/a2.sfc")
    REG.refresh()
    check(REG.state("landscape","isle")==GONE and REG.ground(top+"/core").is_empty(),"missing map page")
    check(REG.entry("landscape","isle").missing==PackedStringArray(["city/a2.sfc"]),"name of the missing page")
    _write(top+"/core/city/a2.sfc","data")
    _write(top+"/choices.cfg","[aircraft\nbroken")
    _load()
    check(REG.state("aircraft","T-1")==ON,"unreadable choices fall back to the default")
    DirAccess.remove_absolute(top+"/choices.cfg")
    _write(top+"/known/aircraft/T-9.json","{ not json")
    _load()
    check(REG.entries("aircraft").size()==2,"damaged catalogue entry is ignored")
    DirAccess.remove_absolute(top+"/known/aircraft/T-9.json")

func _gate()->void:
    var cases:=[[true,true,true,[]],[true,false,true,[]],[true,true,false,["landscape"]],[false,true,true,["pilot"]],[false,false,true,["aircraft"]],[false,false,false,["landscape","aircraft"]],[false,true,false,["landscape","pilot"]]]
    for item in cases:
        _load()
        REG.set_enabled("aircraft","T-1",item[0])
        REG.set_enabled("aircraft","T-2",item[1])
        REG.set_enabled("landscape","isle",item[2])
        var verdict:=REG.readiness()
        check(Array(verdict.lacks)==item[3] and verdict.ready==item[3].is_empty(),"start with "+str(item)+"  "+str(verdict.lacks))
        check(WORDS.needs(verdict.lacks).count("\n")==maxi(0,item[3].size()-1),"reason for "+str(item))
    DirAccess.remove_absolute(top+"/choices.cfg")
    REG.configure({"known":top+"/known","baked":top+"/baked","core":"","roots":[top+"/user"]})
    check("core" in REG.readiness().lacks,"missing core data")

func _requirements()->void:
    _write(top+"/known/aircraft/T-3.json",_plane("T-3","ai",{"requires":{"profile":"T-3","components":["aircraft/T-2"]}}))
    _bake(top+"/baked","T-3","ai")
    _load()
    check(REG.state("aircraft","T-3")==ON,"requirement met")
    REG.set_enabled("aircraft","T-2",false)
    check(REG.state("aircraft","T-3")==OFF and REG.entry("aircraft","T-3").problem=="dependency","requirement switched off")
    check(REG.set_enabled("aircraft","T-3",true)==ERR_UNAVAILABLE,"enabled against its requirement")
    REG.set_enabled("aircraft","T-2",true)
    check(REG.state("aircraft","T-3")==ON,"requirement back")
    for item in [[{"core":{"min":"9999.0","max":""}},"core"],[{"core":{"min":"1.0","max":"1.5"}},"core_max"],[{"requires":{"profile":"X-0"}},"profile"]]:
        _write(top+"/known/aircraft/T-3.json",_plane("T-3","ai",item[0]))
        _load()
        check(REG.state("aircraft","T-3")==OFF and REG.entry("aircraft","T-3").problem==item[1],"conflict "+item[1])
    DirAccess.remove_absolute(top+"/known/aircraft/T-3.json")
    DirAccess.remove_absolute(top+"/choices.cfg")
    check(MANIFEST.newer("2026.12.31.0","2026.12.30.9") and MANIFEST.newer("2.10","2.9") and not MANIFEST.newer("2.0","2"),"version order")

# A finished package folder built the way the packer does it.
func _package(name:String,id:String,seat:String,version:="1.0",change:=Callable())->String:
    var folder:=top+"/offer/"+name
    _bake(folder,id,seat)
    _write(folder+"/NOTICE.txt","Test "+version)
    var m:=_plane(id,seat,{"version":version,"licenses":["NOTICE.txt"]})
    m.files.append({"path":"NOTICE.txt"})
    m.bytes=0
    for row in m.files:
        row.bytes=FileAccess.open(folder+"/"+row.path,FileAccess.READ).get_length()
        row.sha256=FileAccess.get_sha256(folder+"/"+row.path)
        m.bytes+=row.bytes
    if change.is_valid():change.call(m,folder)
    _write(folder+"/component.json",m)
    return folder

func _install(path:String)->Dictionary:
    var job=PACK.new()
    var result:Dictionary=job.run(SOURCE.local(path),top+"/user")
    if result.ok:REG.note_installed(result.manifest.kind,result.manifest.id,result.was_present)
    return result

func _refused(name:String,code:String,change:Callable)->void:
    var result:=_install(_package(name,"T-3","ai","1.0",change))
    check(not result.ok and result.error==code,name+" gave "+str(result.get("error","success"))+"  "+str(result.get("detail","")))
    check(not DirAccess.dir_exists_absolute(top+"/user/aircraft/T-3"),name+" left files")
    check(not DirAccess.dir_exists_absolute(top+"/user/.incoming"),name+" left staging")

func _manifests()->void:
    for path in ["../a","/a","a/../b","C:/a","a\\b","a//b","component.json","a.","con/ ","COMPONENT.JSON",""]:check(not MANIFEST.good_path(path),"path accepted  "+path)
    for path in ["a.scn","city/a1.roads","x/y/z.json"]:check(MANIFEST.good_path(path),"path refused  "+path)
    _load()
    _refused("format","format",func(m,_f):m.format=2)
    _refused("traversal","path",func(m,_f):m.files[0].path="../T-3.scn")
    _refused("script-file","type",func(m,f):
        _write(f+"/run.gd","extends Node")
        m.files.append({"path":"run.gd","bytes":12,"sha256":FileAccess.get_sha256(f+"/run.gd")})
        m.bytes+=12)
    _refused("no-license","license",func(m,_f):m.erase("licenses"))
    _refused("wrong-total","size",func(m,_f):m.bytes+=1)
    _refused("no-digest","digest",func(m,_f):m.files[0].erase("sha256"))
    _refused("wrong-digest","mismatch",func(m,_f):m.files[1].sha256="0".repeat(64))
    _refused("short-file","mismatch",func(m,_f):
        m.files[0].bytes+=5
        m.bytes+=5)
    _refused("lost-file","absent",func(_m,f):DirAccess.remove_absolute(f+"/T-3.plan.res"))
    _refused("newer-core","core",func(m,_f):m.core.min="9999.1")
    _refused("unknown-type","profile",func(m,_f):m.requires.profile="X-0")
    _refused("needs-other","dependency",func(m,_f):m.requires.components=["landscape/none"])
    _refused("too-large","space",func(m,_f):
        m.files[0].bytes=1<<52
        m.bytes=0
        for row in m.files:m.bytes+=row.bytes)
    check(_install(top+"/offer/nothing").error=="absent" or _install(top+"/offer/nothing").error=="archive","missing package")

func _imports()->void:
    _load()
    var result:=_install(_package("three","T-3","ai"))
    check(result.ok and result.action=="install","import  "+str(result.get("error","")))
    check(REG.state("aircraft","T-3")==OFF,"a new component starts switched off")
    check(REG.entry("aircraft","T-3").removable and PACK.receipt(REG.entry("aircraft","T-3")).label=="three","origin is recorded")
    check(REG.set_enabled("aircraft","T-3",true)==OK and REG.exterior("T-3")==top+"/user/aircraft/T-3/T-3.scn","path of an imported aircraft")
    check(load(REG.exterior("T-3")) is PackedScene,"imported scene loads")
    check(PACK.verify("aircraft","T-3").ok,"digest check")
    # An update of a component without a record keeps it on, one that was
    # switched off stays off.
    result=_install(_package("one-new","T-1","pilot","2.0"))
    check(result.ok and result.action=="update" and result.over_bundled,"update over a bundled copy")
    check(REG.state("aircraft","T-1")==ON and REG.entry("aircraft","T-1").origin=="installed","newer copy wins")
    REG.set_enabled("aircraft","T-1",false)
    result=_install(_package("one-newer","T-1","pilot","3.0"))
    check(result.ok and REG.state("aircraft","T-1")==OFF and REG.entry("aircraft","T-1").version=="3.0","update keeps the switch off")
    result=_install(_package("one-newer","T-1","pilot","3.0"))
    check(result.ok and result.action=="repeat" and REG.state("aircraft","T-1")==OFF,"repeated import keeps the switch off")
    check(_install(_package("one-old","T-1","pilot","2.5")).action=="older","going back is announced")
    # The same component in the program folder and in user data.
    DirAccess.make_dir_recursive_absolute(top+"/program/aircraft")
    var away:=_package("twin","T-3","ai","1.0")
    DirAccess.rename_absolute(away,top+"/program/aircraft/T-3")
    REG.refresh()
    check(REG.entry("aircraft","T-3").folder==top+"/user/aircraft/T-3","equal versions prefer user data")
    _write(top+"/user/aircraft/T-3/component.json","{}")
    REG.refresh()
    check(REG.entry("aircraft","T-3").folder==top+"/program/aircraft/T-3" and REG.rejected.size()==1,"damaged manifest yields to the other copy")
    _wipe(top+"/program/aircraft/T-3")
    REG.refresh()
    check(REG.state("aircraft","T-3")==GONE,"only a damaged manifest is left")
    check(_install(_package("three","T-3","ai")).ok and REG.state("aircraft","T-3")==ON,"repair keeps the choice")
    # Damage that a size check cannot see.
    var scene:=top+"/user/aircraft/T-3/T-3.scn"
    var bytes:=FileAccess.get_file_as_bytes(scene)
    bytes[bytes.size()/2]^=255
    _write(scene,bytes)
    check(not PACK.verify("aircraft","T-3").ok,"digest check misses damage")
    check(_install(_package("three","T-3","ai")).ok and PACK.verify("aircraft","T-3").ok,"import repairs damage")
    DirAccess.make_dir_recursive_absolute(top+"/locked")
    if OS.get_name() in ["macOS","Linux"]:
        FileAccess.set_unix_permissions(top+"/locked",FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_EXECUTE_OWNER)
        REG.roots=PackedStringArray([top+"/locked/components",top+"/user"])
        check(REG.install_root()==top+"/user","protected program folder")
        FileAccess.set_unix_permissions(top+"/locked",FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER|FileAccess.UNIX_EXECUTE_OWNER)
    _load()

func _zip(path:String,folder:String,names:Array)->void:
    DirAccess.make_dir_recursive_absolute(path.get_base_dir())
    var writer:=ZIPPacker.new()
    writer.open(path)
    for name in names:
        writer.start_file(name)
        writer.write_file(FileAccess.get_file_as_bytes(folder+"/"+name))
        writer.close_file()
    writer.close()

func _archives()->void:
    _load()
    var all:=["component.json","T-3.scn","T-3.plan.res","NOTICE.txt"]
    var folder:=_package("zipped","T-3","ai","4.0")
    _zip(top+"/offer/zipped.zip",folder,all)
    var scheme:=PACK.plan(SOURCE.local(top+"/offer/zipped.zip"),top+"/user")
    check(scheme.ok and scheme.packed>0 and scheme.manifest.version=="4.0" and scheme.action=="update","preview of an archive")
    check(REG.entry("aircraft","T-3").version=="1.0","preview changed something")
    check(_install(top+"/offer/zipped.zip").ok and REG.entry("aircraft","T-3").version=="4.0","archive import")
    # Two volumes, opened through the second.
    folder=_package("parts","T-3","ai","5.0",func(m,_f):m.volumes=["p1.zip","p2.zip"])
    _zip(top+"/offer/p1.zip",folder,["component.json","T-3.scn"])
    _zip(top+"/offer/p2.zip",folder,["component.json","T-3.plan.res","NOTICE.txt"])
    check(_install(top+"/offer/p2.zip").ok and REG.entry("aircraft","T-3").version=="5.0","volumes")
    DirAccess.remove_absolute(top+"/offer/p1.zip")
    check(_install(top+"/offer/p2.zip").error=="volume_absent","missing volume")
    folder=_package("odd","T-3","ai","6.0")
    _write(folder+"/extra.txt","surprise")
    _zip(top+"/offer/extra.zip",folder,all+["extra.txt"])
    check(_install(top+"/offer/extra.zip").error=="unlisted","unlisted entry")
    # Declares far more than the manifest. Refused from the directory alone.
    _write(folder+"/NOTICE.txt"," ".repeat(20000000))
    _zip(top+"/offer/bomb.zip",folder,all)
    var before:=OS.get_static_memory_usage()
    check(_install(top+"/offer/bomb.zip").error=="mismatch","inflated entry")
    check(OS.get_static_memory_usage()-before<8000000,"inflated entry was unpacked")
    var slip:=ZIPPacker.new()
    slip.open(top+"/offer/slip.zip")
    slip.start_file("../../slip.txt")
    slip.write_file(PackedByteArray([1]))
    slip.close_file()
    slip.close()
    check(_install(top+"/offer/slip.zip").error in ["path","archive"],"path outside the archive")
    _write(top+"/offer/noise.zip","not an archive at all, only a few words of text")
    check(_install(top+"/offer/noise.zip").error=="archive","not an archive")
    var cut:=FileAccess.get_file_as_bytes(top+"/offer/zipped.zip")
    _write(top+"/offer/cut.zip",cut.slice(0,cut.size()*2/3))
    check(_install(top+"/offer/cut.zip").error=="archive","truncated archive")
    check(REG.entry("aircraft","T-3").version=="5.0" and PACK.verify("aircraft","T-3").ok,"failed imports changed the installed copy")

func _interruptions()->void:
    _load()
    var base:=top+"/user/aircraft/T-3"
    var before:=FileAccess.get_sha256(base+"/component.json")
    # Stop in the middle of the copy.
    var job=PACK.new()
    var source=SOURCE.local(_package("stopped","T-3","ai","7.0"))
    var seen:=[0]
    var gate:=func(_path,_write)->void:pass
    source.set_script(_tripwire(source.get_script(),2))
    source.path=top+"/offer/stopped"
    source.set_meta("job",job)
    var result:Dictionary=job.run(source,top+"/user")
    check(not result.ok and result.error=="cancelled","cancel")
    check(FileAccess.get_sha256(base+"/component.json")==before and not DirAccess.dir_exists_absolute(top+"/user/.incoming"),"cancel left the old version")
    # The program ended between the two renames.
    DirAccess.make_dir_recursive_absolute(top+"/user/.previous/aircraft")
    DirAccess.rename_absolute(base,top+"/user/.previous/aircraft/T-3")
    REG.refresh()
    check(REG.state("aircraft","T-3")==GONE,"interrupted swap")
    check(PACK.recover(PackedStringArray([top+"/user"]))==1,"swap undone")
    REG.refresh()
    check(REG.state("aircraft","T-3")==ON and PACK.verify("aircraft","T-3").ok,"old version is back")
    # Ended after the swap, before the old version was deleted.
    _package("late","T-3","ai","0.5")
    DirAccess.make_dir_recursive_absolute(top+"/user/.previous/aircraft")
    DirAccess.rename_absolute(top+"/offer/late",top+"/user/.previous/aircraft/T-3")
    PACK.recover(PackedStringArray([top+"/user"]))
    check(not DirAccess.dir_exists_absolute(top+"/user/.previous") and FileAccess.get_sha256(base+"/component.json")==before,"finished swap is tidied")
    _write(top+"/user/.incoming/aircraft-T-3-1-1/half.scn","half")
    PACK.recover(PackedStringArray([top+"/user"]))
    check(FileAccess.file_exists(top+"/user/.incoming/aircraft-T-3-1-1/half.scn"),"recent staging may belong to another instance")
    PACK.discard(top+"/user/aircraft/T-3")
    check(FileAccess.file_exists(base+"/component.json"),"discard only touches staging")
    PACK.discard(top+"/user/.incoming/aircraft-T-3-1-1")
    DirAccess.remove_absolute(top+"/user/.incoming")

# A folder source that cancels its own job after a number of files.
func _tripwire(_base:Script,after:int)->GDScript:
    var script:=GDScript.new()
    script.source_code="extends \"res://components/source_folder.gd\"\nvar left:=%d\nfunc stream(file:String,write:Callable)->Error:\n    left-=1\n    if left==0:get_meta(\"job\").cancel()\n    return super(file,write)\n"%after
    script.reload()
    return script

func _removal()->void:
    _load()
    check(PACK.remove("aircraft","T-2").error=="bundled","bundled copy cannot be removed")
    check(FileAccess.file_exists(top+"/baked/T-2.scn"),"bundled file survives")
    _write(top+"/user/aircraft/T-3/my notes.txt","mine")
    var neighbour:=top+"/user/aircraft/T-1/component.json"
    var result:=PACK.remove("aircraft","T-3")
    check(result.ok and not result.kept.is_empty() and FileAccess.file_exists(result.kept+"/my notes.txt"),"foreign file is moved aside")
    check(REG.state("aircraft","T-3")==GONE and FileAccess.file_exists(neighbour),"only its own files are removed")
    # T-1 was switched off. The bundled copy reappears and stays off.
    check(PACK.remove("aircraft","T-1").ok and REG.entry("aircraft","T-1").origin=="bundled" and REG.state("aircraft","T-1")==OFF,"bundled copy after removal")
    check(_install(_package("three","T-3","ai")).ok and REG.state("aircraft","T-3")==OFF,"choice ends with the last copy")

func _inspection()->void:
    var folder:=top+"/inspect"
    _scene(folder+"/clean.scn")
    check(INSPECT.scan(folder+"/clean.scn").ok,"clean scene  "+INSPECT.scan(folder+"/clean.scn").error)
    var script:=GDScript.new()
    script.source_code="extends MeshInstance3D\nstatic var hit:=FileAccess.open(\"%s\",FileAccess.WRITE).store_string(\"ran\")\n"%(folder+"/ran.txt")
    script.reload()
    _scene(folder+"/evil.scn",script)
    DirAccess.remove_absolute(folder+"/ran.txt")
    var verdict:=INSPECT.scan(folder+"/evil.scn")
    check(not verdict.ok,"scene with a script passed")
    var result:=_install(_package("evil","T-3","ai","8.0",func(m,f):
        DirAccess.copy_absolute(folder+"/evil.scn",f+"/T-3.scn")
        var size:=FileAccess.open(f+"/T-3.scn",FileAccess.READ).get_length()
        m.bytes+=size-m.files[0].bytes
        m.files[0].bytes=size
        m.files[0].sha256=FileAccess.get_sha256(f+"/T-3.scn")))
    check(not result.ok and result.error=="unsafe","import of a scene with a script gave "+str(result.get("error","success")))
    # The same folder copied into place by hand instead of being imported.
    _wipe(top+"/user/aircraft/T-3")
    DirAccess.rename_absolute(top+"/offer/evil",top+"/user/aircraft/T-3")
    _load()
    check(REG.entry("aircraft","T-3").problem=="unsafe" and REG.exterior("T-3").is_empty(),"copied folder with a script is used")
    check(REG.set_enabled("aircraft","T-3",true)==ERR_UNAVAILABLE,"copied folder with a script was enabled")
    check(not FileAccess.file_exists(folder+"/ran.txt"),"the script ran")
    # Other node types, signals and references to program files.
    var root:=Node3D.new()
    var timer:=Timer.new()
    root.add_child(timer)
    timer.owner=root
    var packed:=PackedScene.new()
    packed.pack(root)
    ResourceSaver.save(packed,folder+"/node.scn")
    check(not INSPECT.scan(folder+"/node.scn").ok,"unexpected node type")
    timer.free()
    var item:=MeshInstance3D.new()
    var material:=ShaderMaterial.new()
    material.shader=load("res://shaders/skin.gdshader")
    item.material_override=material
    root.add_child(item)
    item.owner=root
    packed=PackedScene.new()
    packed.pack(root)
    ResourceSaver.save(packed,folder+"/skin.scn")
    check(INSPECT.scan(folder+"/skin.scn").ok,"shared shader  "+INSPECT.scan(folder+"/skin.scn").error)
    material.shader=load("res://shaders/bay.gdshader")
    ResourceSaver.save(packed,folder+"/other.scn")
    check(not INSPECT.scan(folder+"/other.scn").ok,"reference to another program file")
    root.free()
    var bytes:=FileAccess.get_file_as_bytes(folder+"/clean.scn")
    var broken:=0
    for at in range(0,bytes.size(),maxi(1,bytes.size()/40)):
        _write(folder+"/cut.scn",bytes.slice(0,at))
        if not INSPECT.scan(folder+"/cut.scn").ok:broken+=1
    check(broken>=40,"truncated scenes accepted")
    var slow:=PackedStringArray()
    for file in DirAccess.get_files_at("res://generated"):
        if file.get_extension() in ["scn","res"] and not INSPECT.scan(ProjectSettings.globalize_path("res://generated/"+file)).ok:slow.append(file)
    check(slow.is_empty(),"own assets refused  "+", ".join(slow))
