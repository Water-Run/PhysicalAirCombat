# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Mean shade of buildings on the streets beyond the range of cast shadows, for
## shaders/town_shade.gdshaderinc. The map comes from tools/city_shade.py.
const BOUNDS:=Rect2(112.,29.25,13.,-8.)
static var texture:Texture2D

static func install(image:Image)->void:
    texture=ImageTexture.create_from_image(image)
    RenderingServer.global_shader_parameter_set("town_walls",texture.get_rid())

static func sync(geo:RefCounted,sun:DirectionalLight3D)->void:
    if texture==null:return
    var corner:=(Vector2(geo.lon,geo.lat)-BOUNDS.position)/BOUNDS.size
    RenderingServer.global_shader_parameter_set("town_at",Vector4(corner.x,corner.y,
        1./(geo.east_scale*BOUNDS.size.x),-1./(geo.north_scale*BOUNDS.size.y)))
    var last:=sun.directional_shadow_max_distance if sun.shadow_enabled else .001
    RenderingServer.global_shader_parameter_set("town_fade",Vector2(last*sun.directional_shadow_fade_start,last))

## Distances at which low and middle buildings sink and end, as in
## shaders/building.gdshader, farther out through a long lens.
static func houses(ends:Array,zoom:float)->void:
    var at:=Vector4()
    for k in 2:
        var extra:=zoom*preload("res://urban_materials.gd").extra_range(ends[k],ends[2])
        at[2*k]=.79*(ends[k]+extra)
        at[2*k+1]=ends[k]+extra
    RenderingServer.global_shader_parameter_set("town_low",at if texture!=null else Vector4(1e9,2e9,1e9,2e9))

static func clear()->void:
    RenderingServer.global_shader_parameter_set("town_fade",Vector2(1e9,2e9))
    RenderingServer.global_shader_parameter_set("town_low",Vector4(1e9,2e9,1e9,2e9))
