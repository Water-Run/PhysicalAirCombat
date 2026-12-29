# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
const C=preload("res://carbon.gd")
const GEO=preload("res://geo.gd")
const COLORS:=[Color("fbd37a"),Color("6ce0fa"),Color("a89acb"),Color("a7b3bd")]
const KEY:=["地面","高架","隧道","层位待核"]
var cells:Array=[]
var stops:Array=[]
var initialized:=false
var unknown:=false

func open(root:String,filename:String="railway-map.rlm")->void:
    if initialized:return
    initialized=true
    var file:=FileAccess.open(root+"/city/"+filename,FileAccess.READ)
    if file==null:return
    var tag:=file.get_buffer(4).get_string_from_ascii()
    if tag not in ["RM01","RM02"]:return
    var n:=file.get_32()
    if n>20000:return
    for i in n:
        var x:=file.get_32()
        var z:=file.get_32()
        if x>=2147483648:x-=4294967296
        if z>=2147483648:z-=4294967296
        var type:=int(file.get_32())
        var count:=int(file.get_32())
        if type>=(12 if tag=="RM02" else 3) or count<=0 or count>250000:return
        var bytes:=var_to_bytes(PackedVector2Array())
        bytes.encode_u32(4,2*count)
        bytes.append_array(file.get_buffer(16*count))
        var coords:Variant=bytes_to_var(bytes)
        if not coords is PackedVector2Array or coords.size()!=2*count:return
        cells.append([Vector2(x+.5,z+.5)*20000.,type%4,coords,type/4])
        if type%4==3:unknown=true
    var length:=file.get_32()
    if length>1000000 or file.get_position()+length!=file.get_length():return
    var names:Variant=JSON.parse_string(file.get_buffer(length).get_string_from_utf8())
    if names is Array:stops=names

func lines(canvas:Control,geo:GEO,origin:Vector2,scale:float,service:int,tint:Color,pixel:float)->void:
    var at:=Vector2(geo.world_x,geo.world_z)
    var width:=Vector2(geo.east_scale/100120.,geo.north_scale/110790.)*scale
    var view:=Rect2(-origin/width+at,canvas.size/width).grow(15400.)
    canvas.draw_set_transform(origin-at*width,0.,width)
    for row in cells:
        if service>=0 and row[3]!=service:continue
        if view.has_point(row[0]):
            var ink:Color=COLORS[row[1]] if tint.a==0. else tint
            if row[1]==2:ink.a*=.59
            canvas.draw_multiline(row[2],ink,pixel/scale,true)
    canvas.draw_set_transform(Vector2.ZERO)

func names(canvas:Control,geo:GEO,origin:Vector2,scale:float,service:int,labels:Array[Rect2])->void:
    var span:=canvas.size.y/scale
    var occupied:={}
    var font:=C.font(0)
    for stop in stops:
        if service>=0 and (stop.size()<4 or (int(stop[3])&(1<<service))==0):continue
        var point:=origin+Vector2((stop[1]-geo.lon)*geo.east_scale,(geo.lat-stop[0])*geo.north_scale)*scale
        if not Rect2(Vector2(12.,55.),canvas.size-Vector2(24.,120.)).has_point(point):continue
        var cell:=Vector2i(floorf(stop[1]*geo.east_scale*scale/132.),floorf(stop[0]*geo.north_scale*scale/52.))
        if span>96000. and occupied.has(cell):continue
        if span>225000. and stop.size()>=4 and not (int(stop[3])&1):continue
        var box:=Rect2(point-Vector2(4.,12.),Vector2(16.+font.get_string_size(stop[2],HORIZONTAL_ALIGNMENT_LEFT,-1,13).x,23.))
        if box.end.x>canvas.size.x or labels.any(func(other):return box.intersects(other)):continue
        occupied[cell]=true
        labels.append(box)
        canvas.draw_circle(point,4.,Color("17242d"))
        canvas.draw_circle(point,2.6,Color("ffe098"))
        canvas.draw_string_outline(font,point+Vector2(7.,5.),stop[2],HORIZONTAL_ALIGNMENT_LEFT,-1,13,4,Color("121923"))
        canvas.draw_string(font,point+Vector2(7.,5.),stop[2],HORIZONTAL_ALIGNMENT_LEFT,-1,13,C.ON_MEDIA)
        if labels.size()>118:break

func key(canvas:Control,service:int)->void:
    var font:=C.font(0)
    var entries:=4 if unknown and service in [-1,1] else 3
    canvas.draw_rect(Rect2(17,15,297 if entries==4 else 207,32),C.FLOATING)
    for i in entries:
        var p:=Vector2(24.+67*i,31.)
        canvas.draw_line(p,p+Vector2(17.,0.),C.contrast(COLORS[i]),2.7)
        canvas.draw_string(font,p+Vector2(22.,5.),KEY[i],HORIZONTAL_ALIGNMENT_LEFT,-1,14,C.INK)
