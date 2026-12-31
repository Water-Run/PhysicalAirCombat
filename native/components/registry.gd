# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The only place that knows where an aircraft or a landscape is stored.
## State always follows the files on disk. The saved choice can switch a
## complete component off, never make an incomplete one available. No
## launcher or menu code is referenced here.
const MANIFEST=preload("res://components/manifest.gd")
const AIRCRAFT:=MANIFEST.AIRCRAFT
const LANDSCAPE:=MANIFEST.LANDSCAPE
const KNOWN:="res://components/known"
const BAKED:="res://generated"
const CHOICES:="user://components.cfg"
# Named, never loaded here. Callers may offer to go there.
const LAUNCHER:="res://launcher/launcher.tscn"
enum State { MISSING, DISABLED, ENABLED }

static var known_folder:=KNOWN
static var baked_folder:=BAKED
static var core_root:=""
static var roots:PackedStringArray=[]
static var choices_path:=""
static var choices:Dictionary={}
static var table:Dictionary={}
static var rejected:Array[Dictionary]=[]
static var profiles:Dictionary={}
static var scanned:=false
static var located:=false
# Binary resources of installed components are read once per file version.
# Someone may copy a folder here by hand and skip the import checks.
static var seals_path:="user://component-seals.json"
static var seals:Dictionary={}

# Tests supply their own folders. An empty call restores the installation.
static func configure(options:={})->void:
    known_folder=options.get("known",KNOWN)
    baked_folder=options.get("baked",BAKED)
    core_root=options.get("core","")
    located=options.has("core")
    roots=PackedStringArray(options.get("roots",[]))
    choices_path=options.get("choices","")
    seals_path=options.get("seals","user://component-seals.json")
    seals.clear()
    choices.clear()
    profiles.clear()
    scanned=false
    if not choices_path.is_empty():_load_choices()

# Until this is called every complete component is on. Scripted checks and
# offline tools thereby see the whole installation, whatever a player chose.
static func follow_choices(path:=CHOICES)->void:
    choices_path=path
    _load_choices()
    scanned=false

static func _load_choices()->void:
    choices.clear()
    if not FileAccess.file_exists(choices_path):return
    var file:=ConfigFile.new()
    if file.load(choices_path)!=OK:
        push_warning("Component choices are unreadable, using defaults")
        return
    for kind:String in MANIFEST.KINDS:
        if not file.has_section(kind):continue
        for id in file.get_section_keys(kind):
            var value:Variant=file.get_value(kind,id)
            if value is bool:choices[kind+"/"+id]=value

static func _save_choices()->Error:
    if choices_path.is_empty():return OK
    var file:=ConfigFile.new()
    for key in choices:file.set_value(key.get_slice("/",0),key.get_slice("/",1),choices[key])
    # Replace in one step. A full disk must not leave half a file behind.
    var draft:=choices_path+".new"
    var error:=file.save(draft)
    if error!=OK:return error
    return DirAccess.rename_absolute(draft,choices_path)

# The caller has already unpacked or found the core data.
static func use_core(path:String)->void:
    located=true
    if core_root==path:return
    core_root=path
    scanned=false

static func _home()->void:
    if not located:
        located=true
        if not OS.has_feature("mobile"):core_root=preload("res://installation.gd").locate()
    if roots.is_empty():
        for path in search_roots():roots.append(path)

static func search_roots()->PackedStringArray:
    var found:=PackedStringArray()
    if not OS.has_feature("editor") and not OS.has_feature("mobile"):
        var folder:=OS.get_executable_path().get_base_dir()
        for candidate in [folder+"/components",folder+"/../../../components"]:
            var path:String=str(candidate).simplify_path()
            if DirAccess.dir_exists_absolute(path) and path not in found:found.append(path)
    found.append(ProjectSettings.globalize_path("user://components"))
    return found

static func install_root()->String:
    ready()
    # Prefer the folder shipped beside the program, because a landscape
    # takes gigabytes. A protected program folder falls back to user data.
    for path in roots:
        DirAccess.make_dir_recursive_absolute(path)
        var probe:=path.path_join(".write-%d"%OS.get_process_id())
        var file:=FileAccess.open(probe,FileAccess.WRITE)
        if file==null:continue
        file.close()
        DirAccess.remove_absolute(probe)
        return path
    return ""

