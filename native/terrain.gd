# SPDX-License-Identifier: GPL-3.0-or-later
extends MeshInstance3D
## Nested grids share edge vertices. Only height and colour pages change
## when travelling between sectors. The mesh is never replaced mid-flight.
const TOWN_SHADE:=preload("res://town_shade.gd")
const GROUND=preload("res://shaders/ground.gdshader")
const GEO=preload("res://geo.gd")
const CIVIL=preload("res://civil_pages.gd")
const WATER_WINDOW=preload("res://water_window.gd")
var use_water_cells:=false
var has_water_table:=false
var sea:={}
var sea_plan:={}
var sea_worker:Thread
var provider:RefCounted
var data_root:String
var ground_material:=ShaderMaterial.new()
const WOODLAND=preload("res://woodland.gd")
var woodland:WOODLAND
var origin:=Vector2i(-500,-500)
var request_origin:=Vector2i.ZERO
var worker:Thread
var coarse:Texture2D
var far_color:Texture2D
var landcover:Texture2D
const COVER=preload("res://land_cover.gd")
var detailed:Texture2D
var city:Texture2D
var district_texture:Texture2D
var district_surface:Texture2D
var regions:Array=[]
var city_glow:Image
var water_bounds:=Rect2()
var light_bounds:=Rect2()
var paged_civil:=false
var corridors:=preload("res://road_window.gd").new()
var use_streets:=false
var street_origin:=Vector2i(-500,-500)
var street_request:=Vector2i.ZERO
var street_worker:Thread
var tree_clearance:Texture2D
var airside:Array=[]
var yard_origin:=Vector2.INF

# The bit mask and the visual downsample are one grid. The NL01 light
# atlas has no geographic header, so identify legacy footprints before LOD.
static func _water_layout(path:String)->Dictionary:
    var input:=FileAccess.open(path,FileAccess.READ)
    if input==null or input.get_buffer(4).get_string_from_ascii()!="WT01":return {}
    var w:=input.get_32()
    var h:=input.get_32()
    var west:=input.get_double()
    var north:=input.get_double()
    var scale:=input.get_double()
    if w<=0 or h<=0 or w>32768 or h>32768 or w%2!=0 or h%2!=0:return {}
    if not is_finite(west) or not is_finite(north) or not is_finite(scale) or scale<=0.:return {}
    if input.get_length()!=36+((w+7)/8)*h:return {}
    return {"w":w/2,"h":h/2,"bounds":Rect2(west,north,w/scale,-h/scale)}

func urban_light(at:GEO)->float:
    if city_glow==null:return 0.
    var px:=(at.lon-light_bounds.position.x)/light_bounds.size.x*city_glow.get_width()-.5
    var py:=(at.lat-light_bounds.position.y)/light_bounds.size.y*city_glow.get_height()-.5
    if px<0. or py<0. or px>=city_glow.get_width()-1 or py>=city_glow.get_height()-1:return 0.
    var x:=floori(px)
    var y:=floori(py)
    var upper:=city_glow.get_pixel(x,y).lerp(city_glow.get_pixel(x+1,y),px-x)
    var lower:=city_glow.get_pixel(x,y+1).lerp(city_glow.get_pixel(x+1,y+1),px-x)
    var color:=upper.lerp(lower,py-y)
    return minf(1.,color.r*3.3+color.g*1.7)*exp(-maxf(0.,at.alt)/4300.)

## Median Sentinel-2 L2A reflectance of pure land cover cells in Fujian and
## Jiangxi, six scenes, in linear red, green and blue.
const FOREST:=Vector3(.034,.046,.028)
const FIELDS:=Vector3(.079,.074,.049)
const TOWN:=Vector3(.114,.102,.087)
const BARE:=Vector3(.121,.107,.080)
var cover_below:Image

