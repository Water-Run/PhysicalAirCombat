# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Geometry only. Draw histories separately, then together. Their visible
## vertices, UVs, colours and winding must agree beyond the mesh surface cap.
const FX=preload("res://effects.gd")
const GEO=preload("res://geo.gd")
var geo:=GEO.new()
var eye:=Camera3D.new()
var fx:=FX.new()

func _initialize()->void:
    call_deferred("_run")

func _run()->void:
    root.add_child(eye)
    root.add_child(fx)
    fx.open(ImageTexture.create_from_image(Image.create_empty(4,4,false,Image.FORMAT_RGBA8)),2)
    geo.set_origin([26.,119.,1200.])
    var kinds:=["soot","fire","ice","mist","lift_","object","loose-"]
    for i in RenderingServer.MAX_MESH_SURFACES+64:
        var key:=str(kinds[i%kinds.size()])+str(i)
        for j in 2+i%5:
            fx.clock=1.+j*.02
            var p:=Vector3(float(i%32)*14.-210.,float(i/32)*11.,-220.-j*3.)
            fx._sample(key,geo.geo(p),.32,.44,Color(.27,.39,.54),2.,.01,Vector3.BACK*110.,150.)
    # A fresh tip and a gap in one emitter must survive the same draw.
    fx.clock=1.12
    fx.tracks["soot0"].stopped=true
    fx._sample("soot0",geo.geo(Vector3(14.,8.,-310.)),.3,.26,Color.GRAY,2.,.018)
    fx.clock+=.005
    fx._sample("soot0",geo.geo(Vector3(14.,8.,-311.)),.3,.26,Color.GRAY,2.,.018)
    fx._sample("empty_tip",geo.geo(Vector3.RIGHT),.3,.2,Color.WHITE,.5,.01)
    var tracks:=fx.tracks.duplicate(true)
    for point in [Vector3.ZERO,Vector3(-105.,31.,-272.)]:
        eye.position=point
        if not _compare(tracks):
            push_error("Disconnected trails changed when batched")
            quit(1)
            return
    fx.clock+=3.
    fx.tracks=tracks
    fx.orient_trails(geo,eye)
    if not fx.tracks.is_empty() or fx.ribbons.get_surface_count()!=0:
        push_error("Expired trails survived")
        quit(2)
        return
    quit()

func _compare(tracks:Dictionary)->bool:
    fx.tracks=tracks.duplicate(true)
    fx.orient_trails(geo,eye)
    if fx.ribbons.get_surface_count()!=1:return false
    var all:=fx.ribbons.surface_get_arrays(0)
    if all.is_empty():return false
    var vertices:PackedVector3Array=all[Mesh.ARRAY_VERTEX]
    var at:=0
    var drawn:=0
    for key in tracks:
        fx.tracks={key:tracks[key].duplicate(true)}
        fx.orient_trails(geo,eye)
        if not fx.ribbons.get_surface_count():continue
        var one:=fx.ribbons.surface_get_arrays(0)
        var n:int=one[Mesh.ARRAY_VERTEX].size()
        if n<4 or n%2!=0:return false
        if at:
            if at+2+n>vertices.size():return false
            if vertices[at-1]!=vertices[at] or vertices[at+1]!=vertices[at+2]:return false
            at+=2
        for channel in [Mesh.ARRAY_VERTEX,Mesh.ARRAY_COLOR,Mesh.ARRAY_TEX_UV]:
            if all[channel].slice(at,at+n)!=one[channel]:return false
        at+=n
        drawn+=1
    print("TEST trails ",drawn," vertices ",at," surfaces 1")
    return at==vertices.size() and drawn==RenderingServer.MAX_MESH_SURFACES+65