static func ready()->void:
    if not scanned:refresh()

static func refresh()->void:
    scanned=true
    _home()
    table.clear()
    rejected.clear()
    if profiles.is_empty() and FileAccess.file_exists(core_root+"/fleet.json"):
        var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(core_root+"/fleet.json"))
        if data is Dictionary:profiles=data
    if seals.is_empty() and FileAccess.file_exists(seals_path):
        var known:Variant=JSON.parse_string(FileAccess.get_file_as_string(seals_path))
        if known is Dictionary:seals=known
    var sealed:=seals.hash()
    var offers:Dictionary={}
    for kind:String in MANIFEST.KINDS:
        for file in DirAccess.get_files_at(known_folder+"/"+kind):
            if file.get_extension()!="json":continue
            var result:=MANIFEST.read(known_folder+"/"+kind+"/"+file,false)
            if not result.ok or result.manifest.kind!=kind or result.manifest.id!=file.get_basename():
                push_warning("Component catalogue entry rejected  "+kind+"/"+file)
                continue
            var folder:=baked_folder if kind==AIRCRAFT else core_root
            offers[kind+"/"+result.manifest.id]=[_offer(result.manifest,folder,"bundled")]
        for root in roots:
            if not DirAccess.dir_exists_absolute(root+"/"+kind):continue
            for id:String in DirAccess.get_directories_at(root+"/"+kind):
                if id.begins_with("."):continue
                var folder:=root+"/"+kind+"/"+id
                var result:=MANIFEST.read(folder+"/"+MANIFEST.FILE,true)
                if result.ok and (result.manifest.kind!=kind or result.manifest.id!=id):result=MANIFEST.failure("id",id)
                if not result.ok:
                    rejected.append({"kind":kind,"id":id,"folder":folder,"error":result.error,"detail":result.detail})
                    continue
                var key:String=kind+"/"+id
                if not offers.has(key):offers[key]=[]
                offers[key].append(_offer(result.manifest,folder,"installed"))
    for key in offers:table[key]=_settle(key,offers[key])
    for row in rejected:
        var key:String=row.kind+"/"+row.id
        if table.has(key) and table[key].state==State.MISSING:table[key].problem="manifest"
    _resolve()
    if seals.hash()!=sealed:
        var file:=FileAccess.open(seals_path,FileAccess.WRITE)
        if file!=null:file.store_string(JSON.stringify(seals))

static func _offer(m:Dictionary,folder:String,origin:String)->Dictionary:
    var absent:=PackedStringArray()
    var lacking:=PackedStringArray()
    var held:=0
    var listing:Dictionary={}
    var measured:bool=m.files.size()<=600
    var unsafe:=""
    for row in m.files:
        var there:=_present(folder,row.path,listing)
        # Thousands of map pages are checked by name on every start. Their
        # sizes and digests are read on import and by an explicit check.
        if there and (measured or row.path in m.roles.values()):
            var bytes:=_length(folder+"/"+row.path)
            held+=bytes
            if bytes<=0 or (row.has("bytes") and bytes!=int(row.bytes)):there=false
        if there and origin=="installed" and row.path.get_extension().to_lower() in ["scn","res"] and not _sealed(folder+"/"+row.path):unsafe=row.path
        if there:continue
        if row.get("optional",false):
            if not row.get("development",false):lacking.append(row.path)
        else:absent.append(row.path)
    if absent.is_empty() and m.has("pages") and origin=="bundled":absent=_pages(m.pages,folder,listing)
    return {"manifest":m,"folder":folder,"origin":origin,"missing":absent,"lacking":lacking,"unsafe":unsafe,
        "bytes":held if measured and origin=="bundled" and absent.is_empty() and not m.has("folders") else int(m.bytes)}

static func _present(folder:String,path:String,listing:Dictionary)->bool:
    var parent:=(folder+"/"+path).get_base_dir()
    if parent.begins_with("res://"):
        return ResourceLoader.exists(folder+"/"+path) or FileAccess.file_exists(folder+"/"+path)
    if not listing.has(parent):
        var names:={}
        for file in DirAccess.get_files_at(parent) if DirAccess.dir_exists_absolute(parent) else PackedStringArray():names[file]=true
        listing[parent]=names
    return listing[parent].has(path.get_file())

