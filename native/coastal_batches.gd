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
var source:FileAccess
var last:=Vector2.INF

func _directory(cells:int,stride:int)->bool:
    if cells>120000:return false
    for i in cells:
        var key:=Vector2i(source.get_32(),source.get_32())
        var n:=source.get_32()
        if n>300000 or n<1 or directory.has(key):return false
        var offset:=source.get_position()
        if offset+n*stride>source.get_length():return false
        directory[key]=[offset,n]
        total+=n
        source.seek(offset+n*stride)
    return source.get_position()==source.get_length()

func _load_tile(_key:Vector2i)->void:
    push_error("Unimplemented coastal geometry provider")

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
                if not directory.has(key) or loaded.has(key):continue
                var d:=eye.distance_to((Vector2(key)+Vector2(.5,.5))*PITCH)
                if d<radius:pending.append([d,key])
        pending.sort_custom(func(a,b):return a[0]>b[0])
    var budget:=6 if first else 2
    while not pending.is_empty() and budget>0:
        var entry:Array=pending.pop_back()
        _load_tile(entry[1])
        budget-=1

func sync(geo:RefCounted,air:Dictionary)->void:
    # Both formats span a whole region. Its storage origin can be hundreds of
    # kilometres away. Project the vertex latitude, never the file origin.
    position=Vector3((119.31-geo.lon)*geo.east_scale,-geo.alt,(geo.lat-26.057)*geo.north_scale)
    material.set_shader_parameter("convergence",tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale))
    scale=Vector3(geo.east_scale/100069.349705,1.,geo.north_scale/110788.866478)
    _stream(Vector2(-position.x/scale.x,-position.z/scale.z))
    for key in ["night","extinction","haze"]:material.set_shader_parameter(key,air[key])
