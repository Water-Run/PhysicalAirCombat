// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded,cull_disabled,depth_test_disabled,depth_draw_never,fog_disabled,blend_mix;
uniform sampler2D scene_depth:hint_depth_texture,filter_nearest,repeat_disable;
uniform sampler2D optical:filter_linear,repeat_disable;
uniform vec3 sunlight=vec3(0.,1.,0.);
uniform vec3 sun_color=vec3(1.);
uniform vec3 haze;
uniform float altitude;
uniform float cloud_floor;
uniform float cloud_top;
uniform float daylight=1.;
uniform float moonlight=0.;
uniform float extinction=.000024;
uniform float max_range=65536.;
void vertex(){POSITION=vec4(VERTEX.xy,1.,1.);}
float phase(float g,float mu){
    float d=max(.005,1.+g*g-2.*g*mu);
    return (1.-g*g)/(d*sqrt(d));
}
void fragment(){
    vec4 slab=texture(optical,SCREEN_UV);
    if(slab.a<.003)discard;
    float z=textureLod(scene_depth,SCREEN_UV,0.).r;
    vec4 depth=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,z,1.);
    vec3 view=depth.xyz/max(depth.w,.00000001);
    float limit=z<=.0000001?max_range:min(length(view),max_range);
    vec3 dir=normalize(mat3(INV_VIEW_MATRIX)*view);
    float y=CAMERA_POSITION_WORLD.y+altitude;
    float minimum=dir.y>0.?max(0.,(cloud_floor-y)/max(.0001,dir.y)):
                             max(0.,(y-cloud_top)/max(.0001,-dir.y));
    if(limit<minimum+.07)discard;
    float average=max(.1,max_range*slab.b/slab.a);
    float coverage=clamp((limit-minimum)/max(.25,1.65*(average-minimum)),0.,1.);
    float fade=limit>=average*1.84?slab.a:1.-pow(max(.0001,1.-slab.a),coverage);
    if(limit<9.)fade*=smoothstep(.071,9.,limit);
    float mu=clamp(dot(dir,sunlight),-1.,1.);
    float scatter=clamp(.273+.082*phase(.772,mu)+.114*phase(-.27,mu),.268,5.8);
    vec3 indirect=mix(vec3(.021,.039,.067),vec3(.482,.553,.686),clamp(slab.r/slab.a,0.,1.));
    vec3 direct=sun_color*(slab.g/slab.a)*scatter*1.427;
    vec3 lunar=vec3(.004,.007,.014)*(.371+1.32*slab.r/slab.a)+
        moonlight*vec3(.045,.067,.119)*(.41*slab.r+scatter*slab.g)/slab.a;
    float veil=exp(-average*extinction*.64);
    ALBEDO=mix(haze,mix(lunar,indirect+direct,daylight),veil);
    ALPHA=clamp(fade,0.,1.);
}