static func _length(path:String)->int:
    var file:=FileAccess.open(path,FileAccess.READ)
    return file.get_length() if file!=null else 0

static func _sealed(path:String)->bool:
    var mark:="%d-%d"%[_length(path),FileAccess.get_modified_time(path)]
    var known:Variant=seals.get(path)
    if not known is Array or known.size()!=2 or known[0]!=mark:
        known=[mark,preload("res://components/inspect.gd").scan(path).ok]
        seals[path]=known
    return known[1]==true

static func _pages(rule:Dictionary,folder:String,listing:Dictionary)->PackedStringArray:
    var absent:=PackedStringArray()
    var rows:Variant=JSON.parse_string(FileAccess.get_file_as_string(folder+"/"+rule.index))
    if not rows is Array or rows.is_empty():return PackedStringArray([rule.index])
    for row in rows:
        for suffix in rule.suffixes:
            var path:String=rule.folder+"/"+str(row.get(rule.key,""))+suffix
            if not _present(folder,path,listing):absent.append(path)
    return absent

static func _settle(key:String,offers:Array)->Dictionary:
    var best:Dictionary=offers[0]
    for offer in offers.slice(1):
        var complete:bool=offer.missing.is_empty()
        if complete!=best.missing.is_empty():
            if complete:best=offer
        # Order of precedence: complete, then newer, then the copy found
        # last. That is user data, program folder and the bundled files.
        elif not MANIFEST.newer(best.manifest.version,offer.manifest.version):best=offer
    var m:Dictionary=best.manifest
    var entry:={"key":key,"kind":m.kind,"id":m.id,"manifest":m,"name":m.name,"version":m.version,"bytes":best.bytes,
        "folder":best.folder,"origin":best.origin,"missing":best.missing,"lacking":best.lacking,"seat":m.get("seat",""),
        "removable":best.origin=="installed","problem":"","state":State.MISSING}
    if not best.missing.is_empty():
        entry.problem="files" if best.origin=="installed" or best.missing.size()<m.files.size() else "absent"
        return entry
    entry.problem="unsafe" if not best.unsafe.is_empty() else conflict(m)
    entry.state=State.ENABLED if entry.problem.is_empty() and choices.get(key,true) else State.DISABLED
    return entry

# Also asked before an import copies anything.
static func conflict(m:Dictionary)->String:
    var core:=str(ProjectSettings.get_setting("application/config/version","0"))
    if MANIFEST.newer(m.core.min,core):return "core"
    if not str(m.core.get("max","")).is_empty() and MANIFEST.newer(core,m.core.max):return "core_max"
    if not str(m.get("requires",{}).get("profile","")).is_empty() and not profiles.has(m.requires.profile):return "profile"
    return ""

# A component whose requirement is off cannot stay on. Repeat until the
# table settles, because a requirement can have requirements of its own.
static func _resolve()->void:
    for key in table:
        var row:Dictionary=table[key]
        if row.state==State.MISSING:continue
        if row.problem=="dependency":row.problem=""
        row.state=State.ENABLED if row.problem.is_empty() and choices.get(key,true) else State.DISABLED
    var changed:=true
    while changed:
        changed=false
        for key in table:
            var row:Dictionary=table[key]
            if row.state==State.MISSING or row.problem=="dependency":continue
            for need in row.manifest.get("requires",{}).get("components",[]):
                if table.get(need,{}).get("state",State.MISSING)!=State.ENABLED:
                    row.problem="dependency"
                    row.state=State.DISABLED
                    changed=true
                    break

static func entries(kind:="")->Array[Dictionary]:
    ready()
    var rows:Array[Dictionary]=[]
    for key in table:
        if kind.is_empty() or table[key].kind==kind:rows.append(table[key])
    return rows

static func entry(kind:String,id:String)->Dictionary:
    ready()
    return table.get(kind+"/"+id,{})

static func state(kind:String,id:String)->State:
    var row:=entry(kind,id)
    return row.state if not row.is_empty() else State.MISSING

static func enabled(kind:String)->PackedStringArray:
    var ids:=PackedStringArray()
    for row in entries(kind):
        if row.state==State.ENABLED:ids.append(row.id)
    return ids