## Mean reflectance within about the height of the observer, at least 1.5 km,
## so that crossing a shore is gradual. Alpha is the share of land.
func ground_below(at:GEO)->Color:
    if cover_below==null:return Color(0.,0.,0.,0.)
    var edge:=cover_below.get_width()/3.
    var reach:=clampf(at.alt*1.2,1500.,9000.)
    var dx:=reach/(111320.*cos(deg_to_rad(at.lat)))
    var dy:=reach/110790.
    var sum:=Vector3.ZERO
    var land:=0.
    var total:=0.
    for j in range(-2,3):
        for i in range(-2,3):
            var weight:=exp(-.5*(i*i+j*j)*.6)
            var px:=clampf((at.lon+i*.5*dx-origin.x)*edge-.5,0.,cover_below.get_width()-1.001)
            var py:=clampf((origin.y+3.-at.lat-j*.5*dy)*edge-.5,0.,cover_below.get_height()-1.001)
            var x:=floori(px)
            var y:=floori(py)
            var c:=cover_below.get_pixel(x,y).lerp(cover_below.get_pixel(x+1,y),px-x).lerp(
                cover_below.get_pixel(x,y+1).lerp(cover_below.get_pixel(x+1,y+1),px-x),py-y)
            var dry:=clampf((.96-c.g)/.92,0.,1.)
            var town:=smoothstep(.05,.7,c.a)
            var trees:=c.r*(1.-town)
            var sand:=smoothstep(.45,.95,c.b)*(1.-town)*(1.-c.r)
            var open_:=maxf(0.,1.-town-trees-sand)
            sum+=(FOREST*trees+FIELDS*open_+TOWN*town+BARE*sand)*dry*weight
            land+=dry*weight
            total+=weight
    if land<=.0001:return Color(0.,0.,0.,0.)
    sum/=land
    return Color(sum.x,sum.y,sum.z,land/total)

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

