# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Keep geographic coordinates as double-precision scalars right up to the
## local tangent frame. Converting longitude to a Vector3 first loses ~0.7 m.
const DEG := PI/180.
const RADIUS := 6371000.
# ACD1 is stored in full degree cells. The western fringe is needed by the
# filter when looking west at the published chart boundary.
static var atlas_west:=115.
static var chart_west:=115.

static func use_grid(width:int)->void:
    if width==751 or width==901:
        atlas_west=113. if width==901 else 115.
        chart_west=113.75 if width==901 else 115.

static func overview_image(values:PackedFloat32Array)->Image:
    var w:=values.size()/601
    if w not in [751,901] or w*601!=values.size():return null
    return Image.create_from_data(w,601,false,Image.FORMAT_RF,values.to_byte_array())

var lat:=26.0
var lon:=119.0
var alt:=0.0
var east_scale:=100120.
var north_scale:=110790.
var world_x:=0.
var world_z:=0.
var origin:Array=[26.,119.,0.]

# Keep the shadow-casting world fixed between rebases. Rounding to a
# geographic cell also makes the reference reproducible on reverse seek.
# The observer and map still use the exact position of the tracked object.
func anchor_cell(point:Array)->void:
    const SIZE:=512.
    var x:=snappedf((float(point[1])-119.)*100120.,SIZE)
    var z:=snappedf((26.-float(point[0]))*110790.,SIZE)
    set_origin([26.-z/110790.,119.+x/100120.,snappedf(float(point[2]),SIZE)])

func set_origin(point:Array) -> void:
    lat=point[0]
    lon=point[1]
    alt=point[2]
    origin=point
    var sine:=sin(lat*DEG)
    var q:=1.-.00669437999014*sine*sine
    var r:=6378137.*DEG/sqrt(q)
    north_scale=r*(1.-.00669437999014)/q
    east_scale=r*cos(lat*DEG)
    # A separate continuous scale is used only for procedural texture phases.
    world_x=(lon-119.)*100120.
    world_z=(26.-lat)*110790.

func delta(latitude:float,longitude:float,height:float,curve:=true) -> Vector3:
    var dx:float=(longitude-lon)*east_scale*(1.-tan(lat*DEG)*.5*(latitude-lat)*DEG)
    var dz:float=(lat-latitude)*north_scale
    return Vector3(dx,height-alt-((dx*dx+dz*dz)/(RADIUS*2.) if curve else 0.),dz)

func local(point:Array,curve:=true) -> Vector3:
    return delta(point[0],point[1],point[2],curve)

func geo(pos:Vector3,curve:=true) -> Array:
    var latitude:=lat-pos.z/north_scale
    var longitude:=lon+pos.x/(east_scale*(1.-tan(lat*DEG)*.5*(latitude-lat)*DEG))
    var y:=alt+pos.y+((pos.x*pos.x+pos.z*pos.z)/(2.*RADIUS) if curve else 0.)
    return [latitude,longitude,y]

func phase(period:float) -> Vector2:
    return Vector2(fposmod(world_x,period),fposmod(world_z,period))

static func bearing(degrees:float) -> Vector3:
    return Vector3(sin(degrees*DEG),0.,-cos(degrees*DEG))

static func field_location(airport:Dictionary,along:=0.,side:=0.,height:=0.) -> Array:
    var space:=new()
    space.set_origin([airport.lat,airport.lon,airport.alt])
    var direction:=bearing(airport.heading)
    return space.geo(direction*along+direction.cross(Vector3.UP)*side+Vector3.UP*height,false)
