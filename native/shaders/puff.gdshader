// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, depth_draw_never, blend_mix, shadows_disabled,unshaded;
uniform sampler2D noise_tex : filter_linear_mipmap,repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float daylight=1.;
varying flat vec4 timing; // normalized age, diameter, heat, offset
varying flat float centre_depth;
void vertex(){
    timing=INSTANCE_CUSTOM;
    centre_depth=-MODELVIEW_MATRIX[3].z;
    vec3 p=MODELVIEW_MATRIX[3].xyz+vec3(VERTEX.xy*timing.y,.0);
    POSITION=PROJECTION_MATRIX*vec4(p,1.);
}
void fragment(){
    vec2 xy=UV*2.-1.;
    float life=timing.x;
    float hot=timing.z;
    float k=timing.w;
    float r=length(xy);
    vec2 uv=xy*.37+vec2(k,life*.56);
    vec4 n=texture(noise_tex,uv);
    vec4 f=texture(noise_tex,xy*.87+vec2(k*.53,life*.313)+n.gb*.083);
    float smoke=n.r*.67+f.r*.33;
    float edges=r+(1.-smoke)*.44-.136;
    float gas=1.-smoothstep(.063,.958,edges);
    float glow=hot*(1.-smoothstep(.023,.617,life));
    float energy=clamp((.89+smoke*.734-.806*r)*glow,.0,1.36);
    vec3 rose=COLOR.rgb*mix(.045,1.,daylight)*(.52+.82*smoke);
    vec3 flame=mix(vec3(1.72,.186,.014),vec3(4.31,3.27,1.11),smoothstep(.51,1.22,energy));
    ALBEDO=mix(rose,flame,smoothstep(.17,.77,energy))*(.572+.514*smoke);
    // Soften the slice where a volume crosses the skin or ground.
    float depth=textureLod(depth_tex,SCREEN_UV,0.).r;
    vec4 clip=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
    float gap=-clip.z/max(clip.w,1.e-7)-centre_depth;
    float soft=smoothstep(.0,max(.035,.21*timing.y),gap);
    ALPHA=COLOR.a*soft*gas*(1.-smoothstep(.22,1.,life))*clamp((1.42-r)*.927,.02,1.);
}
