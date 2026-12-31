# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The tyre is the only flexible part of a wheel. Under load the tread lies flat
## on the ground plane, the casing follows it less and less towards the bead, and
## the rim, hub and brakes never change shape. skin.gdshader holds the same rule
## for drawing. Not modelled: sideways bulge, twist in turns and burst casings.

## x bead radius, y outer radius of the rubber below a wheel node. The bead is
## read from the metal: no point inside the largest rim part ever moves.
static func measure(wheel:Node3D)->Dictionary:
    var reach:Dictionary={}
    var outer:=0.
    for face in wheel.find_children("*","MeshInstance3D",true,false):
        var local:=frame(wheel,face)
        var most:=0.
        for surface in face.mesh.get_surface_count():
            for v in face.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
                var p:Vector3=local*v
                most=maxf(most,Vector2(p.y,p.z).length())
        reach[face]=most
        outer=maxf(outer,most)
    var bead:=0.
    var rubber:Array=[]
    for face in reach:
        if reach[face]>.93*outer:rubber.append(face)
        else:bead=maxf(bead,reach[face])
    return {"bead":bead,"radius":outer,"rubber":rubber}

static func frame(wheel:Node3D,node:Node3D)->Transform3D:
    var local:=Transform3D.IDENTITY
    while node!=wheel:
        local=node.transform*local
        node=node.get_parent()
    return local

## The ground as each slice of the tyre sees it: the direction to it inside the
## slice (y, z), its distance from the axle there and the loss of distance per
## metre along the axle. down is the unit vector to the ground in the frame of
## the wheel, height the distance from the axle to the ground plane. offset is
## where the axle centre lies along x in the frame that will use the result.
static func ground(down:Vector3,height:float,offset:=0.)->Vector4:
    var flat:=Vector2(down.y,down.z)
    var share:=flat.length()
    if height<=0. or share<.2:return Vector4.ZERO
    var tilt:=down.x/share
    return Vector4(flat.x/share,flat.y/share,height/share+offset*tilt,tilt)

## A point in the frame of the wheel, plane from ground().
static func press(p:Vector3,plane:Vector4,bead:float,radius:float)->Vector3:
    var down:=Vector3(0.,plane.x,plane.y)
    var height:=plane.z-p.x*plane.w
    var rho:=Vector2(p.y,p.z).length()
    var depth:=p.dot(down)
    if plane.z<=0. or rho<=bead or depth<=0. or height>=radius:return p
    var across:=rho*rho-depth*depth
    var over:=sqrt(maxf(radius*radius-across,0.))-height
    if over<=0.:return p
    return p-down*over*clampf((rho-bead)/(radius-bead),0.,1.)
