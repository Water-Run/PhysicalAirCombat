# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## CPU-only metadata for one civil district. Each request owns its file
## handles, descriptors and replacement table. No tree or render resource
## is touched before the main thread has joined its worker.
var ready:=false
var code:=""
var base:=""
var rail_clearance:Dictionary
var replaced:Dictionary
var road_range:=0.
var reach:=0.
var lod_distance:Array
var wall_path:=""
var road_path:=""
var block_path:=""
var count:=0
var block_count:=0
var origin:Array
var east:=0.
var north:=0.
var omitted:=PackedInt32Array()
var pages:Array[Dictionary]=[]
var block_pages:Array[Dictionary]=[]

func _init(path:String,key:String,compact:bool,rail:Dictionary,landmarks:Dictionary)->void:
    code=key
    base=path
    rail_clearance=rail
    replaced=landmarks
    road_range=4510. if compact else 11660.
    reach=10280. if compact else 21200.
    lod_distance=[3290.,6210.,10500.,5940.] if compact else [6450.,12500.,22700.,14100.]
    wall_path=path+"/city/"+key+".walls"
    road_path=path+"/city/"+key+".roads"

func decode()->void:
    ready=_blocks(base) and _directory(wall_path,false) and _directory(road_path,true)

func _directory(path:String,network:bool)->bool:
    var file:=FileAccess.open(path,FileAccess.READ)
    if file==null:return false
    var tag:=file.get_buffer(4).get_string_from_ascii()
    # WL02 keeps the vertex columns of each page together. See street_pages.hpp.
    var columns:=tag=="WL02"
    if not columns and tag!="WL01":return false
    var n:=file.get_32()
    if n>1000:return false
    for k in n:
        var x:=int(file.get_32())
        var z:=int(file.get_32())
        if x>=2147483648:x-=4294967296
        if z>=2147483648:z-=4294967296
        var nv:=file.get_32()
        var ni:=file.get_32()
        var size_bytes:=file.get_32()
        var encoded:=file.get_32()
        var layout:=file.get_32() if columns else -1
        var full:=nv*40+ni*4
        var stored:=nv*40 if columns and layout&2==0 else full
        if nv<1 or ni<3 or size_bytes!=stored or full>64*1024*1024 or encoded>size_bytes+4128 or layout>3:
            return false
        var desc:={"point":Vector2((x+.5)*2000.,(z+.5)*2000.),"offset":file.get_position(),
            "vertices":nv,"indices":ni,"layout":layout,"size":full,"stored":size_bytes,"encoded":encoded,"node":null,"distance":0.,
            "network":network,"range":road_range if network else reach}
        if desc.offset+encoded>file.get_length():return false
        # A dense urban district can contain hundreds of thousands of
        # facade triangles. Read its directory now, then stream both types
        # of surface in order of proximity to the current camera.
        if not network and not replaced.is_empty():
            var lookup:Dictionary=replaced.walls
            var cut:Array=lookup.get("%d,%d"%[x,z],[])
            if not cut.is_empty():
                if cut.size()!=4 or nv!=int(cut[0]) or ni!=int(cut[1]) or encoded!=int(cut[2]):return false
                var last:=0
                if cut[3].size()%2:return false
                for stop in cut[3]:
                    if stop<last or stop>ni or int(stop)%3:return false
                    last=int(stop)
                # A small facade page can be replaced in its entirety.
                # It has no visible triangles, so do not enqueue an empty
                # mesh or later request surface 0 on an empty resource.
                var removed:=0
                for j in range(0,cut[3].size(),2):
                    removed+=int(cut[3][j+1])-int(cut[3][j])
                if removed==ni:
                    file.seek(desc.offset+desc.encoded)
                    continue
                desc["omit"]=cut[3]
        pages.append(desc)
        file.seek(desc.offset+desc.encoded)
    return file.get_position()==file.get_length()

func _blocks(path:String) -> bool:
    block_path=path+"/city/"+code+".blocks"
    var src:=FileAccess.open(block_path,FileAccess.READ)
    if src==null or src.get_buffer(4).get_string_from_ascii()!="BL01":return false
    var entries:=src.get_32()
    if entries>2000000 or src.get_length()!=entries*40+40:return false
    if int(replaced.get("count",entries))!=entries:
        push_error("Stale landmark replacements for "+code)
        return false
    var exclude_blocks:Array=rail_clearance.get("skip",[]).duplicate()
    for index in replaced.get("skip",[]):
        if index<0 or index>=entries:return false
        var k:=exclude_blocks.bsearch(int(index))
        if k==exclude_blocks.size() or int(exclude_blocks[k])!=int(index):
            exclude_blocks.insert(k,int(index))
    omitted=PackedInt32Array(exclude_blocks)
    block_count=entries
    if rail_clearance.get("count",entries)!=entries:
        push_error("Stale rail clearance index for "+code)
        return false
    var lon:=src.get_double()
    var lat:=src.get_double()
    origin=[lat,lon,0.]
    east=src.get_double()
    north=src.get_double()
    var directory:=FileAccess.open(path+"/city/"+code+".cells",FileAccess.READ)
    if directory==null or directory.get_buffer(4).get_string_from_ascii()!="CX01":return false
    var stride:=float(directory.get_32())
    var total:=directory.get_32()
    if directory.get_length()!=12+28*total:return false
    for j in total:
        var x:=directory.get_32()
        var z:=directory.get_32()
        if x>=2147483648:x-=4294967296
        if z>=2147483648:z-=4294967296
        var tier:=directory.get_32()
        var index:=directory.get_32()
        var n:=directory.get_32()
        var ceiling:=directory.get_float()
        var half_span:=directory.get_float()
        if tier>=4 or index+n>entries:continue
        var target:float=lod_distance[tier]
        block_pages.append({"center":Vector2(x+.5,z+.5)*stride,"range":target,
            "ceiling":ceiling,"radius":stride*sqrt(.5)+half_span,
            "extra":preload("res://urban_materials.gd").extra_range(target,lod_distance[2]),
            "band":tier,"first":index,"n":n,"object":null,"distance":0.})
        count+=n
    return true
