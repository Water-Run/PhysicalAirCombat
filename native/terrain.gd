# SPDX-License-Identifier: GPL-3.0-or-later
extends MeshInstance3D
## Nested grids share edge vertices. Only height and colour pages change
## when travelling between sectors. The mesh is never replaced mid-flight.
const GROUND=preload("res://shaders/ground.gdshader")
const GEO=preload("res://geo.gd")
var provider:RefCounted
var data_root:String
var ground_material:=ShaderMaterial.new()
var origin:=Vector2i(-500,-500)
var request_origin:=Vector2i.ZERO
var worker:Thread
var coarse:Texture2D
var far_color:Texture2D
var detailed:Texture2D
var city:Texture2D
var district_texture:Texture2D
var district_surface:Texture2D
var regions:Array=[]
var field:Dictionary
var compact:=false
var size_m:=80
var ready_for_draw:=false

func load_map(path:String) -> Image:
    var image:=Image.new()
    if not FileAccess.file_exists(path) or image.load_webp_from_buffer(FileAccess.get_file_as_bytes(path))!=OK:
        return null
    image.convert(Image.FORMAT_RGB8)
    return image

func _mesh(rim:int) -> ArrayMesh:
    var vertices:=PackedVector3Array()
    var grid:=PackedVector2Array()
    var indices:=PackedInt32Array()
    var width:=rim*2+1
    var rows:=10 if not compact else 9
    for ring in rows:
        var stride:=float(1<<ring)*(8. if not compact else 16.)
        var begin:=vertices.size()
        for z in range(-rim,rim+1):
            for x in range(-rim,rim+1):
                vertices.append(Vector3(x*stride,stride,z*stride))
                grid.append(Vector2(x,z))
                if x==rim or z==rim:
                    continue
                if ring>0 and x>=-rim/2 and x<rim/2 and z>=-rim/2 and z<rim/2:
                    continue
                var v:=begin+(z+rim)*width+(x+rim)
                indices.append_array(PackedInt32Array([v,v+1,v+width,v+1,v+width+1,v+width]))
    var arrays:=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=vertices
    arrays[Mesh.ARRAY_TEX_UV]=grid
    arrays[Mesh.ARRAY_INDEX]=indices
    var maps:=ArrayMesh.new()
    maps.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    maps.custom_aabb=AABB(Vector3(-420000,-49000,-420000),Vector3(840000,94000,840000))
    return maps

func setup(root:String,geo:GEO,runway:Dictionary,noise:Texture2D,weather:Texture2D,low:bool) -> bool:
    data_root=root
    compact=low
    size_m=48 if compact else 80
    field=runway
    provider=ClassDB.instantiate("FlightAtlas")
    if provider==null or not provider.open(root):
        return false
    var array: PackedFloat32Array=provider.overview()
    coarse=ImageTexture.create_from_image(Image.create_from_data(751,601,false,Image.FORMAT_RF,array.to_byte_array()))
    var image:=load_map(root+"/surface/fuzhou.webp")
    if image==null:
        return false
    if compact:
        image.resize(2048,2048,Image.INTERPOLATE_BILINEAR)
    image.generate_mipmaps()
    city=ImageTexture.create_from_image(image)
    var roads:=FileAccess.open(root+"/city/fuzhou.sfc",FileAccess.READ)
    if roads==null or roads.get_buffer(4).get_string_from_ascii()!="SF01":
        return false
    var w:=roads.get_32()
    var h:=roads.get_32()
    if w!=8000 or h!=6000:
        return false
    var blob:=roads.get_buffer(roads.get_length()-12).decompress(w*h*2,FileAccess.COMPRESSION_DEFLATE)
    if blob.size()!=w*h*2:
        return false
    var streets:=Image.create_from_data(w,h,false,Image.FORMAT_RG8,blob)
    if compact:
        streets.resize(2048,1536,Image.INTERPOLATE_BILINEAR)
    streets.generate_mipmaps()
    if not _towns(root):return false
    ground_material.shader=GROUND
    ground_material.set_shader_parameter("towns",district_texture)
    ground_material.set_shader_parameter("district_mask",district_surface)
    ground_material.set_shader_parameter("streets",ImageTexture.create_from_image(streets))
    ground_material.set_shader_parameter("downtown",city)
    ground_material.set_shader_parameter("atlas",coarse)
    ground_material.set_shader_parameter("grain",noise)
    ground_material.set_shader_parameter("climate",weather)
    ground_material.set_shader_parameter("rim",float(size_m))
    mesh=_mesh(size_m)
    cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    material_override=ground_material
    _commit(_pages(_key(geo)))
    return ready_for_draw

