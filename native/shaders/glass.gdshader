// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, diffuse_burley, specular_schlick_ggx;

uniform vec3 tint=vec3(.061,.112,.129);
uniform float weight=0.31;
uniform float polish=0.12;
uniform bool exterior=false;
uniform mat4 reference;
uniform sampler2D skeleton : filter_nearest, repeat_disable;
uniform int member=-1;
uniform bool detached_piece=false;
varying vec3 location;
#include "res://shaders/airframe.gdshaderinc"
uniform bool structure_active=false;
uniform bool openings_only=false;
uniform int inspection=0;
void vertex(){
    location=(reference*vec4(VERTEX,1.)).xyz;
    if(structure_active && member>=0 && !detached_piece)
        VERTEX+=transpose(mat3(reference))*airframe(location,member);
}
void fragment(){
    if(member>=0 && !detached_piece && (structure_active || openings_only)){
        int count=clamp(int(texelFetch(skeleton,ivec2(27,member),0).w),0,14);
        float damage=0.;
        if(removed_surface(location,member,structure_active,count,damage))discard;
    }
    if(inspection==3 || inspection==4 || inspection==6)discard;
    float f=pow(1.0-clamp(abs(dot(VIEW,NORMAL)),.0,1.0),3.3);
    ALBEDO=tint*.6;
    ROUGHNESS=clamp(polish,.057,.26);
    SPECULAR=.58;
    METALLIC=.37;
    CLEARCOAT=1.0;
    CLEARCOAT_ROUGHNESS=.086;
    // Specular and clearcoat sample the current environment radiance.
    // Glass has no independent illumination or painted daytime sky.
    EMISSION=vec3(0.);
    ALPHA=clamp(weight*(exterior?.91:.61)+f*(exterior?.55:.12),0.0,.81);
}
