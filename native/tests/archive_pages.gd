# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Digest of every page the renderer reads from the shared map archives, one
## line per layer and degree cell. Two runs that agree show that a change of
## storage left the drawn map untouched.
const CIVIL=preload("res://civil_pages.gd")
const WATER=preload("res://water_window.gd")
const COVER=preload("res://land_cover.gd")
const LAYERS=[["streets.grid","SC02",8],["littoral.grid","SH01",8],["grounds.grid","FG01",8],
    ["tree-clearance.grid","TF01",8],["corridors.grid","TC01",4],["metro.grid","WG02",1],["night.atlas","NL02",1]]
var lines:Dictionary={}

func _add(name_:String,cell:Vector2i,bytes:PackedByteArray)->void:
    var key:="%s E%d N%d"%[name_,cell.x,cell.y]
    if not lines.has(key):
        lines[key]=HashingContext.new()
        lines[key].start(HashingContext.HASH_SHA256)
    if not bytes.is_empty():lines[key].update(bytes)

func _initialize()->void:
    var root:=ProjectSettings.globalize_path("res://../data")
    var args:=OS.get_cmdline_user_args()
    var step:=int(args[0]) if not args.is_empty() else 5
    var missing:=0
    var sheet:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(root+"/strait.json")).chart_bounds_deg
    for layer in LAYERS:
        var div:int=layer[2]
        for lat in range(int(sheet.south),int(sheet.north)):
            for lon in range(int(sheet.west),int(sheet.east)):
                # Every page of the coarse layers, a fixed scatter of the fine ones.
                for i in div*div:
                    if div>1 and (i*7+lat*3+lon)%step!=0:continue
                    var tile:=Vector2i(lon*div+i%div-1,lat*div+i/div-1)
                    var image:Image=CIVIL.read(root+"/city/"+layer[0],layer[1],tile,false)
                    if image==null:missing+=1
                    else:_add(layer[0],Vector2i(lon,lat),image.get_data())
    for lat in range(int(sheet.south),int(sheet.north)):
        for lon in range(int(sheet.west),int(sheet.east)):
            for i in [0,27,45,63]:
                var cells:Image=WATER.read(root+"/city/metro.water",Vector2i(lon*8+i%8-1,lat*8+i/8-1))
                if cells==null:missing+=1
                else:_add("metro.water",Vector2i(lon,lat),cells.get_data())
            var cover:Image=COVER.read(root,Vector2i(lon-1,lat-1),false)
            if cover==null:missing+=1
            else:_add("landcover",Vector2i(lon,lat),cover.get_data())
    _batches(root)
    _models(root)
    var names:=lines.keys()
    names.sort()
    for key in names:print(key," ",lines[key].finish().hex_encode().left(24))
    print("Archive digests ",names.size()," unreadable ",missing)
    quit(1 if missing else 0)

func _cell(x:float,z:float)->Vector2i:
    return Vector2i(floori(119.31+x/100069.349705),floori(26.057-z/110788.866478))

# A directory filled from several shards lists the same pages in another
# order. Nothing is drawn by that order, so the digest does not depend on it.
func _sorted(table:Dictionary)->Array:
    var keys:=table.keys()
    keys.sort()
    return keys

func _batches(root:String)->void:
    var decks=preload("res://bridges.gd").new()
    if decks.open(root,false):
        for key in _sorted(decks.directory):
            var entry:Array=decks.directory[key]
            var file:FileAccess=decks.source.at(entry[2]) if entry.size()>2 else decks.source
            file.seek(entry[0])
            _add("bridges",_cell((key.x+.5)*12000.,(key.y+.5)*12000.),var_to_bytes([key,entry[1]])+file.get_buffer(entry[1]*48))
    decks.free()
    var lamps=preload("res://road_lights.gd").new()
    if lamps.open(root,false):
        var size:float=lamps.EXTENT
        for key in _sorted(lamps.directory):
            var entry:Array=lamps.directory[key]
            var file:FileAccess=lamps.source.at(entry[3]) if entry.size()>3 else lamps.source
            file.seek(entry[0])
            _add("roadlights",_cell((key.x+.5)*size,(key.y+.5)*size),var_to_bytes([key,entry[1]])+file.get_buffer(entry[2]))
    lamps.free()
    var rails=preload("res://railways.gd").new()
    if rails.open(root,false):
        var size:float=rails.PITCH
        for key in _sorted(rails.catalog):
            for page in rails.catalog[key]:
                var file:FileAccess=rails.source.at(page[4]) if page.size()>4 else rails.source
                file.seek(page[0])
                _add("railways",_cell((key.x+.5)*size,(key.y+.5)*size),var_to_bytes([key,page[1],page[2],page[3]])+file.get_buffer(page[1]*64))
    rails.free()

func _models(root:String)->void:
    var town=preload("res://landmarks.gd").new()
    var mesh:=MeshInstance3D.new()
    if town.open(root,null,false,mesh):
        var seen:={}
        var order:=0
        for key in town.nearby:
            for site in town.nearby[key]:
                if seen.has(site.key):continue
                seen[site.key]=true
                order+=1
                for level in ["low","high"]:
                    for record in site[level]:
                        var name_:String=town.site_archive(site)
                        var file:=FileAccess.open(name_,FileAccess.READ)
                        file.seek(int(record[0]))
                        _add("landmarks",Vector2i(floori(site.lon),floori(site.lat)),
                            var_to_bytes([site.key,order,int(record[2]),int(record[3])])+file.get_buffer(int(record[1])))
    mesh.free()
    town.free()
