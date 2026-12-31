# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## One JSON description per component. Reading never touches the listed
## files. Error results are codes, so callers choose the wording.
const FORMAT:=1
const FILE:="component.json"
const AIRCRAFT:="aircraft"
const LANDSCAPE:="landscape"
const KINDS:=[AIRCRAFT,LANDSCAPE]
const NEEDED:={AIRCRAFT:["exterior","plan"],LANDSCAPE:["about","terrain","airfields"]}
const MAX_TEXT:=16777216
const MAX_FILES:=200000
const MAX_VOLUMES:=64
# Data only. Scripts, libraries, resource packs and text scenes never pass,
# and the two binary resource types are read by inspect.gd before use.
const TYPES:={
    AIRCRAFT:["scn","res","txt","md"],
    LANDSCAPE:["json","acd","sea","band","relief","webp","bin","txt","md","sfc","roads","blocks","cells","walls","spans",
        "lmk","batches","rls","grid","shore","water","atlas","rlm","sha256","jpg","png"]
}

static func failure(code:String,detail:="")->Dictionary:
    return {"ok":false,"error":code,"detail":detail}

static func whole(value:Variant)->bool:
    return (value is int or value is float) and is_finite(value) and value>=0. and value==floorf(value)

static func good_id(id:String)->bool:
    if id.is_empty() or id.length()>64 or id.begins_with(".") or id.ends_with("."):return false
    for ch in id:
        if not (ch>="a" and ch<="z" or ch>="A" and ch<="Z" or ch>="0" and ch<="9" or ch in "-_."):return false
    return true

# A listed path is always relative to the component folder. Reject every
# spelling that another platform could resolve outside of it.
static func good_path(path:String)->bool:
    if path.is_empty() or path.length()>240 or path.begins_with("/") or path.contains("\\") or path.contains(":"):return false
    if path.to_lower()==FILE:return false
    for part in path.split("/"):
        if part.is_empty() or part in [".",".."] or part.ends_with(" ") or part.ends_with("."):return false
        for i in part.length():
            if part.unicode_at(i)<32:return false
    return true

static func allowed(kind:String,path:String)->bool:
    return path.get_extension().to_lower() in TYPES.get(kind,[])

static func version_key(value:String)->Array:
    var key:=[]
    for part in value.split("."):key.append(part.to_int())
    return key

static func good_version(value:String)->bool:
    if value.is_empty() or value.length()>32:return false
    for part in value.split("."):
        if part.is_empty() or not part.is_valid_int() or part.to_int()<0:return false
    return true

static func newer(a:String,b:String)->bool:
    var x:=version_key(a)
    var y:=version_key(b)
    for i in maxi(x.size(),y.size()):
        var p:int=x[i] if i<x.size() else 0
        var q:int=y[i] if i<y.size() else 0
        if p!=q:return p>q
    return false

# A package must state the size and digest of every file. The catalogue in
# the program only lists names, because development assets are rebuilt.
static func check(raw:Variant,package:bool)->Dictionary:
    if not raw is Dictionary:return failure("unreadable")
    if not whole(raw.get("format")) or int(raw.format)!=FORMAT:return failure("format",str(raw.get("format","")))
    if raw.get("kind") not in KINDS:return failure("kind",str(raw.get("kind","")))
    if not raw.get("id") is String or not good_id(raw.id):return failure("id",str(raw.get("id","")))
    if not raw.get("version") is String or not good_version(raw.version):return failure("version","version")
    var core:Variant=raw.get("core")
    if not core is Dictionary or not core.get("min") is String or not good_version(core.min):return failure("version","core.min")
    if not core.get("max","") is String or (core.get("max","")!="" and not good_version(core.max)):return failure("version","core.max")
    var names:Variant=raw.get("name")
    if not names is Dictionary or names.is_empty() or not names.values().all(func(v):return v is String and not v.strip_edges().is_empty()):return failure("name")
    if not raw.get("requires",{}) is Dictionary or not raw.get("roles") is Dictionary or not raw.get("files") is Array:return failure("structure")
    if raw.files.is_empty() or raw.files.size()>MAX_FILES or not whole(raw.get("bytes")):return failure("structure")
    var listed:={}
    var folded:={}
    var total:=0
    for row in raw.files:
        if not row is Dictionary or not row.get("path") is String or not good_path(row.path):return failure("path",str(row.get("path","")) if row is Dictionary else "")
        var fold:String=row.path.to_lower()
        if folded.has(fold):return failure("duplicate",row.path)
        folded[fold]=true
        listed[row.path]=row
        if package:
            if not whole(row.get("bytes")) or not row.get("sha256") is String or row.sha256.length()!=64 or not row.sha256.is_valid_hex_number(false):return failure("digest",row.path)
            total+=int(row.bytes)
    if package:
        if total!=int(raw.bytes):return failure("size")
        # Whoever passes a package on must be able to pass its terms on.
        if not raw.get("licenses") is Array or raw.licenses.is_empty():return failure("license")
        for path in raw.licenses:
            if not path is String or not listed.has(path):return failure("license",str(path))
        for row in raw.files:
            if not allowed(raw.kind,row.path):return failure("type",row.path)
        var volumes:Variant=raw.get("volumes",[])
        if not volumes is Array or volumes.size()>MAX_VOLUMES:return failure("volumes")
        var named:={}
        for part in volumes:
            if not part is String or not good_path(part) or part.contains("/") or named.has(part):return failure("volumes",str(part))
            named[part]=true
    var needs:Variant=raw.requires.get("components",[]) if raw.has("requires") else []
    if not needs is Array or not needs.all(func(v):return v is String and v.get_slice("/",0) in KINDS and good_id(v.get_slice("/",1)) and v.count("/")==1):return failure("structure","requires")
    for role in NEEDED[raw.kind]:
        if not raw.roles.get(role) is String:return failure("role",role)
    for role in raw.roles:
        var targets:Array=raw.roles[role].values() if raw.roles[role] is Dictionary else [raw.roles[role]]
        for target in targets:
            if not target is String or not listed.has(target):return failure("role",str(role))
    if raw.kind==AIRCRAFT:
        if raw.get("seat") not in ["pilot","ai"]:return failure("seat")
        if raw.seat=="pilot" and not raw.roles.has("cockpit"):return failure("role","cockpit")
    return {"ok":true,"manifest":raw}

static func parse(text:String,package:bool)->Dictionary:
    if text.is_empty() or text.length()>MAX_TEXT:return failure("unreadable")
    # The instance method reports a syntax error without writing to the log.
    var reader:=JSON.new()
    if reader.parse(text)!=OK:return failure("unreadable",reader.get_error_message())
    return check(reader.data,package)

static func read(path:String,package:bool)->Dictionary:
    if not FileAccess.file_exists(path):return failure("absent",path)
    return parse(FileAccess.get_file_as_string(path),package)
