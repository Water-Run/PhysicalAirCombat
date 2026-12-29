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
    if(detached_piece && fragment_damage(location)>=1.)discard;
    if(member>=0 && !detached_piece && (structure_active || openings_only)){
        int count=clamp(int(texelFetch(skeleton,ivec2(27,member),0).w),0,14);
        float damage=0.;
        if(removed_surface(location,member,structure_active,count,damage))discard;
    }
    if(inspection==3 || inspection==4 || inspection==6)discard;
    // Dielectric glazing, with a longer optical path at grazing angles.
    float cosine=clamp(abs(dot(VIEW,NORMAL)),.0,1.);
    float f=.041+.959*pow(1.0-cosine,5.);
    float haze=1.-smoothstep(.002,.021,max(length(dFdx(location)),length(dFdy(location))));
    float scatter=haze*(tear_noise(location*116.)-.5);
    ALBEDO=tint*(exterior?.48:.58);
    ROUGHNESS=clamp(polish*.77+.034*scatter,.054,.26);
    SPECULAR=.503;
    METALLIC=.0;
    CLEARCOAT=.42;
    CLEARCOAT_ROUGHNESS=.073;
    // Specular and clearcoat sample the current environment radiance.
    // Glass has no independent illumination or painted daytime sky.
    EMISSION=vec3(0.);
    ALPHA=clamp(weight*(exterior?.73:.58)+f*(exterior?.722:.164),0.0,.81);
}
