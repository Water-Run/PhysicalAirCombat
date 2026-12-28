# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
## The clean orthographic projection uses the packed model geometry.
static var cache:Dictionary={}
var model:=""
var active:=false

func _draw()->void:
    if model.is_empty():return
    if not cache.has(model):
        var path:="res://generated/"+model+".plan.res"
        if not ResourceLoader.exists(path):return
        cache[model]=load(path)
    var texture:Texture2D=cache[model]
    var extent:=texture.get_size()
    var span:=extent*minf(size.x/extent.x,size.y/extent.y)
    draw_texture_rect(texture,Rect2((size-span)*.5,span),false,C.PALE if active else C.MUTED)
