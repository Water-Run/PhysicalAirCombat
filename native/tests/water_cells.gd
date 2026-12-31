# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## The local WT02/WT03 bit cells must aggregate to exactly the same four
## subcells per WG02 texel, including page joins and clipped map edges.
const SOURCE=preload("res://water_window.gd")
const TESTS=[[119.2261059,26.0757409],[118.9322,25.8608],[120.9168,24.53],
    [115.001,21.003],[124.993,28.9999]]
var path:=ProjectSettings.globalize_path("res://../data/city/")
var checked:=0
var west:=115
var columns:=10
var north:=29
var rows:=8

func compare(tile:Vector2i,file:FileAccess)->bool:
    var cells:=SOURCE.read(path+"metro.water",tile)
    if cells==null or cells.get_size()!=Vector2i(2304,2304):return false
    var fine:=cells.get_data()
    var cache:={}
    for y in range(0,1152,11):
        for x in range(0,1152,13):
            var pos:=(2*y)*2304+2*x
            var count:=fine[pos]+fine[pos+1]+fine[pos+2304]+fine[pos+2305]
            var col:=(tile.x-west*8)*384+x
            var line:=(north*8-tile.y-3)*384+y
            var coarse:=0
            if col>=0 and line>=0 and col<3072*columns and line<3072*rows:
                var index:=col/3072+columns*(rows-1-line/3072)
                if not cache.has(index):
                    file.seek(20+4*index)
                    var begin:=file.get_32()
                    var finish:=file.get_32()
                    var src:=PackedByteArray()
                    if finish>begin:
                        file.seek(begin)
                        src=file.get_buffer(finish-begin).decompress(3072*3072,FileAccess.COMPRESSION_DEFLATE)
                        if src.size()!=3072*3072:return false
                    cache[index]=src
                var data:PackedByteArray=cache[index]
                if not data.is_empty():coarse=data[(line%3072)*3072+col%3072]
            checked+=1
            if count*63!=coarse*255:
                push_error("Water-cell mismatch at %s, %s"%[tile,Vector2i(x,y)])
                return false
    return true

func _initialize()->void:
    if OS.get_cmdline_user_args().has("candidate"):path=ProjectSettings.globalize_path("res://../civil-lab/data/city/")
    var file:=FileAccess.open(path+"metro.grid",FileAccess.READ)
    if file==null or file.get_buffer(4).get_string_from_ascii()!="WG02":quit(2);return
    west=file.get_16()
    var south:=file.get_16()
    columns=file.get_16()
    rows=file.get_16()
    north=south+rows
    if west+columns!=125:quit(2);return
    var points:=TESTS.duplicate()
    if west<=113:points.append_array([[113.7501,22.58],[114.695,23.746],[114.48,24.37],[123.6667,24.35],[124.16,24.398]])
    for ll in points:
        var tile:=Vector2i(floori(ll[0]*8.)-1,floori(ll[1]*8.)-1)
        if not compare(tile,file):quit(1);return
    print("Physical samples matched ",checked," WG02 texels")
    quit()
