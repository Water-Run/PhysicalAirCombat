# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Empty page is a data sentinel. All physical channels must read zero,
## including the edge of a fresh region or a sparse interior city page.
const GRID=preload("res://civil_pages.gd")
const FILES={"littoral.grid":"SH01","grounds.grid":"FG01","tree-clearance.grid":"TF01","streets.grid":"SC02"}
func _initialize()->void:
    var folder:=ProjectSettings.globalize_path("res://../data/city/")
    var failures:=0
    var skipped:=0
    for file in FILES:
        # A shard is a complete archive, so its own directory names its gaps.
        var f:=FileAccess.open(GRID.SHARDS.list(folder+file)[0].path,FileAccess.READ)
        f.seek(4)
        var west:=f.get_16()
        var south:=f.get_16()
        var width:=f.get_16()
        var height:=f.get_16()
        var div:=f.get_16()
        var dim:=f.get_16()
        var channels:=f.get_32()
        var pages:=width*height*div*div
        var offsets:=f.get_buffer((pages+1)*4).to_int32_array()
        var count:=0
        var sample:=-1
        for i in pages:
            if offsets[i]==offsets[i+1]:
                count+=1
                if sample<0 and i>0 and offsets[i-1]<offsets[i]:sample=i
        skipped+=count
        if sample<0:quit(3);return
        if file=="littoral.grid":
            var at_lulei:=(int(25.986286*div)-south*div)*width*div+int(119.377978*div)-west*div
            if offsets[at_lulei]==offsets[at_lulei+1]:sample=at_lulei
        var origin:=Vector2i(west*div+sample%(width*div)-1,south*div+sample/(width*div)-1)
        for low in [false,true]:
            var edge:=dim/2 if low else dim
            var image:=GRID.read(folder+file,FILES[file],origin,low)
            if not image or image.get_width()!=3*edge:quit(4);return
            var pixels:=image.get_region(Rect2i(edge,edge,edge,edge)).get_data()
            # get_region() includes the generated mip chain. Inspect every
            # level, requiring at least a complete base level.
            if pixels.size()<edge*edge*channels or pixels.count(0)!=pixels.size():failures+=1
            print(file," low ",low," empty ",count," / ",pages," selected ",sample," data ",pixels.slice(0,channels))
            var outside:=GRID.read(folder+file,FILES[file],Vector2i(west*div-3,south*div-3),low)
            var empty:=outside.get_data()
            if empty.count(0)!=empty.size():
                failures+=1
                print("exterior nonzero ",empty.size()-empty.count(0)," of ",empty.size())
    print("Sparse GIS pages ",skipped," failures ",failures)
    quit(1 if failures else 0)