func prepare(root:String,point:Array,low:bool)->Dictionary:
    # This object has not entered the scene tree. Only CPU-side decoding
    # happens on the worker thread. Textures are uploaded by setup().
    data_root=root
    compact=low
    provider=ClassDB.instantiate("FlightAtlas")
    if provider==null or not provider.open(root,preload("res://components/registry.gd").terrain_file(root)):return {}
    var array:PackedFloat32Array=provider.overview()
    var cells:=GEO.atlas_cells(root)
    var overview:=GEO.overview_image(array,cells)
    if overview==null:return {}
    var result:={"atlas":provider,"coarse":overview}
    if FileAccess.file_exists(root+"/terrain/approach.band"):
        var horizon:PackedFloat32Array=provider.horizon()
        var columns:=overview.get_width()
        if horizon.size()%columns!=0 or horizon.size()<=array.size():return {}
        result["horizon"]=Image.create_from_data(columns,horizon.size()/columns,false,Image.FORMAT_RF,horizon.to_byte_array())
    var raster:=load_map(root+"/surface/strait.webp")
    if raster!=null:
        if low:raster.shrink_x2()
        raster.generate_mipmaps()
        result["strait"]=raster
    var water_file:=FileAccess.open(root+"/city/metro.water",FileAccess.READ)
    paged_civil=water_file!=null and water_file.get_buffer(4).get_string_from_ascii() in ["WT02","WT03"]
    # The fallback material already fills the mobile sampler budget.
    use_water_cells=paged_civil and RenderingServer.get_current_rendering_method()=="forward_plus"
    result["paged_civil"]=paged_civil
    var night_file:=root+"/city/night.atlas"
    if FileAccess.file_exists(night_file):
        var stream:=FileAccess.open(night_file,FileAccess.READ)
        if stream.get_buffer(4).get_string_from_ascii()=="NL01":
            var w:=stream.get_32()
            var h:=stream.get_32()
            var bay:=w==5120 and h==5120
            if bay or (w==4096 and (h==3840 or h==3072)):
                var lit:=stream.get_buffer(stream.get_length()-12).decompress(w*h*2,FileAccess.COMPRESSION_DEFLATE)
                if lit.size()==w*h*2:
                    var nights:=Image.create_from_data(w,h,false,Image.FORMAT_RG8,lit)
                    if low:nights.resize(w/2,h/2,Image.INTERPOLATE_BILINEAR)
                    nights.generate_mipmaps()
                    result["lamps"]=nights
                    if bay:
                        result["light_bounds"]=Rect2(117.75,27.125,3.,-3.)
                    else:
                        result["light_bounds"]=Rect2(118.25,27.125,2.5,-2.25) if h==3840 else Rect2(118.25,26.75,2.5,-1.75)
    for region in ["fuzhou","towns"]:
        var photo:=load_map(root+"/surface/"+region+".webp")
        if photo==null:return {}
        var mask:Image
        if region=="fuzhou":
            var source:=FileAccess.open(root+"/city/fuzhou.sfc",FileAccess.READ)
            if source==null or source.get_buffer(4).get_string_from_ascii()!="SF01":return {}
            var w:=source.get_32()
            var h:=source.get_32()
            if w!=8000 or h!=6000:return {}
            var blob:=source.get_buffer(source.get_length()-12).decompress(w*h*2,FileAccess.COMPRESSION_DEFLATE)
            if blob.size()!=w*h*2:return {}
            mask=Image.create_from_data(w,h,false,Image.FORMAT_RG8,blob)
        else:
            var tw:=photo.get_width()
            var th:=photo.get_height()
            var path:=root+"/city/towns.grid"
            if FileAccess.file_exists(path):
                var raw:=FileAccess.get_file_as_bytes(path).decompress(tw*th*2,FileAccess.COMPRESSION_DEFLATE)
                if raw.size()!=tw*th*2:return {}
                mask=Image.create_from_data(tw,th,false,Image.FORMAT_RG8,raw)
            else:mask=Image.create_empty(4,5,false,Image.FORMAT_RG8)
        if compact:
            var target_h:=2048 if region=="fuzhou" else roundi(2048.*float(photo.get_height())/float(photo.get_width()))
            photo.resize(2048,target_h,Image.INTERPOLATE_BILINEAR)
            mask.resize(2048,target_h,Image.INTERPOLATE_BILINEAR)
        photo.generate_mipmaps()
        mask.generate_mipmaps()
        result[region]=photo
        result[region+"_mask"]=mask
    var walls:=load_map(root+"/surface/city-shade.webp")
    if walls!=null:
        walls.convert(Image.FORMAT_R8)
        if compact:walls.resize(walls.get_width()/2,walls.get_height()/2,Image.INTERPOLATE_BILINEAR)
        result["walls"]=walls
    var location:=GEO.new()
    location.set_origin(point)
    # The shared map limits are set later, on the main thread.
    result["tiles"]=_pages(_window(location,cells))
    if result.tiles.is_empty():return {}
    if not paged_civil and FileAccess.file_exists(root+"/city/metro.grid"):
        var compressed:=FileAccess.get_file_as_bytes(root+"/city/metro.grid")
        var grid:=_water_layout(root+"/city/metro.water")
        if grid.is_empty():return {}
        var hw:=int(grid.w)
        var hh:=int(grid.h)
        var water:=compressed.decompress(hw*hh,FileAccess.COMPRESSION_DEFLATE)
        if water.size()!=hw*hh:return {}
        result["water_bounds"]=grid.bounds
        var hydrology:=Image.create_from_data(hw,hh,false,Image.FORMAT_R8,water)
        if compact:hydrology.resize(hw/2,hh/2,Image.INTERPOLATE_BILINEAR)
        hydrology.generate_mipmaps()
        result["hydrology"]=hydrology
    return result

func _yards(root:String)->void:
    var profiles:=root+"/airfield-guide/approach.json"
    if not FileAccess.file_exists(profiles):return
    var layout:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(profiles))
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(root+"/airfields.json"))
    for r in fields:
        var pair:Array=layout.get(str(r.id)+"-"+str(r.end),[])
        if pair.is_empty():continue
        var areas:Array=pair[0].get("grounds",[])
        if not areas.is_empty():airside.append([r,GEO.bearing(r.heading),areas])

func _yard_uniforms(geo:GEO)->void:
    var centre:=Vector2(geo.lon,geo.lat)
    if yard_origin==centre:return
    yard_origin=centre
    var axes:=PackedVector4Array()
    var bounds:=PackedVector4Array()
    for apron in airside:
        var runway:Dictionary=apron[0]
        if absf(geo.lon-runway.lon)>.16 or absf(geo.lat-runway.lat)>.15:continue
        var start:=geo.delta(runway.lat,runway.lon,runway.alt,false)
        var direction:Vector3=apron[1]
        for rect in apron[2]:
            if axes.size()>=12:break
            axes.append(Vector4(start.x,start.z,direction.x,direction.z))
            bounds.append(Vector4(rect[0],rect[1],rect[2],rect[3]))
    ground_material.set_shader_parameter("yard_count",axes.size())
    if not axes.is_empty():
        axes.resize(12)
        bounds.resize(12)
        ground_material.set_shader_parameter("yard_axes",axes)
        ground_material.set_shader_parameter("yard_bounds",bounds)

