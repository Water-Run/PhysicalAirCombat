// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, unshaded, shadows_disabled;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float seconds=0.;
uniform float daylight=1.;
void fragment(){
    float t=UV.x*2.-1.;
    float n=texture(noise_tex,vec2(t*.244,UV.y*.091-seconds*.031)).r;
    float detail=texture(noise_tex,vec2(t*.61+n*.2,UV.y*.48-seconds*.074)).g;
    float t2=abs(t+(detail-.5)*.19)+(n-.48)*.43;
    float falloff=(1.-smoothstep(.028,.98,t2))*(.30+n)*(.64+.76*detail);
    ALBEDO=COLOR.rgb*(.85+.31*detail)*mix(.045,1.,daylight);
    ALPHA=clamp(COLOR.a*falloff,0.,.94);
}