func _towns(root:String)->bool:
    var atlas:=load_map(root+"/surface/towns.webp")
    if atlas==null:return false
    var map_path:=root+"/city/towns.grid"
    var mask:Image
    if FileAccess.file_exists(map_path):
        var data:=FileAccess.get_file_as_bytes(map_path).decompress(5120*3840*2,FileAccess.COMPRESSION_DEFLATE)
        mask=Image.create_from_data(5120,3840,false,Image.FORMAT_RG8,data)
    else:
        mask=Image.create_empty(4,3,false,Image.FORMAT_RG8)
    if compact:
        atlas.resize(2048,1536,Image.INTERPOLATE_BILINEAR)
        mask.resize(2048,1536,Image.INTERPOLATE_BILINEAR)
    atlas.generate_mipmaps()
    mask.generate_mipmaps()
    district_texture=ImageTexture.create_from_image(atlas)
    district_surface=ImageTexture.create_from_image(mask)
    regions=JSON.parse_string(FileAccess.get_file_as_string(root+"/city/regions.json"))
    return true

func _key(geo:GEO) -> Vector2i:
    return Vector2i(clampi(floori(geo.lon)-1,114,123),clampi(floori(geo.lat)-1,20,27))

func _pages(start:Vector2i) -> Dictionary:
    # This runs on a producer thread after the initial synchronous load.
    # Only CPU-side images and this provider's private page cache are touched.
    var heights: PackedFloat32Array=provider.region(start.x,start.y,3,3)
    if heights.size()!=2701*2701:
        return {}
    var data:=Image.create_from_data(2701,2701,false,Image.FORMAT_RF,heights.to_byte_array())
    var edge:=768 if compact else 1500
    var tiles:=Image.create_empty(edge*3,edge*3,false,Image.FORMAT_RGB8)
    tiles.fill(Color("12414e"))
    for y in 3:
        for x in 3:
            var key_:="N%02dE%03d.webp"%[start.y+y,start.x+x]
            var src:=load_map(data_root+"/surface/"+key_)
            if src==null:
                continue
            if src.get_width()!=edge:
                src.resize(edge,edge,Image.INTERPOLATE_BILINEAR)
            tiles.blit_rect(src,Rect2i(0,0,edge,edge),Vector2i(x*edge,(2-y)*edge))
    tiles.generate_mipmaps()
    return {"map":tiles,"height":data,"origin":start}

func _commit(data:Dictionary) -> void:
    if data.is_empty():
        push_error("Invalid terrain pages")
        return
    origin=data.origin
    var a:Image=data.height
    var b:Image=data.map
    detailed=ImageTexture.create_from_image(a)
    far_color=ImageTexture.create_from_image(b)
    ground_material.set_shader_parameter("detailed",detailed)
    ground_material.set_shader_parameter("satellite",far_color)
    ground_material.set_shader_parameter("coarse_offset",Vector2(origin-Vector2i(115,21)))
    ground_material.set_shader_parameter("city_origin",Vector2(119.17066666666667-origin.x,25.91466666666667-origin.y))
    var bounds:=PackedVector4Array()
    for place in regions:
        var basis_:=GEO.new()
        basis_.set_origin([place.lat,place.lon,0.])
        bounds.append(Vector4(place.lon-origin.x,place.lat-origin.y,basis_.east_scale/place.width,-basis_.north_scale/place.height))
    ground_material.set_shader_parameter("districts",bounds)
    ready_for_draw=true

func sync(geo:GEO,time:float,atmosphere:Dictionary) -> void:
    if not ready_for_draw:
        return
    if worker!=null and not worker.is_alive():
        var result:Dictionary=worker.wait_to_finish()
        worker=null
        _commit(result)
    if worker==null and _key(geo)!=origin and (absf(geo.lon-origin.x-1.5)>.64 or absf(geo.lat-origin.y-1.5)>.64):
        request_origin=_key(geo)
        worker=Thread.new()
        if worker.start(_pages.bind(request_origin),Thread.PRIORITY_LOW)!=OK:
            worker=null
    var m:=ground_material
    m.set_shader_parameter("patch",Vector2(geo.lon-origin.x,geo.lat-origin.y))
    m.set_shader_parameter("origin_height",geo.alt)
    m.set_shader_parameter("phase",geo.phase(65536.))
    m.set_shader_parameter("scales",Vector2(geo.east_scale,geo.north_scale))
    m.set_shader_parameter("latitude_factor",tan(deg_to_rad(geo.lat))*.5*PI/180.)
    m.set_shader_parameter("sim_clock",time)
    for key in ["sunlight","night","cloud_cover","haze","extinction","weather_uv","cloud_floor"]:
        m.set_shader_parameter(key,atmosphere[key])
    var origin_pt:=geo.delta(field.lat,field.lon,field.alt,false)
    var direction:=GEO.bearing(field.heading)
    m.set_shader_parameter("runway_origin",Vector2(origin_pt.x,origin_pt.z))
    m.set_shader_parameter("runway_axis",Vector2(direction.x,direction.z))
    m.set_shader_parameter("runway_dims",Vector3(field.length,field.width,field.alt))

func _exit_tree() -> void:
    if worker!=null:
        worker.wait_to_finish()
        worker=null