func setup(root:String,geo:GEO,runway:Dictionary,noise:Texture2D,_weather:Texture2D,low:bool,decoded:Dictionary={}) -> bool:
    _yards(root)
    data_root=root
    compact=low
    size_m=48 if compact else 80
    field=runway
    var pages:=decoded if not decoded.is_empty() else prepare(root,geo.origin,low)
    if pages.is_empty():return false
    provider=pages.atlas
    paged_civil=pages.get("paged_civil",false)
    use_streets=CIVIL.SHARDS.installed(root+"/city/streets.grid")
    if pages.has("strait"):
        preload("res://navmap.gd").install_satellite(pages.strait)
        pages.erase("strait")
    coarse=ImageTexture.create_from_image(pages.coarse)
    GEO.use_map(root)
    city=ImageTexture.create_from_image(pages.fuzhou)
    district_texture=ImageTexture.create_from_image(pages.towns)
    district_surface=ImageTexture.create_from_image(pages.towns_mask)
    regions=JSON.parse_string(FileAccess.get_file_as_string(root+"/city/regions.json"))
    if regions.size()>64:
        push_error("District atlas exceeds shader capacity")
        return false
    water_bounds=pages.get("water_bounds",Rect2(0,0,1,1))
    light_bounds=pages.get("light_bounds",water_bounds)
    ground_material.shader=GROUND
    if pages.has("lamps"):
        ground_material.set_shader_parameter("night_atlas",ImageTexture.create_from_image(pages.lamps))
        city_glow=pages.lamps.duplicate()
        city_glow.resize(160,120,Image.INTERPOLATE_TRILINEAR)
    if pages.has("hydrology"):
        ground_material.set_shader_parameter("rivers",ImageTexture.create_from_image(pages.hydrology))
    ground_material.set_shader_parameter("towns",district_texture)
    ground_material.set_shader_parameter("district_mask",district_surface)
    ground_material.set_shader_parameter("streets",ImageTexture.create_from_image(pages.fuzhou_mask))
    ground_material.set_shader_parameter("downtown",city)
    ground_material.set_shader_parameter("atlas",ImageTexture.create_from_image(pages.horizon) if pages.has("horizon") else coarse)
    ground_material.set_shader_parameter("grain",noise)
    if pages.has("walls"):TOWN_SHADE.install(pages.walls)
    ground_material.set_shader_parameter("rim",float(size_m))
    var crowns:=Image.new()
    var tile:=root+"/surface/canopy.webp"
    if FileAccess.file_exists(tile) and crowns.load_webp_from_buffer(FileAccess.get_file_as_bytes(tile))==OK:
        crowns.convert(Image.FORMAT_RGBA8)
        crowns.generate_mipmaps()
        ground_material.set_shader_parameter("crown_map",ImageTexture.create_from_image(crowns))
        ground_material.set_shader_parameter("has_canopy",true)
    mesh=_mesh(size_m)
    cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    material_override=ground_material
    woodland=WOODLAND.new()
    woodland.setup(compact)
    add_child(woodland)
    _commit(pages.tiles)
    corridors.open(root,ground_material,compact)
    if corridors.poll(geo,origin,true)<0:return false
    if use_streets and _streets(geo,true)<0:return false
    return ready_for_draw

func _key(geo:GEO) -> Vector2i:
    return _window(geo,Rect2i(int(GEO.atlas_west),int(GEO.south),int(GEO.east-GEO.atlas_west),int(GEO.north-GEO.south)))

func _window(geo:GEO,cells:Rect2i) -> Vector2i:
    # Approach pages start one degree outside the atlas. Never pin an
    # aircraft near the edge outside the detailed tiles.
    return Vector2i(clampi(floori(geo.lon)-1,cells.position.x-1,cells.end.x-2),
        clampi(floori(geo.lat)-1,cells.position.y-1,cells.end.y-1))

