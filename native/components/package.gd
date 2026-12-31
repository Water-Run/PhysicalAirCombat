# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Installs, checks and removes components. Every source goes through the
## same steps: plan, copy into a staging folder, verify each file, inspect
## the binary resources, then swap whole folders. Until the swap the old
## version is untouched, and an interrupted swap is undone on next start.
const MANIFEST=preload("res://components/manifest.gd")
const REGISTRY=preload("res://components/registry.gd")
const INSPECT=preload("res://components/inspect.gd")
const RECEIPT:="install.json"
const STAGING:=".incoming"
const PREVIOUS:=".previous"
const KEPT:=".kept"
const STALE_SECONDS:=3600
const RESERVE:=67108864

signal finished(result:Dictionary)
var source:RefCounted
var root:=""
var done_bytes:=0
var total_bytes:=0
var phase:=""
var cancelled:=false
var worker:Thread

# What would happen. At most the empty components folder is created.
static func plan(from:RefCounted,into:="")->Dictionary:
    REGISTRY.ready()
    var result:Dictionary=from.prepare()
    if not result.ok:return result
    var m:Dictionary=from.manifest
    var conflict:=REGISTRY.conflict(m)
    if not conflict.is_empty():return MANIFEST.failure(conflict,m.core.min if conflict=="core" else str(m.core.get("max","")) if conflict=="core_max" else str(m.requires.get("profile","")))
    for need in m.requires.get("components",[]):
        if REGISTRY.state(need.get_slice("/",0),need.get_slice("/",1))==REGISTRY.State.MISSING:return MANIFEST.failure("dependency",need)
    if into.is_empty():into=REGISTRY.install_root()
    if not into.is_empty():DirAccess.make_dir_recursive_absolute(into)
    var drive:=DirAccess.open(into) if not into.is_empty() else null
    if drive==null:return MANIFEST.failure("folder")
    var free:=drive.get_space_left()
    var needed:=int(m.bytes)+RESERVE
    if free<needed:return {"ok":false,"error":"space","detail":String.humanize_size(needed-free),"manifest":m}
    var current:=REGISTRY.entry(m.kind,m.id)
    var present:bool=not current.is_empty() and current.state!=REGISTRY.State.MISSING
    var action:="install"
    if present:action="update" if MANIFEST.newer(m.version,current.version) else "older" if MANIFEST.newer(current.version,m.version) else "repeat"
    return {"ok":true,"manifest":m,"root":into,"action":action,"replaces":current.version if present else "",
        "was_present":present,"over_bundled":present and current.origin=="bundled","free":free,"packed":from.packed_bytes,"source":from.label}

func start(from:RefCounted,into:="")->void:
    source=from
    root=into
    worker=Thread.new()
    worker.start(_work)

func _work()->void:
    var result:=run(source,root)
    _finish.call_deferred(result)

func _finish(result:Dictionary)->void:
    if worker!=null and worker.is_started():worker.wait_to_finish()
    worker=null
    if result.ok:REGISTRY.note_installed(result.manifest.kind,result.manifest.id,result.was_present)
    finished.emit(result)

func cancel()->void:cancelled=true

func run(from:RefCounted,into:="")->Dictionary:
    source=from
    phase="check"
    var scheme:=plan(from,into)
    if not scheme.ok:
        from.close()
        return scheme
    root=scheme.root
    var m:Dictionary=scheme.manifest
    var key:String=m.kind+"-"+m.id
    var stage:=root+"/"+STAGING+"/"+key+"-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
    var outcome:=_fill(m,stage)
    from.close()
    if outcome.ok:
        phase="swap"
        outcome=_swap(root,m,stage)
    if not outcome.ok:discard(stage)
    if DirAccess.dir_exists_absolute(root+"/"+STAGING):DirAccess.remove_absolute(root+"/"+STAGING)
    return scheme if outcome.ok else outcome

