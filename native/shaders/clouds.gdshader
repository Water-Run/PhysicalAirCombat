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
uniform float rain_haze=0.; // 1/m, falling rain around the observer
uniform float rain_base=0.; // m, height where it leaves the cloud
uniform bool showers=false; // rain reaches the ground below the clouds
uniform float daylight=1.;
uniform float detail_level=1.;
uniform float moonlight=0.;
uniform float storm=0.;
uniform float city_bounce=0.;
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
    vec4 neighbours=.25*(l+r+t+b);
    float spread=hi.a-lo.a;
    float isolated=smoothstep(.12,.47,abs(centre.a-neighbours.a))*(1.-smoothstep(.03,.26,spread));
    // Guarded spatial filter on high-contrast silhouettes. This keeps
    // isolated interleaved samples from becoming sparkling pinholes.
    vec4 crisp=clamp(centre+.22*(centre-neighbours),min(centre,lo),max(centre,hi));
    crisp=mix(crisp,neighbours,.64*isolated+.095*smoothstep(.47,.91,spread));
    crisp.b=centre.b*crisp.a/centre.a;
    return crisp;
}
void fragment(){
    vec4 slab=cloud_sample(SCREEN_UV);
    if(slab.a<.003 && rain_haze<=0.)discard;
    float z=textureLod(scene_depth,SCREEN_UV,0.).r;
    vec4 depth=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,z,1.);
    vec3 view=depth.xyz/max(depth.w,.00000001);
    float limit=z<=.0000001?max_range:min(length(view),max_range);
    vec3 dir=normalize(mat3(INV_VIEW_MATRIX)*view);
    float y=CAMERA_POSITION_WORLD.y+altitude;
    float minimum=dir.y>0.?max(0.,((showers?0.:cloud_floor)-y)/max(.0001,dir.y)):
                             max(0.,(y-cloud_top)/max(.0001,-dir.y));
    // Sky and clouds behind the rain that the observer stands in. The ground
    // carries this haze already. A shower is taken as 14 km across.
    // Above the base the cloud itself hides everything.
    float curtain=0.;
    if(rain_haze>0. && z<=.0000001 && y<rain_base){
        float path=dir.y>.0001?min(14000.,max(0.,rain_base-y)/dir.y):14000.;
        curtain=1.-exp(-rain_haze*path);
    }
    if(limit<minimum+.07 || (slab.a<.003 && curtain<.003))discard;
    slab=max(slab,vec4(.00001));
    float average=max(.1,max_range*slab.b/slab.a);
    float coverage=clamp((limit-minimum)/max(.25,1.65*(average-minimum)),0.,1.);
    float fade=limit>=average*1.84?slab.a:1.-pow(max(.0001,1.-slab.a),coverage);
    if(limit<9.)fade*=smoothstep(.071,9.,limit);
    float mu=clamp(dot(dir,sunlight),-1.,1.);
    float scatter=clamp(.273+.082*phase(.772,mu)+.114*phase(-.27,mu),.268,5.8);
    float diffuse=clamp(slab.r/slab.a,0.,1.);
    float body=smoothstep(.31,.97,slab.a);
    float low=1.-smoothstep(740.,9300.,y+dir.y*average);
    vec3 indirect=mix(vec3(.044,.069,.116),vec3(.502,.618,.783),diffuse);
    indirect*=1.-.31*storm*body*(1.-diffuse);
    indirect+=vec3(.037,.032,.024)*low*daylight*(1.-storm);
    float rim=smoothstep(.54,1.,mu)*(1.-smoothstep(.72,1.,slab.a));
    vec3 direct=sun_color*(slab.g/slab.a)*scatter*(1.376+.476*rim);
    direct*=1.-.146*low*storm*body;
    direct+=sun_color*(.061+.049*diffuse)*rim*phase(.59,mu);
    vec3 lunar=vec3(.004,.007,.014)*(.371+1.32*slab.r/slab.a)+
        moonlight*vec3(.045,.067,.119)*(.41*slab.r+scatter*slab.g)/slab.a;
    lunar+=city_bounce*vec3(.015,.009,.004)*low*(.56+.44*body);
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
    float both=1.-(1.-ALPHA)*(1.-curtain);
    ALBEDO=(ALBEDO*ALPHA*(1.-curtain)+haze*curtain)/max(.0001,both);
    ALPHA=both;
}
