# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Distant decks and sub-grid islands use the same geographic projection.
const PITCH:=12000.
var material:=ShaderMaterial.new()
var count:=0
var total:=0
var distance:=68100.
var directory:Dictionary={}
var loaded:Dictionary={}
var pending:Array=[]
const SHARDS=preload("res://shards.gd")
const READER=preload("res://page_reader.gd")
var reader:=READER.new()
var source:=SHARDS.new()
var last:=Vector2.INF

## Number of pages behind the header, or -1 for an unexpected format.
func _pages(file:FileAccess)->int:
    push_error("Unimplemented coastal header")
    return -1

func _directory(path:String,stride:int)->bool:
    if not source.open(path):return false
    for shard in source.paths.size():
        var file:=source.at(shard)
        if file==null:return false
        file.seek(0)
        var cells:=_pages(file)
        if cells<0 or cells>120000:return false
        for i in cells:
            var key:=Vector2i(file.get_32(),file.get_32())
            var n:=file.get_32()
            if n>300000 or n<1 or directory.has(key):return false
            var offset:=file.get_position()
            if offset+n*stride>file.get_length():return false
            directory[key]=[offset,n,shard]
            total+=n
            file.seek(offset+n*stride)
        if file.get_position()!=file.get_length():return false
    return true

## A static function that turns [path, offset, records] into a mesh.
func _builder()->Callable:
    push_error("Unimplemented coastal geometry provider")
    return Callable()

func _place(_key:Vector2i,_mesh:ArrayMesh)->void:
    push_error("Unimplemented coastal geometry provider")

func _exit_tree()->void:reader.close()

func _put(key:Vector2i,mesh:Variant)->void:
    if mesh==null:
        push_error("Could not read a coastal page")
        return
    if loaded.has(key):return
    _place(key,mesh)

func _stream(eye:Vector2)->void:
    var first:=not last.is_finite()
    if first or eye.distance_squared_to(last)>1800.*1800.:
        last=eye
        pending.clear()
        for key in loaded.keys():
            if eye.distance_to((Vector2(key)+Vector2(.5,.5))*PITCH)>distance+20200.:
                loaded[key].queue_free()
                count-=int(directory[key][1])
                loaded.erase(key)
        # Cell centres can be half a diagonal outside the visible radius.
        # Reserve another 5 km for requests before the viewer reaches it.
        var radius:=distance+14500.
        var lo:=Vector2i(((eye-Vector2.ONE*radius)/PITCH).floor())
        var hi:=Vector2i(((eye+Vector2.ONE*radius)/PITCH).floor())
        for i in range(lo.x,hi.x+1):
            for j in range(lo.y,hi.y+1):
                var key:=Vector2i(i,j)
                if not directory.has(key) or loaded.has(key) or reader.holds(key):continue
                var d:=eye.distance_to((Vector2(key)+Vector2(.5,.5))*PITCH)
                if d<radius:pending.append([d,key])
        pending.sort_custom(func(a,b):return a[0]>b[0])
    for page in reader.collect(2):_put(page[0],page[1])
    var build:=_builder()
    # The nearest pages belong to the opening and are complete at once.
    for i in 6 if first else 0:
        if pending.is_empty():break
        var key:Vector2i=pending.pop_back()[1]
        _put(key,build.call(_page(key)))
    while not pending.is_empty() and not reader.full():
        var key:Vector2i=pending.pop_back()[1]
        reader.ask(key,build.bind(_page(key)))

func _page(key:Vector2i)->Array:
    var entry:Array=directory[key]
    return [source.paths[entry[2]],entry[0],entry[1]]

func sync(geo:RefCounted,air:Dictionary)->void:
    # Both formats span a whole region. Its storage origin can be hundreds of
    # kilometres away. Project the vertex latitude, never the file origin.
    position=Vector3((119.31-geo.lon)*geo.east_scale,-geo.alt,(geo.lat-26.057)*geo.north_scale)
    material.set_shader_parameter("convergence",tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale))
    scale=Vector3(geo.east_scale/100069.349705,1.,geo.north_scale/110788.866478)
    _stream(Vector2(-position.x/scale.x,-position.z/scale.z))
    for key in ["night","extinction","haze"]:material.set_shader_parameter(key,air[key])