func _street_map()->void:
    var delta:=Vector2(origin)-Vector2(street_origin+Vector2i(0,3))/8.
    ground_material.set_shader_parameter("street_map",Vector4(delta.x,delta.y,8./3.,-8./3.))

static func _nearby(root:String,tile:Vector2i,low:bool,water_cells:=false)->Dictionary:
    # Replace all the small-scale maps in one transaction. Adjacent
    # shore and street pixels must use the same geographic window.
    var images:={}
    for layer in [["local_streets","streets.grid","SC02"],["littoral","littoral.grid","SH01"],
                  ["grounds","grounds.grid","FG01"],["tree_clearance","tree-clearance.grid","TF01"]]:
        var target:String=root+"/city/"+layer[1]
        if layer[0]!="local_streets" and not FileAccess.file_exists(target):continue
        var img:=CIVIL.read(target,layer[2],tile,low)
        if img==null:return {}
        images[layer[0]]=img
    if water_cells:
        var coverage:=WATER_WINDOW.read(root+"/city/metro.water",tile)
        if coverage==null:return {}
        images["water_cells"]=coverage
    return _textures(images,images.keys())

# Converting and copying one large mosaic takes tens of milliseconds. The
# engine accepts new textures from any thread, so the producer that decoded
# the pages also uploads them. The scene thread only exchanges references.
static func _textures(images:Dictionary,layers:Array)->Dictionary:
    for key in layers:
        if images.has(key):images[key]=ImageTexture.create_from_image(images[key])
    return images

func _streets(geo:GEO,exact:bool)->int:
    # Street pages span one eighth degree. Crossing a street boundary
    # never causes a reread of the much larger height and water images.
    if not use_streets:return 1
    var target:=Vector2i(floori(geo.lon*8.)-1,floori(geo.lat*8.)-1)
    if street_worker!=null:
        if street_worker.is_alive():return 0
        var mask:Dictionary=street_worker.wait_to_finish()
        street_worker=null
        if mask.is_empty():
            push_error("Could not load nearby landscape pages")
            use_streets=false
            return -1
        if street_request==target:
            street_origin=target
            ground_material.set_shader_parameter("has_grounds",mask.has("grounds"))
            if use_water_cells:ground_material.set_shader_parameter("has_water_cells",mask.has("water_cells"))
            for key in mask:
                if key=="tree_clearance":tree_clearance=mask[key]
                else:ground_material.set_shader_parameter(key,mask[key])
            _street_map()
    if street_origin==target:return 1
    if not exact and absf(geo.lon*8.-street_origin.x-1.5)<.63 and absf(geo.lat*8.-street_origin.y-1.5)<.63:
        return 1
    street_request=target
    street_worker=Thread.new()
    var load_mask:=_nearby.bind(data_root,target,compact,use_water_cells)
    if street_worker.start(load_mask,Thread.PRIORITY_LOW)!=OK:
        street_worker=null
        return -1
    return 0

func _pages(start:Vector2i) -> Dictionary:
    # This runs on a producer thread after the initial synchronous load. No
    # node or material is touched. region() leaves the page cache of the
    # provider alone, which the main thread uses for single heights.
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
    var images:={"map":tiles,"height":data,"origin":start}
    var ecology:=COVER.read(data_root,start,compact)
    if ecology!=null:
        images["landcover"]=ecology
        var small:Image=ecology.duplicate()
        small.resize(420,420,Image.INTERPOLATE_TRILINEAR)
        if small.has_mipmaps():small.clear_mipmaps()
        images["below"]=small
    if paged_civil:
        var water:=CIVIL.read(data_root+"/city/metro.grid","WG02",start,compact)
        var lights:=CIVIL.read(data_root+"/city/night.atlas","NL02",start,compact)
        if water==null or lights==null:return {}
        var glow:Image=lights.duplicate()
        glow.resize(160,120,Image.INTERPOLATE_TRILINEAR)
        images["water"]=water
        images["lights"]=lights
        images["glow"]=glow
    if use_water_cells:
        var table:Array=provider.waters(start.x,start.y)
        if table.size()==2:
            var n:=roundi(sqrt(table[0].size()/4.))
            images["flow"]=Image.create_from_data(n,n,false,Image.FORMAT_RGBA8,table[0])
            images["mixture"]=Image.create_from_data(n,n,false,Image.FORMAT_RGB8,table[1])
            var shore:PackedByteArray=provider.shore(heights,2701,2701,start.x,start.y)
            if shore.size()!=2701*2701*2:return {}
            images["shore"]=Image.create_from_data(2701,2701,false,Image.FORMAT_RG8,shore)
    return _textures(images,["map","height","landcover","water","lights","flow","mixture","shore"])