func _fill(m:Dictionary,stage:String)->Dictionary:
    phase="copy"
    total_bytes=int(m.bytes)
    done_bytes=0
    if DirAccess.make_dir_recursive_absolute(stage)!=OK:return MANIFEST.failure("write",stage.get_file())
    for row in m.files:
        if cancelled:return MANIFEST.failure("cancelled")
        if source.size(row.path)!=int(row.bytes):return MANIFEST.failure("absent" if source.size(row.path)<0 else "mismatch",row.path)
        var target:String=stage+"/"+row.path
        DirAccess.make_dir_recursive_absolute(target.get_base_dir())
        var file:=FileAccess.open(target,FileAccess.WRITE)
        if file==null:return MANIFEST.failure("write",row.path)
        var digest:=HashingContext.new()
        digest.start(HashingContext.HASH_SHA256)
        var write:=func(block:PackedByteArray)->bool:
            if cancelled or (not block.is_empty() and digest.update(block)!=OK):return false
            var stored:=file.store_buffer(block)
            done_bytes+=block.size()
            return stored
        var error:Error=source.stream(row.path,write)
        var full:=file.get_error()==OK and file.get_position()==int(row.bytes)
        file.close()
        if cancelled:return MANIFEST.failure("cancelled")
        if error==ERR_SKIP or (error==OK and not full):return MANIFEST.failure("write",row.path)
        if error!=OK:return MANIFEST.failure("mismatch",row.path)
        if digest.finish().hex_encode()!=row.sha256.to_lower():return MANIFEST.failure("mismatch",row.path)
        if row.path.get_extension().to_lower() in ["scn","res"]:
            var verdict:=INSPECT.scan(target)
            if not verdict.ok:return MANIFEST.failure("unsafe",row.path+"  "+verdict.error)
    var saved:=_store(stage+"/"+MANIFEST.FILE,m)
    var note:={"source":source.kind,"label":source.label,"version":m.version,"installed":Time.get_datetime_string_from_system(true)+"Z"}
    if not saved or not _store(stage+"/"+RECEIPT,note):return MANIFEST.failure("write",MANIFEST.FILE)
    return {"ok":true}

static func _store(path:String,value:Dictionary)->bool:
    var file:=FileAccess.open(path,FileAccess.WRITE)
    if file==null:return false
    var stored:=file.store_string(JSON.stringify(value))
    file.close()
    return stored and file.get_error()==OK

# Two renames on one volume. Between them only .previous holds the old
# version, which recover() puts back.
static func _swap(into:String,m:Dictionary,stage:String)->Dictionary:
    var target:String=into+"/"+m.kind+"/"+m.id
    var old:String=into+"/"+PREVIOUS+"/"+m.kind+"/"+m.id
    DirAccess.make_dir_recursive_absolute(target.get_base_dir())
    var replacing:=DirAccess.dir_exists_absolute(target)
    if replacing:
        if DirAccess.dir_exists_absolute(old):_retire(into,m.kind,m.id)
        DirAccess.make_dir_recursive_absolute(old.get_base_dir())
        if DirAccess.rename_absolute(target,old)!=OK:return MANIFEST.failure("busy",m.id)
    if DirAccess.rename_absolute(stage,target)!=OK:
        if replacing:DirAccess.rename_absolute(old,target)
        return MANIFEST.failure("busy",m.id)
    if replacing:_retire(into,m.kind,m.id)
    return {"ok":true}

# Deletes the replaced version. Files the manifest does not list were put
# there by somebody else, so they are moved aside instead.
static func _retire(into:String,kind:String,id:String)->void:
    var old:=into+"/"+PREVIOUS+"/"+kind+"/"+id
    _erase(old)
    _keep(into,old,kind+"-"+id)
    for folder in [into+"/"+PREVIOUS+"/"+kind,into+"/"+PREVIOUS]:DirAccess.remove_absolute(folder)

static func _keep(into:String,folder:String,name:String)->String:
    if not DirAccess.dir_exists_absolute(folder):return ""
    var aside:=into+"/"+KEPT+"/"+name+"-%d"%int(Time.get_unix_time_from_system())
    DirAccess.make_dir_recursive_absolute(aside.get_base_dir())
    return aside if DirAccess.rename_absolute(folder,aside)==OK else folder

