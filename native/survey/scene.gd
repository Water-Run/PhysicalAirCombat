# SPDX-License-Identifier: GPL-3.0-or-later
extends TextureRect
## Orbit camera and light have a private World3D. No flight scene, solver or global map state.
const ATLAS=preload("res://survey/atlas.gd")
const CHART=preload("res://survey/chart.gd")
const ROADS=preload("res://survey/roads.gd")
var viewport:=SubViewport.new()
var camera:=Camera3D.new()
var focus:Vector3
var distance:float
var bearing:=.56
var pitch:=.62
var span:Vector2
var district:=false
var road_layer:SubViewport
var heights:PackedFloat32Array
var count:int

class DrapedChart extends Node2D:
    var source:ATLAS
    var window:Rect2
    var network:bool
    var fields:Array
    func _draw()->void:
        CHART.paint(self,source,window,Rect2(0,0,1536,1536),network,true)
        CHART.strips(self,window,Rect2(0,0,1536,1536),fields)

class Streets extends Node2D:
    var ground:Texture2D
    var metres:float
    var bounds:Rect2
    var roads:=ROADS.new()
    func _draw()->void:
        var side:=get_viewport_rect().size
        draw_texture_rect(ground,Rect2(Vector2.ZERO,side),false)
        var lines:=[]
        var scale:=side/bounds.size*Vector2(1,-1)
        var transform:=Transform2D(Vector2(scale.x,0),Vector2(0,scale.y),Vector2(0,side.y)-bounds.position*scale)
        for line in roads.visible(bounds):
            lines.append([line[0],transform*line[1],line[2],line[3]])
        # Draw shoulders first so adjoining ways don't stripe each other's junctions.
        for line in lines:
            var width:float=(line[3]+2.6)*side.x/metres
            draw_polyline(line[1],Color("c9c0ae"),width,true)
        for line in lines:
            var width:float=line[3]*side.x/metres
            draw_polyline(line[1],Color("88898a") if line[2]&1 else Color("65686b"),width,true)
            if line[0] in [1,2,3]:draw_polyline(line[1],Color("d4bb80"),1.,true)

func _init()->void:
    expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    mouse_default_cursor_shape=Control.CURSOR_DRAG
    viewport.own_world_3d=true
    viewport.msaa_3d=Viewport.MSAA_2X
    viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
    add_child(viewport)
    viewport.add_child(camera)
    texture=viewport.get_texture()
    resized.connect(_resize)

func _resize()->void:
    viewport.size=Vector2i(size.max(Vector2(1,1)))
    viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

func _lighting()->void:
    var env:=Environment.new()
    env.background_mode=Environment.BG_COLOR
    env.background_color=Color("a4c9e2")
    env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color=Color("d7e4f6")
    env.ambient_light_energy=.66
    env.fog_enabled=true
    env.fog_light_color=env.background_color
    env.fog_density=.00048 if district else .000011
    camera.environment=env
    camera.fov=46.
    camera.near=.75 if district else 100.
    camera.far=5000. if district else 220000.
    var sun:=DirectionalLight3D.new()
    sun.light_color=Color("ffedcf")
    sun.light_energy=1.12
    sun.rotation_degrees=Vector3(-42.,-38.,0)
    sun.shadow_enabled=district
    sun.directional_shadow_max_distance=1200.
    viewport.add_child(sun)

func _instance(label:String,mesh:ArrayMesh,material:StandardMaterial3D)->void:
    var item:=MeshInstance3D.new()
    item.name=label
    item.mesh=mesh
    item.material_override=material
    viewport.add_child(item)

func _ground(surface:Texture2D)->void:
    var v:=PackedVector3Array()
    var uv:=PackedVector2Array()
    var normals:=PackedVector3Array()
    var idx:=PackedInt32Array()
    var step:=span/(count-1)
    for row in count:
        for col in count:
            var i:=row*count+col
            var p:=Vector2(col,row)/(count-1)
            v.append(Vector3((p.x-.5)*span.x,heights[i],(p.y-.5)*span.y))
            uv.append(p)
            var dx:=heights[mini(i+1,row*count+count-1)]-heights[maxi(i-1,row*count)]
            var dz:=heights[mini(i+count,(count-1)*count+col)]-heights[maxi(i-count,col)]
            normals.append(Vector3(-dx/step.x,2,-dz/step.y).normalized())
            if row<count-1 and col<count-1:
                idx.append_array(PackedInt32Array([i,i+1,i+count,i+count,i+1,i+count+1]))
    var arrays:=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=v
    arrays[Mesh.ARRAY_TEX_UV]=uv
    arrays[Mesh.ARRAY_NORMAL]=normals
    arrays[Mesh.ARRAY_INDEX]=idx
    var mesh:=ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    var mat:=StandardMaterial3D.new()
    mat.albedo_texture=surface
    mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC if district else BaseMaterial3D.TEXTURE_FILTER_LINEAR
    mat.roughness=1.
    _instance("Terrain",mesh,mat)