func _commit(data:Dictionary) -> void:
    if data.is_empty():
        push_error("Invalid terrain pages")
        return
    origin=data.origin
    if use_streets:_street_map()
    corridors.rebase(origin)
    detailed=data.height
    far_color=data.map
    ground_material.set_shader_parameter("detailed",detailed)
    ground_material.set_shader_parameter("satellite",far_color)
    cover_below=data.get("below")
    if data.has("landcover"):
        landcover=data.landcover
        ground_material.set_shader_parameter("landcover",landcover)
    ground_material.set_shader_parameter("has_cover",data.has("landcover"))
    ground_material.set_shader_parameter("coarse_offset",Vector2(origin-Vector2i(int(GEO.atlas_west),int(GEO.south))))
    if paged_civil:
        water_bounds=Rect2(origin.x,origin.y+3,3.,-3.)
        light_bounds=water_bounds
        city_glow=data.glow
        ground_material.set_shader_parameter("rivers",data.water)
        ground_material.set_shader_parameter("night_atlas",data.lights)
    if data.has("flow"):
        ground_material.set_shader_parameter("water_flow",data.flow)
        ground_material.set_shader_parameter("water_mix",data.mixture)
        ground_material.set_shader_parameter("shore_map",data.shore)
    has_water_table=data.has("flow")
    _place_sea()
    for layer in ["water","light"]:
        var area:=water_bounds if layer=="water" else light_bounds
        var delta:=Vector2(origin)-area.position
        ground_material.set_shader_parameter(layer+"_map",Vector4(delta.x,delta.y,1./area.size.x,1./area.size.y))
    ground_material.set_shader_parameter("city_origin",Vector2(119.17066666666667-origin.x,25.91466666666667-origin.y))
    var bounds:=PackedVector4Array()
    for place in regions:
        var basis_:=GEO.new()
        basis_.set_origin([place.lat,place.lon,0.])
        bounds.append(Vector4(place.lon-origin.x,place.lat-origin.y,basis_.east_scale/place.width,-basis_.north_scale/place.height))
    bounds.resize(64)
    ground_material.set_shader_parameter("districts",bounds)
    ground_material.set_shader_parameter("district_count",regions.size())
    ground_material.set_shader_parameter("town_rows",float(maxi(1,ceili(float(regions.size())/4.))))
    ready_for_draw=true

# The waves of this weather, as the contacts feel them. Heights live in a
# coarse map of the chart, the wave trains are the same everywhere.
# They take a tenth of a second or more, so a worker raises them. The old
# waves stay until the new ones are there.
func prepare_sea(plan:Dictionary)->void:
    if sea_worker!=null and not sea_worker.is_alive():_take_sea()
    if not use_water_cells or plan==sea_plan or sea_worker!=null:return
    sea_plan=plan.duplicate()
    sea_worker=Thread.new()
    if sea_worker.start(provider.sea_state.bind(sea_plan))!=OK:
        sea_worker=null
        sea_plan={}

# For the end of loading and for tests: wait until the waves are in place.
func settle_sea()->void:
    if sea_worker!=null:_take_sea()

func _take_sea()->void:
    var raised:Dictionary=sea_worker.wait_to_finish()
    sea_worker=null
    if raised.is_empty():return
    sea=raised
    var state:PackedFloat32Array=sea.state
    var chart:=Image.create_from_data(sea.width,sea.height,false,Image.FORMAT_RGBAF,state.to_byte_array())
    chart.convert(Image.FORMAT_RGBAH)
    ground_material.set_shader_parameter("sea_state",ImageTexture.create_from_image(chart))
    var share:=PackedVector4Array()
    for i in sea.share.size()/4:
        share.append(Vector4(sea.share[4*i],sea.share[4*i+1],sea.share[4*i+2],sea.share[4*i+3]))
    ground_material.set_shader_parameter("wave_share",share)
    var ripples:=Image.create_from_data(256,256,false,Image.FORMAT_RG8,sea.ripples)
    ripples.generate_mipmaps()
    ground_material.set_shader_parameter("ripple_map",ImageTexture.create_from_image(ripples))
    # One heading for the whole flight. Turning with each gust, the pattern
    # would swing around a far origin.
    var heading:=Vector2.ZERO
    for i in 24:heading+=Vector2(sea.trains[8*i],sea.trains[8*i+1]).normalized()
    ground_material.set_shader_parameter("ripple_axis",heading.normalized())
    _place_sea()

