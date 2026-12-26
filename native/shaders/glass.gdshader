// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, diffuse_burley, specular_schlick_ggx;

uniform vec3 tint=vec3(.061,.112,.129);
uniform float weight=0.31;
uniform float polish=0.12;
uniform bool exterior=false;
void fragment(){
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
