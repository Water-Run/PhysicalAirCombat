// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, depth_draw_never, blend_mix, shadows_disabled,unshaded;
uniform sampler2D noise_tex : filter_linear_mipmap,repeat_enable;
instance uniform vec4 timing; // normalized age, size, heat, offset
void vertex(){
    vec3 p=MODELVIEW_MATRIX[3].xyz+vec3(VERTEX.xy*timing.y,.0);
    POSITION=PROJECTION_MATRIX*vec4(p,1.);
}
void fragment(){
    vec2 xy=UV*2.-1.;
    float life=timing.x;
    float hot=timing.z;
    float k=timing.w;
    float u=atan(xy.y,xy.x);
    float r=length(xy);
    vec2 uv=xy*.37+vec2(k,life*.56);
    vec4 n=texture(noise_tex,uv);
    vec4 f=texture(noise_tex,xy*.87+vec2(k*.53,life*.313)+n.gb*.083);
    float smoke=n.r*.67+f.r*.33;
    float edges=r+(1.-smoke)*.44-.136;
    float gas=1.-smoothstep(.063,.958,edges);
    float glow=hot*(1.-smoothstep(.023,.617,life));
    float energy=clamp((.89+smoke*.734-.806*r)*glow,.0,1.36);
    vec3 rose=mix(vec3(.058,.049,.047),vec3(.166,.162,.155),smoke);
    rose=mix(rose,vec3(.335,.293,.213),clamp(1.-hot,.0,1.));
    vec3 flame=mix(vec3(1.72,.186,.014),vec3(4.31,3.27,1.11),smoothstep(.51,1.22,energy));
    ALBEDO=mix(rose,flame,smoothstep(.17,.77,energy))*(.572+.514*smoke);
    ALPHA=gas*(1.-smoothstep(.38,1.,life))*clamp((1.42-r)*.927,.02,1.);
    if(hot<0.){
        ALBEDO=vec3(.47,.49,.51)*(.79+.31*smoke);
        ALPHA*=.17;
    }
}
