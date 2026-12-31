# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Reads a Godot binary resource without loading it. A scene file can carry
## a script that runs as soon as it is loaded, so an imported file must
## first prove that it holds nothing but meshes, materials and plain data.
## Unknown tags, types and references are refused, not skipped.
const RESOURCES:=["PackedScene","ArrayMesh","ShaderMaterial","ImageTexture","Image","Resource"]
const NODES:=["Node3D","MeshInstance3D"]
# Shared surface shaders are part of the program and stay outside packages.
const SHADERS:=["res://shaders/skin.gdshader","res://shaders/glass.gdshader","res://shaders/display.gdshader"]
const MAX_BYTES:=536870912
const FIXED:={1:0,2:4,3:4,4:4,10:8,11:16,12:12,13:16,14:16,15:24,16:36,17:48,18:24,20:16,23:4,40:8,41:8,42:0,43:0,45:8,46:16,47:12,50:16,51:16,52:64}
const PACKED:={31:1,32:4,33:4,35:12,36:16,37:8,48:8,49:8,53:16}

var data:PackedByteArray
var at:=0
var fault:=""
var strings:PackedStringArray=[]
var internals:=0
var externals:=0
var types:Dictionary={}

static func scan(path:String)->Dictionary:
    var reader=new()
    reader._run(path)
    return {"ok":reader.fault.is_empty(),"error":reader.fault,"types":reader.types.keys()}

func _fail(reason:String)->void:
    if fault.is_empty():fault=reason

func _unpack(path:String)->void:
    var file:=FileAccess.open(path,FileAccess.READ)
    if file==null or file.get_length()<16:return _fail("unreadable")
    var magic:=file.get_buffer(4).get_string_from_ascii()
    if magic=="RSRC":
        if file.get_length()>MAX_BYTES:return _fail("too large")
        file.seek(0)
        data=file.get_buffer(file.get_length())
        at=4
        return
    if magic!="RSCC":return _fail("not a binary resource")
    var mode:=file.get_32()
    var block:=file.get_32()
    var total:=file.get_32()
    if mode not in [FileAccess.COMPRESSION_FASTLZ,FileAccess.COMPRESSION_DEFLATE,FileAccess.COMPRESSION_ZSTD]:return _fail("compression")
    if block<256 or block>4194304 or total<=0 or total>MAX_BYTES:return _fail("too large")
    var count:=total/block+1
    if file.get_position()+count*4>file.get_length():return _fail("truncated")
    var sizes:=file.get_buffer(count*4).to_int32_array()
    data=PackedByteArray()
    for i in count:
        var want:int=block if i<count-1 else total%block
        if want==0:break
        if sizes[i]<=0 or file.get_position()+sizes[i]>file.get_length():return _fail("truncated")
        var part:=file.get_buffer(sizes[i]).decompress(want,mode)
        if part.size()!=want:return _fail("truncated")
        data.append_array(part)
    # The payload of a compressed file starts directly after its magic.
    at=0

func _skip(count:int)->void:
    if count<0 or at+count>data.size():
        _fail("truncated")
        at=data.size()
    else:at+=count

func _u32()->int:
    if at+4>data.size():
        _fail("truncated")
        return 0
    at+=4
    return data.decode_u32(at-4)

func _u64()->int:
    if at+8>data.size():
        _fail("truncated")
        return 0
    at+=8
    return data.decode_s64(at-8)

func _text(length:=-1)->String:
    if length<0:length=_u32()
    if length<=0:return ""
    if length>16777216 or at+length>data.size():
        _fail("truncated")
        return ""
    at+=length
    return data.slice(at-length,at).get_string_from_utf8()

func _name()->String:
    var id:=_u32()
    if id&0x80000000:return _text(id&0x7fffffff)
    if id>=strings.size():
        _fail("string index")
        return ""
    return strings[id]

