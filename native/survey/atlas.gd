# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The chapter has its own chart and districts. It never switches the flight world's GEO globals.
const PACKED=preload("res://packed_geometry.gd")
var root:String
var bounds:Rect2
var grid:Vector2i
var coords:Vector2i
var lon_lat:PackedVector2Array
var relief:Texture2D
var network:Texture2D
var towns:Array
var districts:Dictionary={}
var heights:PackedByteArray
var roads:=preload("res://survey/roads.gd").new()

static func texture(path:String)->Texture2D:
    var img:=Image.load_from_file(path)
    if img==null or img.is_empty():return null
    img.generate_mipmaps()
    return ImageTexture.create_from_image(img)

func open(map:Dictionary)->bool:
    root=map.root
    var b:Dictionary=map.frame_m
    bounds=Rect2(b.west,b.south,b.east-b.west,b.north-b.south)
    grid=Vector2i(map.summary.grid[0],map.summary.grid[1])
    var dir:=root+"/region/"
    coords=Vector2i(map.summary.coords[0],map.summary.coords[1])
    var xy:=FileAccess.get_file_as_bytes(dir+"coordinates.bin")
    if coords.x<2 or coords.y<2 or xy.size()!=coords.x*coords.y*8:return false
    lon_lat=PACKED.read(xy,0,coords.x*coords.y,8,PackedVector2Array())
    relief=texture(dir+"relief.webp")
    network=texture(dir+"roads.png")
    if relief==null or network==null or Vector2i(network.get_size())!=grid or Vector2i(relief.get_size())!=grid:return false
    var places:Variant=JSON.parse_string(FileAccess.get_file_as_string(dir+"places.json"))
    var index:Variant=JSON.parse_string(FileAccess.get_file_as_string(root+"/districts/index.json"))
    if not places is Array or not index is Array:return false
    towns=places
    for d in index:
        if not d is Dictionary or not d.has_all(["id","bounds","span","grid","base"]):return false
        districts[d.id]=d
    for site in map.sites:
        if not districts.has(site.id):return false
    return roads.open(dir+"roads.bin") and roads.pages.size()==int(map.summary.road_pages)

func load_relief()->bool:
    if not heights.is_empty():return true
    var bytes:=grid.x*grid.y*2
    var decoded:=FileAccess.get_file_as_bytes(root+"/region/height.bin").decompress(bytes,FileAccess.COMPRESSION_DEFLATE)
    if decoded.size()!=bytes:return false
    heights=decoded
    return true

func sample(x:int,y:int)->float:
    return heights.decode_s16((y*grid.x+x)*2)

# The offline projection owns this lookup. Neither the UI nor the flight origin
# needs to know any central meridian, false easting or map-specific constants.
func geographic(point:Vector2)->Vector2:
    var unit:=(point-bounds.position)/bounds.size
    var p:=Vector2(unit.x,1.-unit.y).clamp(Vector2.ZERO,Vector2.ONE)*Vector2(coords-Vector2i.ONE)
    var cell:=Vector2i(p).min(coords-Vector2i(2,2))
    var i:=cell.y*coords.x+cell.x
    var a:=lon_lat[i].lerp(lon_lat[i+1],p.x-cell.x)
    var b:=lon_lat[i+coords.x].lerp(lon_lat[i+coords.x+1],p.x-cell.x)
    return a.lerp(b,p.y-cell.y)

static func model(path:String)->ArrayMesh:
    var f:=FileAccess.open(path,FileAccess.READ)
    if f==null or f.get_buffer(4).get_string_from_ascii()!="PAC1":return null
    var n:=f.get_32()
    if n<3 or n%3!=0 or n>1000000:return null
    var bytes:=f.get_buffer(f.get_length()-8).decompress(40*n,FileAccess.COMPRESSION_DEFLATE)
    if bytes.size()!=40*n:return null
    var a:=[]
    a.resize(Mesh.ARRAY_MAX)
    a[Mesh.ARRAY_VERTEX]=PACKED.read(bytes,0,n,12,PackedVector3Array())
    a[Mesh.ARRAY_NORMAL]=PACKED.read(bytes,12*n,n,12,PackedVector3Array())
    a[Mesh.ARRAY_COLOR]=PACKED.read(bytes,24*n,n,16,PackedColorArray())
    var result:=ArrayMesh.new()
    result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
    return result