# Removes exactly the listed files, the two notes and folders left empty.
static func _erase(folder:String)->PackedStringArray:
    var stuck:=PackedStringArray()
    var parsed:=MANIFEST.read(folder+"/"+MANIFEST.FILE,true)
    if not parsed.ok:return PackedStringArray([MANIFEST.FILE])
    var folders:={}
    for row in parsed.manifest.files:
        var path:String=folder+"/"+row.path
        if FileAccess.file_exists(path) and DirAccess.remove_absolute(path)!=OK:stuck.append(row.path)
        var parent:String=row.path.get_base_dir()
        while not parent.is_empty():
            folders[parent]=true
            parent=parent.get_base_dir()
    if not stuck.is_empty():return stuck
    for note in [RECEIPT,MANIFEST.FILE]:DirAccess.remove_absolute(folder+"/"+note)
    var order:=folders.keys()
    order.sort_custom(func(a,b):return a.count("/")>b.count("/"))
    for name in order:DirAccess.remove_absolute(folder+"/"+name)
    DirAccess.remove_absolute(folder)
    return stuck

# Only ever called on a staging folder this program created.
static func discard(stage:String)->void:
    if not stage.get_base_dir().ends_with("/"+STAGING):return
    var folder:=DirAccess.open(stage)
    if folder==null:return
    folder.include_hidden=true
    _clear(folder)
    DirAccess.remove_absolute(stage)

static func _clear(folder:DirAccess)->void:
    for file in folder.get_files():folder.remove(file)
    for name in folder.get_directories():
        if not folder.is_link(name):
            var child:=DirAccess.open(folder.get_current_dir()+"/"+name)
            if child!=null:
                child.include_hidden=true
                _clear(child)
        folder.remove(name)

static func remove(kind:String,id:String)->Dictionary:
    var row:=REGISTRY.entry(kind,id)
    if row.is_empty() or not row.removable:return MANIFEST.failure("bundled" if not row.is_empty() else "absent",id)
    var stuck:=_erase(row.folder)
    var kept:=""
    if stuck.is_empty():kept=_keep(row.folder.get_base_dir().get_base_dir(),row.folder,kind+"-"+id)
    REGISTRY.note_removed(kind,id)
    return {"ok":true,"kept":kept} if stuck.is_empty() else MANIFEST.failure("busy",stuck[0])

# Reads every byte again and compares it with the stored manifest.
static func verify(kind:String,id:String)->Dictionary:
    var row:=REGISTRY.entry(kind,id)
    if row.is_empty() or row.origin!="installed":return MANIFEST.failure("bundled",id)
    var damaged:=PackedStringArray()
    for file in row.manifest.files:
        var path:String=row.folder+"/"+file.path
        if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=file.sha256.to_lower():damaged.append(file.path)
    return {"ok":damaged.is_empty(),"error":"mismatch","detail":", ".join(damaged.slice(0,3)),"damaged":damaged}

static func receipt(row:Dictionary)->Dictionary:
    if row.is_empty() or row.origin!="installed":return {}
    var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(row.folder+"/"+RECEIPT)) if FileAccess.file_exists(row.folder+"/"+RECEIPT) else null
    return data if data is Dictionary else {}

# Runs once on start, before the registry reads the folders.
static func recover(roots:PackedStringArray)->int:
    var restored:=0
    for into in roots:
        for kind:String in MANIFEST.KINDS:
            var shelf:=into+"/"+PREVIOUS+"/"+kind
            if not DirAccess.dir_exists_absolute(shelf):continue
            for id:String in DirAccess.get_directories_at(shelf):
                if not DirAccess.dir_exists_absolute(into+"/"+kind+"/"+id):
                    if DirAccess.rename_absolute(shelf+"/"+id,into+"/"+kind+"/"+id)==OK:restored+=1
                else:_retire(into,kind,id)
        # Another running copy may be importing. Leave recent work alone.
        var staging:=into+"/"+STAGING
        if DirAccess.dir_exists_absolute(staging):
            for name in DirAccess.get_directories_at(staging):
                if Time.get_unix_time_from_system()-_touched(staging+"/"+name)>STALE_SECONDS:discard(staging+"/"+name)
            DirAccess.remove_absolute(staging)
    return restored

static func _touched(folder:String)->int:
    var latest:=FileAccess.get_modified_time(folder)
    for file in DirAccess.get_files_at(folder):latest=maxi(latest,FileAccess.get_modified_time(folder+"/"+file))
    for name in DirAccess.get_directories_at(folder):latest=maxi(latest,_touched(folder+"/"+name))
    return latest
