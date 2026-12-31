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

## A point in the frame of the wheel. down is the unit vector to the ground in
## that frame, height the distance from the axle to the ground plane.
static func press(p:Vector3,down:Vector3,height:float,bead:float,radius:float)->Vector3:
    var rho:=Vector2(p.y,p.z).length()
    var depth:=p.dot(down)
    if rho<=bead or depth<=0. or height>=radius:return p
    var across:=rho*rho-depth*depth
    var over:=sqrt(maxf(radius*radius-across,0.))-height
    if over<=0.:return p
    return p-down*over*clampf((rho-bead)/(radius-bead),0.,1.)
