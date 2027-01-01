# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## One reader for regional chart linework and surveyed streets. Only visible pages decompress.
const PACKED=preload("res://packed_geometry.gd")
var shards:=preload("res://shards.gd").new()
var pages:Array=[]
var cache:Dictionary={}

func open(path:String)->bool:
    if not shards.open(path):return false
    for index in shards.paths.size():
        var file:=shards.at(index)
        if file.get_buffer(4).get_string_from_ascii()!="RDS1":return false
        var count:=file.get_32()
        if count<1 or 8+count*32>file.get_length():return false
        for i in count:
            file.seek(file.get_position()+8) # Geographic page key is used by the offline splitter.
            var lo:=Vector2(file.get_float(),file.get_float())
            var hi:=Vector2(file.get_float(),file.get_float())
            var length:=file.get_32()
            var n:=file.get_32()
            var offset:=file.get_position()
            if offset+length>file.get_length() or n<22 or n>16*1024*1024:return false
            pages.append([Rect2(lo,hi-lo),offset,length,n,index])
            file.seek(offset+length)
        if file.get_position()!=file.get_length():return false
    return true

func lines(i:int)->Array:
    if cache.has(i):return cache[i]
    var page:Array=pages[i]
    var roads:=shards.at(page[4])
    if roads==null:return []
    roads.seek(page[1])
    var raw:=roads.get_buffer(page[2]).decompress(page[3],FileAccess.COMPRESSION_DEFLATE)
    if raw.size()!=page[3]:return []
    var pos:=0
    var result:Array=[]
    while pos+6<=raw.size():
        var tier:=raw[pos]
        var flags:=raw[pos+1]
        var width:=raw.decode_u16(pos+2)*.01
        var count:=raw.decode_u16(pos+4)
        pos+=6
        if count<2 or pos+8*count>raw.size() or tier>=6 or width<=0:return []
        if (flags&2)==0:
            var points:PackedVector2Array=PACKED.read(raw,pos,count,8,PackedVector2Array())
            result.append([tier,points,flags,width])
        pos+=8*count
    if pos!=raw.size():return []
    if cache.size()>=64:cache.erase(cache.keys()[0])
    cache[i]=result
    return result


func visible(window:Rect2)->Array:
    var result:=[]
    for i in pages.size():
        if window.intersects(pages[i][0]):result.append_array(lines(i))
    return result