func site(source:ATLAS,entry:Dictionary)->bool:
    district=true
    var d:Dictionary=source.districts[entry.id]
    span=Vector2(d.span[0],d.span[1])
    count=int(d.grid)
    var path:=source.root+"/districts/"+str(entry.id)+"/"
    var terrain:=ATLAS.texture(path+"surface.webp")
    if terrain==null or count<2 or count>512:return false
    var samples:=FileAccess.get_file_as_bytes(path+"height.bin").decompress(count*count*2,FileAccess.COMPRESSION_DEFLATE)
    if samples.size()!=count*count*2:return false
    for i in count*count:heights.append(samples.decode_s16(2*i))
    var streets:=Streets.new()
    if not streets.roads.open(path+"roads.bin"):
        streets.free()
        return false
    var b:Array=d.bounds
    streets.bounds=Rect2(b[0],b[1],b[2]-b[0],b[3]-b[1])
    streets.metres=span.x
    streets.ground=terrain
    _drape(streets,3072)
    var walls:=StandardMaterial3D.new()
    walls.vertex_color_use_as_albedo=true
    walls.vertex_color_is_srgb=true
    walls.roughness=.84
    for key in ["blocks","landmark"]:
        var mesh:=ATLAS.model(path+key+".bin")
        if mesh==null:return false
        _instance(key,mesh,walls)
    focus=Vector3(0,d.base+entry.height*.37,0)
    distance=clampf(maxf(entry.height*2.45,maxf(entry.width,entry.depth)*1.83),116.,725.)
    bearing+=deg_to_rad(-entry.yaw)
    _lighting()
    _pose()
    return true

func region(source:ATLAS,point:Vector2,network:bool,fields:Array=[],near_field:=false)->bool:
    if not source.load_relief():return false
    var step:=source.bounds.size/Vector2(source.grid-Vector2i.ONE)
    var cell:=Vector2i(((point-source.bounds.position)/step).round())
    cell.y=source.grid.y-1-cell.y
    count=161
    var corner:=(cell-Vector2i.ONE*(count>>1)).clamp(Vector2i.ZERO,source.grid-Vector2i(count,count))
    var bounds:=Rect2(source.bounds.position+Vector2(corner.x,source.grid.y-count-corner.y)*step,step*(count-1))
    span=bounds.size
    for y in count:
        for x in count:heights.append(source.sample(x+corner.x,y+corner.y))
    var layer:=DrapedChart.new()
    layer.window=bounds
    layer.source=source
    layer.network=network
    layer.fields=fields
    _drape(layer,1536)
    var aim:=(cell-corner).clamp(Vector2i.ZERO,Vector2i(count-1,count-1))
    var local:=Vector2(aim)/float(count-1)-Vector2(.5,.5)
    focus=Vector3(local.x*span.x,heights[aim.y*count+aim.x],local.y*span.y)
    distance=9800. if near_field else 28500.
    pitch=.84
    _lighting()
    _pose()
    return true

func _drape(layer:Node2D,side:int)->void:
    road_layer=SubViewport.new()
    road_layer.size=Vector2i(side,side)
    road_layer.disable_3d=true
    road_layer.render_target_update_mode=SubViewport.UPDATE_ONCE
    road_layer.add_child(layer)
    viewport.add_child(road_layer)
    _ground(road_layer.get_texture())

func _pose()->void:
    var at:=focus+Vector3(sin(bearing)*cos(pitch),sin(pitch),cos(bearing)*cos(pitch))*distance
    var pixel:=Vector2i(((Vector2(at.x,at.z)/span+Vector2(.5,.5))*(count-1)).round()).clamp(Vector2i.ZERO,Vector2i(count-1,count-1))
    at.y=maxf(at.y,heights[pixel.y*count+pixel.x]+(4. if district else 600.))
    camera.look_at_from_position(at,focus)
    viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

func _gui_input(event:InputEvent)->void:
    if event is InputEventMouseMotion and event.button_mask&MOUSE_BUTTON_MASK_LEFT:
        bearing-=event.relative.x*.007
        pitch=clampf(pitch+event.relative.y*.006,.17,1.52)
        _pose()
        accept_event()
    if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
        distance*=.82 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1./.82
        distance=clampf(distance,45.,1400.) if district else clampf(distance,5000.,54000.)
        _pose()
        accept_event()
