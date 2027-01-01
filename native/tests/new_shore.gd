# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Land newer than the land cover, listed by tools/reclaimed.py, must be land
## in the picture too. The height page of the ground shader and the colour page
## are read the way terrain.gd reads them and compared with the contact height.
const COVER=preload("res://land_cover.gd")
const SEA:=-.5 # ground.gdshader draws the sea below this source height

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    var folder:=ProjectSettings.globalize_path("res://../data") if args.is_empty() else args[0]
    var atlas=ClassDB.instantiate("FlightAtlas")
    if atlas==null or not atlas.open(folder):quit(2);return
    var record:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(folder+"/terrain/reclaimed.json"))
    var bounds:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(folder+"/strait.json")).bounds_deg
    var step:=int(record.step)
    var columns:=(int(bounds.east)-int(record.west))*step+1
    var pages:={}
    var checked:=0
    var bad:=0
    var blue:=0
    for name:String in ["filled","roads","ponds"]:
        for id in record[name][0]:
            var x:=int(id)%columns
            var y:=int(id)/columns
            var tile:=Vector2i(int(record.west)+x/step,int(record.south)+y/step)
            if not pages.has(tile):
                pages[tile]=[atlas.region(tile.x,tile.y,1,1),COVER.read(folder,tile-Vector2i.ONE,false)]
            var heights:PackedFloat32Array=pages[tile][0]
            var cover:Image=pages[tile][1]
            if heights.size()!=(step+1)*(step+1) or cover==null:quit(2);return
            var u:=x%step
            var v:=y%step
            var drawn:=heights[v*(step+1)+u]
            var felt:=float(atlas.elevation(float(record.south)+float(y)/step,float(record.west)+float(x)/step))
            checked+=1
            if drawn<=SEA or absf(drawn-felt)>.01:
                bad+=1
                if bad<6:push_error("%s node %d drawn at %.2f m, contact at %.2f m"%[name,id,drawn,felt])
            # Four pixels of bare ground (255) or marsh (0) make a filled cell.
            # Water holds 96 and gives other means. Ponds between roads keep it.
            if name=="filled":
                var shore:=cover.get_pixel(COVER.EDGE+u*COVER.EDGE/step,2*COVER.EDGE-1-v*COVER.EDGE/step).b8
                if shore not in [0,64,128,191,255]:blue+=1
    print("New shore ",checked," nodes, wrong ",bad,", still water in the land cover ",blue)
    quit(1 if checked<100 or bad or blue else 0)
