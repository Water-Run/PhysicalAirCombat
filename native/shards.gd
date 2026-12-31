# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Large map layers are stored as one complete archive per 2 x 2 degree block,
## listed by city/shards.json. An undivided layer reads as a single shard.
## Pages of one layer never repeat between shards.
## Four blocks meet at a corner. Keeping that many open lets a view that
## straddles a seam read its nearest pages without reopening a file.
const OPEN:=4
var paths:=PackedStringArray()
var held:={}

## Records of the shards behind an undivided path, in directory order. Empty
## when neither form of the layer is installed or a shard is incomplete.
static func list(path:String)->Array:
    var folder:=path.get_base_dir()+"/"
    var book:=folder+"shards.json"
    if FileAccess.file_exists(book):
        var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(book))
        if not data is Dictionary or data.get("format",0)!=1:return []
        var layer:Dictionary=data.layers.get(path.get_file(),{})
        if not layer.is_empty():
            var out:=[]
            for row in layer.files:
                var name_:String=row.file
                if name_.is_absolute_path() or ".." in name_:return []
                out.append({"path":folder+name_,"bytes":int(row.bytes),"cells":row.get("cells",[])})
            return out
    return [{"path":path,"bytes":-1,"cells":[]}] if FileAccess.file_exists(path) else []

static func installed(path:String)->bool:
    return not list(path).is_empty()

func open(path:String)->bool:
    for row in list(path):
        paths.append(row.path)
        var stream:=at(paths.size()-1)
        if stream==null or (row.bytes>=0 and stream.get_length()!=row.bytes):return false
    return not paths.is_empty()

## The least recently used file closes first.
func at(shard:int)->FileAccess:
    var file:FileAccess=held.get(shard)
    held.erase(shard)
    if file==null:file=FileAccess.open(paths[shard],FileAccess.READ)
    if file==null:return null
    if held.size()>=OPEN:held.erase(held.keys()[0])
    held[shard]=file
    return file
