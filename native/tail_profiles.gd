# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The body-space neutral line of each thin tail surface. Read once per
## installed type. The exterior material and the missing-surface overlay
## need precisely the same data, including on an old replay.
const INSTALLATION=preload("res://installation.gd")
static var cache:Dictionary={}
static var root:=""

static func _source(model:String)->Dictionary:
    if cache.has(model):return cache[model]
    var profiles:={}
    cache[model]=profiles
    if root.is_empty():root=INSTALLATION.locate()
    if root.is_empty() or not model.is_valid_filename():return profiles
    var file:=root.path_join("shells").path_join(model+".json")
    if not FileAccess.file_exists(file):return profiles
    var shell=JSON.parse_string(FileAccess.get_file_as_string(file))
    if not shell is Dictionary:return profiles
    for section in ["tailplane","fin"]:
        var rows:Array=shell.get(section,[])
        if rows.size()<2:continue
        # The existing 10-entry wing station buffer is unused on a tail.
        # Store two (span, ordinate) pairs per vector without introducing
        # another texture or allocating a mesh per instance.
        if rows.size()>20:
            push_error(model+" too many "+section+" stations")
            continue
        var pairs:=PackedVector4Array()
        pairs.resize(10)
        for i in range(0,rows.size(),2):
            var a:Array=rows[i]
            var b:Array=rows[mini(i+1,rows.size()-1)]
            pairs[i>>1]=Vector4(a[0],a[3],b[0],b[3])
        profiles[section]=[rows.size(),pairs]
        # Root rib: span, height, and the exposed length outboard of it.
        if section=="tailplane":profiles.root=[rows[0][0],rows[0][3],rows[-1][0]-rows[0][0]]
    return profiles

static func bind(coat:ShaderMaterial,model:String,member:int)->void:
    if member<9 or member>12:return
    var row:Array=_source(model).get("tailplane" if member<11 else "fin",[])
    if row.is_empty():return
    coat.set_shader_parameter("tail_count",row[0])
    coat.set_shader_parameter("ribs",row[1])

static func root_rib(model:String)->Array:
    return _source(model).get("root",[])
