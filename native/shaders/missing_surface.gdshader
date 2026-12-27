// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform mat4 reference;
uniform sampler2D skeleton : filter_nearest, repeat_disable;
uniform int member=-1;
uniform bool detached_piece=false;
varying vec3 location;
#include "res://shaders/airframe.gdshaderinc"
void vertex(){
    location=(reference*vec4(VERTEX,1.)).xyz;
}
void fragment(){
    float damage=0.;
    int count=clamp(int(texelFetch(skeleton,ivec2(27,member),0).w),0,14);
    if(!removed_surface(location,member,true,count,damage))discard;
    ALBEDO=vec3(1.);
}
