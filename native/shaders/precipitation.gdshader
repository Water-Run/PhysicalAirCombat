// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded,cull_disabled,depth_test_disabled,depth_draw_never,fog_disabled,blend_mix;
uniform sampler2D scene_color:hint_screen_texture,filter_linear,repeat_disable;
uniform sampler2D depth_field:hint_depth_texture,filter_nearest,repeat_disable;
uniform vec3 flow;
uniform float clock_s;
uniform float intensity;
uniform float light;
uniform bool canopy;
void vertex(){POSITION=vec4(VERTEX.xy,1.,1.);}
vec3 seed3(vec2 id){
    vec3 a=fract(vec3(id.xyx)*vec3(.1031,.11369,.13787));
    a+=dot(a,a.yzx+19.19);
    return fract((a.xxy+a.yzz)*a.zyx);
}
float streak(vec2 p,vec2 velocity,float scale){
    float v=max(.01,length(velocity));
    vec2 b=velocity/v;
    vec2 q=vec2(dot(p,vec2(b.y,-b.x)),dot(p,b));
    q=q*vec2(1.,.31)*scale;
    q.y-=clock_s*min(34.,2.+.41*v);
    vec3 h=seed3(floor(q));
    vec2 d=fract(q)-.5-(h.xy-.5)*vec2(.88,.25);
    float r=length(vec2(d.x*18.,d.y));
    return (1.-smoothstep(.014,.23,r))*step(1.-intensity*.44,h.z);
}
// Quasi-static film on the windshield. The cell index stays fixed as
// incidence varies. A drop first grows, then slides in the local flow.
vec3 beads(vec2 p,vec2 velocity,float scale){
    vec2 q=p*scale;
    vec3 h=seed3(floor(q));
    float phase=fract(clock_s*(.45+1.74*h.y)+h.x*31.);
    vec2 drift=normalize(velocity+vec2(.0001,.001))*pow(phase,4.)*.21;
    vec2 gap=fract(q)-.5-.59*(h.xy-.5)-drift;
    float radius=(.034+h.z*.13)*smoothstep(.0,.32,phase)*(1.-smoothstep(.72,1.,phase));
    float m=step(h.y,min(.96,intensity*1.37))*(1.-smoothstep(.65,1.,length(gap)/max(.001,radius)));
    return vec3(gap*m/max(.001,radius),m);
}
void fragment(){
    vec2 uv=SCREEN_UV;
    float z=textureLod(depth_field,uv,0.).r;
    vec4 local=INV_PROJECTION_MATRIX*vec4(uv*2.-1.,z,1.);
    float distance_m=-local.z/max(1.e-7,local.w);
    if(distance_m<1.08)discard;
    vec2 p=(uv-.5)*vec2(VIEWPORT_SIZE.x/VIEWPORT_SIZE.y,1.);
    vec2 velocity=vec2(flow.x,-flow.y)+p*max(-100.,flow.z);
    float drops=streak(p,velocity,26.)+.55*streak(p+4.67,velocity,52.);
    vec3 lens=vec3(0.);
    if(canopy)lens=beads(p,velocity,18.)+.54*beads(p+.421,velocity,49.);
    if(lens.z+drops<.004)discard;
    vec3 refract_color=textureLod(scene_color,uv-.009*lens.xy,0.).rgb;
    float spec=pow(max(0.,1.-length(lens.xy-vec2(.22,-.32))),6.)*lens.z;
    vec3 wet=refract_color*(.83+.27*lens.y)+spec*vec3(.77,.89,1.)*light;
    ALBEDO=mix(vec3(.72,.81,.94)*light,wet,clamp(2.*lens.z,0.,1.));
    ALPHA=clamp(.195*drops+.74*lens.z,0.,.85)*smoothstep(1.08,2.4,distance_m);
}