static func set_enabled(kind:String,id:String,on:bool)->Error:
    var row:=entry(kind,id)
    if row.is_empty() or row.state==State.MISSING:return ERR_FILE_NOT_FOUND
    if on and not row.problem.is_empty():return ERR_UNAVAILABLE
    var key:=kind+"/"+id
    var before:Variant=choices.get(key)
    choices[key]=on
    var error:=_save_choices()
    if error!=OK:
        if before==null:choices.erase(key)
        else:choices[key]=before
        return error
    _resolve()
    return OK

# A new component starts switched off. An update or a repeated import keeps
# whatever was in force, so a component the player turned off stays off.
static func note_installed(kind:String,id:String,was_present:bool)->Error:
    var key:=kind+"/"+id
    if not was_present and not choices.has(key):choices[key]=false
    var error:=_save_choices()
    refresh()
    return error

# The choice is only forgotten together with the last copy.
static func note_removed(kind:String,id:String)->Error:
    refresh()
    if state(kind,id)==State.MISSING:choices.erase(kind+"/"+id)
    return _save_choices()

static func flyable(row:Dictionary)->bool:
    if row.is_empty() or row.state!=State.ENABLED or row.seat!="pilot":return false
    var profile:Dictionary=profiles.get(row.id,{})
    return not profile.get("engines",[]).is_empty() and profile.get("player",true)

# Codes in the order a player can act on them. An aircraft without a pilot
# seat cannot start a flight alone, because the first seat needs a cockpit.
static func readiness()->Dictionary:
    ready()
    var lacks:=PackedStringArray()
    var aircraft:=enabled(AIRCRAFT)
    var maps:=enabled(LANDSCAPE)
    var seats:=0
    for id in aircraft:seats+=int(flyable(table[AIRCRAFT+"/"+id]))
    if core_root.is_empty():lacks.append("core")
    if maps.is_empty():lacks.append(LANDSCAPE)
    if aircraft.is_empty():lacks.append(AIRCRAFT)
    elif seats==0:lacks.append("pilot")
    return {"ready":lacks.is_empty(),"lacks":lacks,"aircraft":aircraft.size(),"pilots":seats,"landscapes":maps.size()}

static func _asset(id:String,role:String,fallback:String)->String:
    ready()
    var row:Dictionary=table.get(AIRCRAFT+"/"+id,{})
    if row.is_empty():
        # Airframes still in development have no catalogue entry yet.
        var path:=baked_folder+"/"+id+fallback
        return path if MANIFEST.good_id(id) and ResourceLoader.exists(path) else ""
    if row.state!=State.ENABLED or not row.manifest.roles.has(role):return ""
    var file:String=row.folder+"/"+row.manifest.roles[role]
    return file if ResourceLoader.exists(file) else ""

static func exterior(id:String)->String:return _asset(id,"exterior",".scn")
static func cockpit(id:String)->String:return _asset(id,"cockpit",".pit.scn")
static func plan(id:String)->String:return _asset(id,"plan",".plan.res")

static func ai_only(id:String)->bool:
    var row:=entry(AIRCRAFT,id)
    return not row.is_empty() and row.seat!="pilot"

static func livery(id:String,index:int)->String:
    var row:=entry(AIRCRAFT,id)
    if row.is_empty():
        var path:="%s/%s.livery-%d.res"%[baked_folder,id,index]
        return path if MANIFEST.good_id(id) and ResourceLoader.exists(path) else ""
    if row.state!=State.ENABLED:return ""
    var file:String=row.manifest.roles.get("liveries",{}).get(str(index),"")
    return row.folder+"/"+file if not file.is_empty() and ResourceLoader.exists(row.folder+"/"+file) else ""

# Stores hang on several types, so they stay with the program.
static func store(code:int)->String:
    var path:="%s/store-%d.scn"%[baked_folder,code]
    return path if ResourceLoader.exists(path,"PackedScene") else ""

static func landscape()->Dictionary:
    for row in entries(LANDSCAPE):
        if row.state==State.ENABLED:return row
    return {}

# Every map reader takes the folder from here. The argument is the core
# data folder of the caller and is returned when the map is part of it.
static func ground(root:="")->String:
    var row:=landscape()
    if row.is_empty():return ""
    return root if row.origin=="bundled" and not root.is_empty() else row.folder

static func terrain_file(root:="")->String:
    var row:=landscape()
    return ground(root)+"/"+row.manifest.roles.terrain if not row.is_empty() else ""
