// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded,cull_disabled,depth_test_disabled,depth_draw_never,fog_disabled,blend_mix;
uniform sampler2D scene_depth:hint_depth_texture,filter_nearest,repeat_disable;
uniform sampler2D optical:filter_linear,repeat_disable;
uniform vec3 sunlight=vec3(0.,1.,0.);
uniform vec3 sun_color=vec3(1.);
uniform vec3 haze;
uniform vec4 discharge=vec4(0.);
uniform float altitude;
uniform float cloud_floor;
uniform float cloud_top;
uniform float daylight=1.;
uniform float detail_level=1.;
uniform float moonlight=0.;
uniform float extinction=.000024;
uniform float max_range=65536.;
void vertex(){POSITION=vec4(VERTEX.xy,1.,1.);}
float phase(float g,float mu){
    float d=max(.005,1.+g*g-2.*g*mu);
    return (1.-g*g)/(d*sqrt(d));
}
vec4 cloud_sample(vec2 uv){
    vec4 centre=textureLod(optical,uv,0.);
    if(detail_level<1.5 || centre.a<.006)return centre;
    // Preserve premultiplication and do not sharpen the scattering
    // distance. A bounded local correction avoids dark contour halos.
    vec2 d=1./vec2(textureSize(optical,0));
    vec4 l=textureLod(optical,uv-vec2(d.x,0.),0.);
    vec4 r=textureLod(optical,uv+vec2(d.x,0.),0.);
    vec4 b=textureLod(optical,uv-vec2(0.,d.y),0.);
    vec4 t=textureLod(optical,uv+vec2(0.,d.y),0.);
    vec4 lo=min(min(l,r),min(b,t)), hi=max(max(l,r),max(b,t));
    vec4 crisp=clamp(centre+.38*(centre-.25*(l+r+t+b)),min(centre,lo),max(centre,hi));
    crisp.b=centre.b*crisp.a/centre.a;
    return crisp;
}
void fragment(){
    vec4 slab=cloud_sample(SCREEN_UV);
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
    vec3 indirect=mix(vec3(.039,.061,.112),vec3(.532,.653,.827),clamp(slab.r/slab.a,0.,1.));
    float rim=smoothstep(.54,1.,mu)*(1.-smoothstep(.72,1.,slab.a));
    vec3 direct=sun_color*(slab.g/slab.a)*scatter*(1.563+.335*rim);
    vec3 lunar=vec3(.004,.007,.014)*(.371+1.32*slab.r/slab.a)+
        moonlight*vec3(.045,.067,.119)*(.41*slab.r+scatter*slab.g)/slab.a;
    float veil=exp(-average*extinction*.631*exp(-max(.0,y)*.000102));
    ALBEDO=mix(haze,mix(lunar,indirect+direct,daylight),veil);
    // Approximate local multiple scattering in the cloud above a real
    // discharge. Respect the same depth/coverage as the opaque cloud.
    if(discharge.w>.0001){
        vec3 diff=discharge.xyz-CAMERA_POSITION_WORLD;
        float reach=clamp(dot(dir,diff),minimum,max(minimum,limit));
        vec3 separation=diff-dir*reach;
        float dist2=dot(separation,separation);
        float lighting=.92*exp(-dist2/1822500.)+.21*exp(-dist2/15376000.);
        ALBEDO+=vec3(.52,.70,1.)*lighting*discharge.w*(.84+.26*daylight);
    }
    ALPHA=clamp(fade,0.,1.);
}