func _run(path:String)->void:
    _unpack(path)
    if not fault.is_empty():return
    if _u32()!=0 or _u32()!=0:return _fail("byte order")
    _skip(8)
    if _u32()>6:return _fail("format version")
    _text()
    _u64()
    var flags:=_u32()
    _u64()
    if flags&~15:return _fail("format flags")
    if flags&4:return _fail("double precision")
    if flags&8:return _fail("script class")
    _skip(44)
    var count:=_u32()
    if count>1048576:return _fail("string table")
    for i in count:
        strings.append(_text())
        if not fault.is_empty():return
    externals=_u32()
    if externals>SHADERS.size():return _fail("external reference")
    for i in externals:
        var type:=_text()
        var target:=_text()
        var uid:=_u64() if flags&2 else -1
        if type!="Shader" or target not in SHADERS:return _fail("external reference "+target)
        # An identifier outranks the path when the engine resolves it.
        if uid!=-1 and ResourceUID.has_id(uid) and ResourceUID.get_id_path(uid)!=target:return _fail("external reference")
    internals=_u32()
    if internals<=0 or internals>65536:return _fail("resource table")
    var offsets:PackedInt64Array=[]
    for i in internals:
        _text()
        offsets.append(_u64())
        if not fault.is_empty():return
    for offset in offsets:
        if offset<0 or offset>=data.size():return _fail("resource table")
        at=offset
        var type:=_text()
        types[type]=true
        if type not in RESOURCES:return _fail("type "+type)
        for i in _u32():
            var key:=_name()
            var value:Variant=_value(0,key=="_bundled")
            if key=="script" and value!=null:_fail("script")
            if key=="_bundled" and fault.is_empty():_scene(value)
            if not fault.is_empty():return

# Returns plain values where the scene table needs them. Large arrays are
# stepped over, with their length checked against the file.
func _value(depth:int,keep:bool)->Variant:
    if depth>64:
        _fail("nesting")
        return null
    var tag:=_u32()
    if not fault.is_empty():return null
    match tag:
        1:return null
        3:
            var number:=_u32()
            return number if number<0x80000000 else number-0x100000000
        5:return _text()
        44:return _text()
        22:
            var head:=_u32()
            for i in (head&0xffff)+((head>>16)&0x7fff):_name()
            return ""
        24:
            var kind:=_u32()
            if kind==0:return null
            var limit:int={2:internals+1,3:externals}.get(kind,0)
            if _u32()>=limit:_fail("external reference")
            return "resource"
        26:
            var table:={}
            for i in _u32()&0x7fffffff:
                var key:Variant=_value(depth+1,keep)
                var value:Variant=_value(depth+1,keep)
                if not fault.is_empty():return null
                if keep:table[key]=value
            return table
        30:
            var list:=[]
            for i in _u32()&0x7fffffff:
                var value:Variant=_value(depth+1,keep)
                if not fault.is_empty():return null
                if keep:list.append(value)
            return list
        34:
            var words:=PackedStringArray()
            for i in _u32():
                words.append(_text())
                if not fault.is_empty():return null
            return words
    if FIXED.has(tag):
        _skip(FIXED[tag])
        return 0
    if PACKED.has(tag):
        var bytes:int=_u32()*PACKED[tag]
        var from:=at
        _skip(bytes)
        if tag==31 and bytes%4:_skip(4-bytes%4)
        return data.slice(from,from+bytes).to_int32_array() if keep and tag==32 and fault.is_empty() else 0
    _fail("value %d"%tag)
    return null

func _scene(bundle:Variant)->void:
    if not bundle is Dictionary or not bundle.get("names") is PackedStringArray or not bundle.get("nodes") is PackedInt32Array:return _fail("scene table")
    if bundle.get("conn_count",0)!=0:return _fail("signal connection")
    if bundle.has("base_scene") or not bundle.get("editable_instances",[]).is_empty():return _fail("inherited scene")
    var names:PackedStringArray=bundle.names
    var nodes:PackedInt32Array=bundle.nodes
    var i:=0
    while i<nodes.size():
        if i+6>nodes.size():return _fail("scene table")
        var type:=nodes[i+2]
        if type<0 or type>=names.size() or names[type] not in NODES:return _fail("node "+(names[type] if type>=0 and type<names.size() else "instance"))
        types[names[type]]=true
        if nodes[i+4]>=0:return _fail("nested scene")
        var count:=nodes[i+5]
        i+=6
        if count<0 or i+count*2>=nodes.size():return _fail("scene table")
        for k in count:
            var key:=nodes[i+k*2]&0x3fffffff
            if key>=names.size() or names[key]=="script":return _fail("script")
        i+=count*2
        var groups:=nodes[i]
        if groups!=0:return _fail("group")
        i+=1
