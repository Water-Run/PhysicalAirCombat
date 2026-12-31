# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Coarser than the street window, but wide enough that the shoulder
## of a motorway remains visible while its next surface page streams.
## Coordinates are relative to terrain's floating three-degree patch.
const CIVIL=preload("res://civil_pages.gd")
const GEO=preload("res://geo.gd")
const DIV:=4.
var path:=""
var current:=Vector2i(-500,-500)
var requested:=Vector2i.ZERO
var worker:Thread
var compact:=false
var surface:ShaderMaterial
var available:=false
var texture:ImageTexture

func open(root:String,material:ShaderMaterial,low:bool)->void:
    path=root+"/city/corridors.grid"
    surface=material
    compact=low
    available=FileAccess.file_exists(path)

func rebase(origin:Vector2i)->void:
    if texture==null:return
    var delta:=Vector2(origin)-Vector2(current+Vector2i(0,3))/DIV
    surface.set_shader_parameter("corridor_map",Vector4(delta.x,delta.y,DIV/3.,-DIV/3.))

# The producer uploads its own page. See terrain.gd.
static func _page(root:String,tile:Vector2i,low:bool)->ImageTexture:
    var layer:Image=CIVIL.read(root,"TC01",tile,low)
    return null if layer==null else ImageTexture.create_from_image(layer)

func poll(geo:GEO,origin:Vector2i,exact:bool)->int:
    if not available:return 1
    var target:=Vector2i(floori(geo.lon*DIV)-1,floori(geo.lat*DIV)-1)
    if worker!=null:
        if worker.is_alive():return 0
        var layer:ImageTexture=worker.wait_to_finish()
        worker=null
        if layer==null:
            push_error("Corridor atlas is invalid")
            available=false
            return -1
        if requested==target:
            texture=layer
            surface.set_shader_parameter("corridors",texture)
            current=target
            rebase(origin)
    if current==target:return 1
    # Avoid waking another decoder on every manoeuvre along a tile edge.
    if not exact and absf(geo.lon*DIV-current.x-1.5)<.64 and absf(geo.lat*DIV-current.y-1.5)<.64:
        return 1
    requested=target
    worker=Thread.new()
    var request:=_page.bind(path,target,compact)
    if worker.start(request,Thread.PRIORITY_LOW)!=OK:
        worker=null
        return -1
    return 0

func close()->void:
    if worker!=null:
        worker.wait_to_finish()
        worker=null
