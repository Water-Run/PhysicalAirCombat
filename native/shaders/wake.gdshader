// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, unshaded, shadows_disabled;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float seconds=0.;
void fragment(){
    float t=UV.x*2.-1.;
    float n=texture(noise_tex,vec2(t*.244,UV.y*.091-seconds*.031)).r;
    float t2=abs(t)+(n-.48)*.32;
    float falloff=(1.-smoothstep(.028,.948,t2))*(.31+n);
    ALBEDO=COLOR.rgb;
    ALPHA=clamp(COLOR.a*falloff,0.,.94);
}
