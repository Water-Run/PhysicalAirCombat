// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded,cull_disabled,depth_test_disabled,depth_draw_never,fog_disabled,blend_premul_alpha;
uniform sampler2D scene_depth:hint_depth_texture,filter_nearest,repeat_disable;
uniform sampler2D optical:filter_linear,repeat_disable;
uniform bool has_layer=true;
uniform vec3 sunlight=vec3(0.,1.,0.);
uniform vec3 sun_color=vec3(1.);
uniform vec3 haze;
uniform vec4 discharge=vec4(0.);
uniform float altitude;
uniform float cloud_floor;
uniform float cloud_top;
uniform float rain_haze=0.; // 1/m, falling rain around the observer
uniform float rain_base=0.; // m, height where it leaves the cloud
uniform float daylight=1.;
uniform float quality=1.;
uniform float solar_gate=1.;
uniform vec3 lunar_filter=vec3(1.);
uniform float moonlight=0.;
uniform float storm=0.;
#include "res://shaders/skyglow.gdshaderinc"
uniform float extinction=.000024;
uniform float max_range=65536.;
void vertex(){POSITION=vec4(VERTEX.xy,1.,1.);}
float phase(float g,float mu){
    float d=max(.005,1.+g*g-2.*g*mu);
    return (1.-g*g)/(d*sqrt(d));
}
#include "res://shaders/air_light.gdshaderinc"
vec4 cloud_sample(vec2 uv){
    vec4 centre=textureLod(optical,uv,0.);
    if(quality<1.5 || centre.a<.006)return centre;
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
    // A sunlit or moonlit rim magnifies one-sample fluctuations in the
    // direct term. Smooth that term only on a nearly constant-opacity face.
    float noise=abs(centre.g-neighbours.g);
    float unstable=smoothstep(.012,.12,noise)*(1.-smoothstep(.04,.31,spread));
    vec4 crisp=clamp(centre+.18*(centre-neighbours),min(centre,lo),max(centre,hi));
    crisp=mix(crisp,neighbours,max(.65*unstable,.64*isolated+.15*smoothstep(.35,.91,spread)));
    crisp.b=centre.b*crisp.a/centre.a;
    return crisp;
}
void fragment(){
    vec4 slab=has_layer?cloud_sample(SCREEN_UV):vec4(0.);
    bool lit_air=quality>1.5 && (solar_gate>.0 || moonlight>.005) && coverage_scale>0.;
    if(!lit_air && city_sigma<=0. && slab.a<.003 && rain_haze<=0.)discard;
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
    float mu=clamp(dot(dir,sunlight),-1.,1.);
    // A ray through a gap can still cross sunlit mist. Retain that
    // scattering even where the cloud's premultiplied alpha is zero.
    vec3 beam=vec3(0.);
    if((lit_air || city_sigma>0.) && limit>1.){
        float deck=slab.a>.003?max_range*slab.b/slab.a:limit;
        float end_m=mix(limit,min(limit,deck),smoothstep(.05,.82,slab.a));
        if(lit_air)beam=air_light(vec3(CAMERA_POSITION_WORLD.x,y,CAMERA_POSITION_WORLD.z),dir,mu,end_m);
        if(city_sigma>0.)beam+=(1.-daylight)*urban_sky(dir,max(0.,y),end_m,rain_haze,rain_base);
    }
    bool cloudy=limit>=minimum+.07 && slab.a>=.003;
    if(!cloudy && curtain<.003 && dot(beam,beam)<1.e-10)discard;
    // Never divide an empty gap by its opacity. Its only contributions
    // are the light in clear air and the near rain curtain.
    float inverse_alpha=cloudy?1./max(.003,slab.a):0.;
    float average=max(.1,cloudy?max_range*slab.b*inverse_alpha:rain_base-y);
    float coverage=clamp((limit-minimum)/max(.25,1.65*(average-minimum)),0.,1.);
    float fade=limit>=average*1.84?slab.a:1.-pow(max(.0001,1.-slab.a),coverage);
    if(!cloudy)fade=0.;
    if(limit<9.)fade*=smoothstep(.071,9.,limit);
    float scatter=clamp(.273+.082*phase(.772,mu)+.114*phase(-.27,mu),.268,5.8);
    float diffuse=clamp(slab.r*inverse_alpha,0.,1.);
    float incident=slab.g*inverse_alpha;
    float body=smoothstep(.31,.97,slab.a);
    float low=1.-smoothstep(740.,9300.,y+dir.y*average);
    vec3 indirect=mix(vec3(.044,.069,.116),vec3(.502,.618,.783),diffuse);
    indirect*=1.-.31*storm*body*(1.-diffuse);
    indirect+=vec3(.037,.032,.024)*low*daylight*(1.-storm);
    float rim=smoothstep(.54,1.,mu)*(1.-smoothstep(.72,1.,slab.a));
    vec3 direct=sun_color*incident*scatter*(1.376+.476*rim);
    direct*=1.-.146*low*storm*body;
    direct+=sun_color*(.061+.049*diffuse)*rim*phase(.59,mu);
    float height_m=max(0.,y+dir.y*average);
    vec3 moon_beam=lunar_filter*moonlight*vec3(.092,.132,.192);
    vec3 lunar=vec3(.002,.0035,.007)*(.32+1.12*diffuse);
    lunar+=moon_beam*(.53*diffuse+scatter*(1.+.82*rim)*incident);
    if(daylight<1. && city_sigma>0. && cloudy){
        // A dense deck viewed from above transmits very little of its
        // underside. Sample the ground below this part of the cloud.
        vec2 offset=dir.xz*average;
        vec3 below=upward_light(offset,height_m,average*.09);
        vec2 xz=CAMERA_POSITION_WORLD.xz+offset;
        float rain_loss=showers?shower(vec3(xz.x,.6*height_m,xz.y))*height_m:0.;
        float escape=1.-body*smoothstep(.0,.48,-dir.y);
        lunar+=below*.073*escape*(1.-.76*diffuse)*exp(-.64*rain_loss);
    }
    float veil=exp(-average*extinction*.631*exp(-max(.0,y)*.000102));
    ALBEDO=mix(haze,mix(lunar,indirect+direct*solar_gate,daylight),veil);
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
    // Near the horizon the long multiple-scattering path approaches the
    // ground haze. Looking up, the underside of the actual deck lights
    // the shorter rain column, retaining its darker and brighter patches.
    float sky_weight=smoothstep(.0,.55,dir.y)*smoothstep(.0,.68,ALPHA);
    vec3 downwelling=mix(lunar,indirect+sun_color*incident*.37*solar_gate,daylight);
    vec3 rain_light=mix(haze,downwelling,.64*sky_weight);
    ALBEDO=ALBEDO*ALPHA*(1.-curtain)+rain_light*curtain+beam;
    ALPHA=both;
}
