// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled;
// The same recorded channel is used for light, geometry and sound. UV.x
// spans a camera-facing strip. A narrow core scatters into a softer halo.
void fragment(){
    float d=abs(2.*UV.x-1.);
    float core=1.-smoothstep(.032,.115,d);
    float scattered=exp(-6.8*d)*(1.-smoothstep(.63,1.,d));
    ALBEDO=vec3(.43,.61,1.)*scattered*1.25+vec3(.87,.925,1.)*core*6.8;
    ALPHA=clamp(COLOR.a,0.,1.);
}