func _place_sea()->void:
    ground_material.set_shader_parameter("has_waters",has_water_table and not sea.is_empty())
    if sea.is_empty():return
    ground_material.set_shader_parameter("sea_map",Vector4(origin.x-sea.west,origin.y-sea.south,
        float(sea.cells)/sea.width,float(sea.cells)/sea.height))

# Phases are taken at the origin of the scene in double precision. Far from
# the meridian of the scene the map scale differs by parts in a thousand.
func _roll(geo:GEO,time:float)->void:
    if sea.is_empty():return
    var trains:PackedFloat64Array=sea.trains
    var x:=(geo.lon-119.)*100120.
    var z:=(26.-geo.lat)*110790.
    var now:=PackedVector4Array()
    # Every train is followed by its group pattern.
    for i in trains.size()/4:
        var e:=trains[4*i]
        var s:=trains[4*i+1]
        now.append(Vector4(e*100120./geo.east_scale,s*110790./geo.north_scale,
            fposmod(e*x+s*z-trains[4*i+2]*time+trains[4*i+3],TAU),0.))
    ground_material.set_shader_parameter("wave_train",now)

# Poll from the main thread while leaving the displayed patch intact.
# An obsolete producer must finish before this atlas cache can be reused.
func prepare_position(point:Array)->int:
    var target:=GEO.new()
    target.anchor_cell(point)
    var streets:=_streets(target,true)
    var arterials:=corridors.poll(target,origin,true)
    if streets<0 or arterials<0:return -1
    var key:=_key(target)
    if worker!=null:
        if worker.is_alive():return 0
        var result:Dictionary=worker.wait_to_finish()
        worker=null
        if key==request_origin:
            if result.is_empty():return -1
            _commit(result)
    if origin==key:return mini(streets,arterials)
    request_origin=key
    worker=Thread.new()
    if worker.start(_pages.bind(key),Thread.PRIORITY_LOW)!=OK:
        worker=null
        return -1
    return 0

func sync(geo:GEO,time:float,atmosphere:Dictionary) -> void:
    if not ready_for_draw:
        return
    _streets(geo,false)
    corridors.poll(geo,origin,false)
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
    if atmosphere.has("sea_plan"):prepare_sea(atmosphere.sea_plan)
    _roll(geo,time)
    m.set_shader_parameter("rain_rate",atmosphere.get("rain_rate",0.))
    m.set_shader_parameter("breeze",atmosphere.get("breeze",Vector2.ZERO))
    for key in ["sunlight","night","cloud_cover","haze","extinction","cloud_floor"]:
        m.set_shader_parameter(key,atmosphere[key])
    var wet:float=atmosphere.surface_wetness.call(geo.lon,geo.lat) if atmosphere.has("surface_wetness") else 0.
    m.set_shader_parameter("surface_wetness",wet)
    var origin_pt:=geo.delta(field.lat,field.lon,field.alt,false)
    var direction:=GEO.bearing(field.heading)
    m.set_shader_parameter("runway_origin",Vector2(origin_pt.x,origin_pt.z))
    m.set_shader_parameter("runway_axis",Vector2(direction.x,direction.z))
    m.set_shader_parameter("runway_dims",Vector3(field.length,field.width,field.alt))
    _yard_uniforms(geo)
    if is_instance_valid(woodland):woodland.sync(self,geo)

func _exit_tree() -> void:
    corridors.close()
    if sea_worker!=null:
        sea_worker.wait_to_finish()
        sea_worker=null
    if street_worker!=null:
        street_worker.wait_to_finish()
        street_worker=null
    if worker!=null:
        worker.wait_to_finish()
        worker=null
