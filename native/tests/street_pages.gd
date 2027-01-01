# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Every street and facade page must decode to the same arrays from either
## archive form.
## godot --headless --path native -s res://tests/street_pages.gd -- OLD_DATA NEW_DATA [KEY ...]
const INDEX:=preload("res://district_index.gd")
const STREAM:=preload("res://road_stream.gd")

func _init()->void:
    var args:=OS.get_cmdline_user_args()
    if args.size()<2:
        printerr("Expected OLD_DATA NEW_DATA [KEY ...]")
        quit(2)
        return
    var keys:=args.slice(2)
    if keys.is_empty():
        for record in JSON.parse_string(FileAccess.get_file_as_string(args[1]+"/city/districts.json")):keys.append(record.key)
    var count:=0
    var compact:=0
    var failed:=0
    var spent:=[0,0]
    for key in keys:
        var sides:=[]
        for root in [args[0],args[1]]:
            var index:=INDEX.new(root,key,false,{},{})
            if not index._directory(index.wall_path,false) or not index._directory(index.road_path,true):
                printerr("unreadable  ",root," ",key)
                failed+=1
            sides.append(index)
        if sides[0].pages.size()!=sides[1].pages.size():
            printerr("page count  ",key)
            failed+=1
            continue
        for i in sides[0].pages.size():
            var bodies:=[]
            for s in 2:
                var desc:Dictionary=sides[s].pages[i]
                var file:=FileAccess.open(sides[s].road_path if desc.network else sides[s].wall_path,FileAccess.READ)
                file.seek(desc.offset)
                var packed:=file.get_buffer(desc.encoded)
                var start:=Time.get_ticks_usec()
                bodies.append(STREAM.Packet.page(packed,desc))
                spent[s]+=Time.get_ticks_usec()-start
                compact+=int(s==1 and desc.layout>=0)
            count+=1
            if bodies[0].is_empty() or bodies[0]!=bodies[1] or sides[0].pages[i].point!=sides[1].pages[i].point:
                printerr("differs  ",key," page ",i)
                failed+=1
    print("%d pages, %d compact, %d failures, %.3f and %.3f ms a page"%[count,compact,failed,spent[0]/1000./maxi(1,count),spent[1]/1000./maxi(1,count)])
    quit(1 if failed or count==0 else 0)
