// SPDX-License-Identifier: GPL-3.0-or-later
// Surf around the small rocks. Each vertex of the band knows its distance to the
// water line and the direction out to sea. Steep rock lets no bores form: every
// wave is thrown back, and the white water it leaves runs out and dies away.
//   share of the sea that a side meets   waves spread as cos^2 about the wind
//   height of the single wave            Rayleigh, other along every 40 m
//   speed of the white water             sqrt(g h / 2), what falls back from h
//   life of the foam                     3.5 s, Monahan et al. 1982, whitecaps
// The height of the waves is that of the sea 250 m out, as the contacts use it.
shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_disabled,world_vertex_coords,diffuse_burley,specular_schlick_ggx;
uniform sampler2D grain:filter_linear_mipmap_anisotropic,repeat_enable;
uniform float meridians;
uniform vec2 phase;
uniform vec2 patch;
uniform vec2 scales;
uniform float latitude_factor;
uniform float sim_clock=0.;
uniform float night;
uniform vec3 haze;
uniform float extinction;
#include "res://shaders/air.gdshaderinc"
#include "res://shaders/surface_light.gdshaderinc"
#include "res://shaders/water.gdshaderinc"
#include "res://shaders/road_clip.gdshaderinc"
const float FOAM_LIFE=3.5;
varying vec2 shore;
varying float off;
varying float lift;
varying float period;
varying float along;

// Share of a sea spread as cos^2 that runs against a side whose outward normal
// stands at this angle to where the waves come from.
float met(float angle){return 1.-angle/PI+sin(2.*angle)/(2.*PI);}

void vertex(){
    vec2 out_to_sea=NORMAL.xz;
    off=UV.x;
    VERTEX.x+=VERTEX.x*VERTEX.z*meridians;
    shore=VERTEX.xz+phase;
    lift=0.;
    period=4.;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
    if(has_waters){
        Water w=water_at(metric_geo(VERTEX.xz+out_to_sea*250.,scales,latitude_factor)+patch);
        water_limit(w,w.depth);
        float all=length(vec2(w.wind_height,w.swell));
        float angle=acos(clamp(-dot(out_to_sea,ripple_axis),-1.,1.));
        // Waves bend around a rock: the lee keeps a little.
        lift=all*(1.-w.fresh)*sqrt(max(.02,met(angle)));
        // Whole seconds. The phase runs over hours and kilometres and must not
        // turn with every small change of the period.
        period=w.swell>w.wind_height?9.:max(2.,round(w.period));
    }
#endif
    // Crests reach the far end of the rock later.
    along=dot(shore,ripple_axis)/(1.56*period*period);
    RECEIVE(VERTEX.xz,0.)
    VERTEX.y-=dot(VERTEX.xz,VERTEX.xz)/12742000.;
    // The sea rises and falls. Drawn nearer on the same line of sight, the foam
    // lies on top of its crests without a shift in the picture.
    vec3 eye=CAMERA_POSITION_WORLD-VERTEX;
    float away=length(eye);
    VERTEX+=eye/away*min(.3*away,(.35+.6*lift)/max(.12,abs(eye.y)/away));
}

// White water of one wave, t seconds after it struck.
float wash(float t,float height,float soft){
    float front=sqrt(.5*9.80665*height)*t;
    return exp(-t/FOAM_LIFE)*(1.-smoothstep(front-soft,front+soft,off));
}
float single(float wave,vec2 cell,vec2 t){
    float r=mix(mix(ring_hash(vec3(cell,wave)),ring_hash(vec3(cell+vec2(1.,0.),wave)),t.x),
        mix(ring_hash(vec3(cell+vec2(0.,1.),wave)),ring_hash(vec3(cell+1.,wave)),t.x),t.y);
    return lift*sqrt(-.5*log(1.-.98*r));
}

// One map of the noise, turned so that its tiles never fall on each other.
float flecks(vec2 axis,float tile,float foot,int k){
    vec2 q=vec2(dot(shore,axis),dot(shore,vec2(-axis.y,axis.x)))/tile;
    return textureLod(grain,q,max(0.,log2(max(.1,foot)*float(textureSize(grain,0).x)/tile)))[k];
}

void fragment(){
    float foot=max(length(dFdx(shore)),length(dFdy(shore)));
    float rough=flecks(vec2(.8,.6),43.,foot,1);
    // Three sizes with their own mean and spread, together nearly normal.
    float lace=.55*(rough-.5)/.208+.62*(flecks(vec2(.38,-.925),13.,foot,0)-.565)/.175+
        .56*(flecks(vec2(-.53,.848),5.3,foot,2)-.5)/.209;
    vec2 q=shore/40.;
    vec2 cell=floor(q),t=smoothstep(vec2(0.),vec2(1.),fract(q));
    float turn=sim_clock/period-along+.5*rough;
    float number=floor(turn),since=fract(turn)*period;
    float soft=1.+.25*off+foot;
    float white=0.;
    // What earlier waves left is still there.
    for(int k=0;k<3;++k){
        float h=single(mod(number-float(k),61.),cell,t);
        white=1.-(1.-white)*(1.-wash(since+float(k)*period,h,soft)*smoothstep(.08,.5,h));
    }
    white*=1.-smoothstep(22.,30.,off);
    // White water breaks up into lace as it dies. The lace covers the share
    // that is left: where a normal variable exceeds its quantile.
    float share=clamp(white,.002,.98);
    float level=log((1.-share)/share)/1.7;
    ALPHA=.92*mix(smoothstep(level-.3,level+.3,lace),white,smoothstep(.5,2.5,foot))*smoothstep(0.,.03,white);
    if(ALPHA<.004)discard;
    NORMAL=normalize((VIEW_MATRIX*vec4(0.,1.,0.,0.)).xyz);
    float transmission=exp(-length(VERTEX)*extinction);
    ALBEDO=vec3(.62,.69,.68)*transmission;
    EMISSION=airlight(haze,normalize(mat3(INV_VIEW_MATRIX)*VERTEX),extinction)*(1.-transmission)*mix(1.,.32,night);
    ROUGHNESS=.8;
    SPECULAR=.25;
    SURFACE_LIGHT;
}
