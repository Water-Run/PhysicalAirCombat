// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_front, depth_test_disabled, depth_draw_never, blend_mix, shadows_disabled, unshaded, fog_disabled;
// Water condensed in the transonic expansion. The suction field belongs to
// the aircraft. The humid eddies it cools belong to the air: they are looked
// up at the place where each parcel entered the field, so they stream past
// at the airspeed and need no history of earlier frames.
uniform sampler3D eddies:filter_linear,repeat_enable;
uniform sampler2D depth_tex:hint_depth_texture,filter_nearest,repeat_disable;
uniform int samples=26;
uniform vec3 centre;    // reference point in the scene [m]
uniform vec3 aft;       // unit vector along the relative wind
uniform vec3 across;    // unit vector along the span
uniform float radius=6.; // length scale of the airframe [m]
uniform vec2 zone;      // start of the expansion and its end, in radii
uniform float sweep=0.; // lag of the wave per unit distance from the axis
uniform float recovery=.3; // length over which pressure returns, in radii
uniform float onset=.5; // share of the peak suction that saturates the air
uniform float extinction=0.; // per metre at the peak
uniform float evaporation=1.; // distance in which the largest droplets dry [m]
uniform float grain=4.;   // largest droplet, circumference over wavelength
uniform float speed=300.; // airspeed [m/s]
uniform float mixing=0.;  // eddy diffusivity [m2/s]
uniform vec3 wind;      // drift of the air over the ground [m/s]
uniform vec3 smear;     // travel of the air past the lens in one exposure [m]
uniform vec3 daylight=vec3(1.);
uniform vec3 sun=vec3(0.,1.,0.);
varying vec3 corner;

void vertex(){
    corner=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}
float eddy(vec3 p){
    // The cell is a divisor of the 512 m scene grid.
    const float cell=32.;
    float coarse=0.;
    for(int i=-1;i<2;i++)coarse+=textureLod(eddies,(p+smear*(.333*float(i)))/cell,0.).r/3.;
    float fine=textureLod(eddies,p*(3./cell),0.).g-.48;
    return coarse-.54+.42*fine/(1.+length(smear));
}
// Droplets shorter than a wavelength barely scatter, so a thin cloud has a
// soft edge. The argument is droplet area relative to the peak.
float veil_of(float area){
    float x4=grain*grain*grain*grain*area*area;
    return area*x4/(x4+16.);
}
// Droplet area relative to the peak. In the few milliseconds available it
// grows in proportion to the local supersaturation.
float water(vec3 p,bool rough){
    vec3 d=p-centre;
    vec3 up=cross(aft,across);
    float x=dot(d,across)/radius,y=dot(d,up)/radius;
    float rho=length(vec2(x*.8,y*1.12));
    float s=dot(d,aft)/radius-sweep*rho;
    if(s<zone.x)return 0.;
    float aloft=(s-zone.x)*radius/speed;
    float since=max(0.,s-zone.y)*radius/speed;
    // Turbulent mixing widens the drying layer and thins it.
    const float core=.30;
    float spread=1.+2.*mixing*since/(core*radius*radius);
    float h=exp(-max(0.,rho*rho-.012)/(core*spread));
    float n=rough?eddy(p-wind*aloft)*exp(-since*9.):0.;
    float fall=1.-smoothstep(zone.y,zone.y+recovery,s);
    float suction=h*smoothstep(zone.x,zone.y,s);
    float shape=1.15*sqrt(max(0.,suction));
    float wet=max(0.,suction*fall-onset+n*shape*fall);
    float full=1./max(.08,1.-onset);
    wet=min(1.,wet*full);
    // Behind the recompression nothing new condenses. The area of each
    // droplet falls at a steady rate while the flow carries it away.
    if(s>zone.y){
        float made=min(1.,max(0.,h-onset+n*shape)*full/spread);
        wet=max(wet,made-(s-zone.y)*radius/evaporation);
    }
    return wet;
}
void fragment(){
    vec3 from=CAMERA_POSITION_WORLD;
    vec3 ray=normalize(corner-from);
    // Slab test in the box that carries this mesh.
    mat4 inside=inverse(MODEL_MATRIX);
    vec3 o=(inside*vec4(from,1.)).xyz,d=mat3(inside)*ray;
    vec3 a=(-vec3(.5)-o)/d,b=(vec3(.5)-o)/d;
    vec3 near=min(a,b),far=max(a,b);
    float start=max(0.,max(near.x,max(near.y,near.z)));
    float finish=min(far.x,min(far.y,far.z));
    float depth=textureLod(depth_tex,SCREEN_UV,0.).r;
    vec4 clip=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
    finish=min(finish,length(clip.xyz/max(clip.w,1.e-7)));
    if(finish<=start)discard;
    float step_m=(finish-start)/float(samples);
    float jitter=fract(52.982*fract(dot(FRAGCOORD.xy,vec2(.06711056,.00583715))));
    vec3 p=from+ray*(start+step_m*jitter);
    float clear=1.;
    vec3 light=vec3(0.);
    float reach=.16*radius;
    for(int i=0;i<samples;i++){
        float k=extinction*veil_of(water(p,true));
        if(k>1.e-4){
            float part=clear*(1.-exp(-k*step_m));
            // Water between here and the sun, without the eddies. Light
            // scattered many times still fills the shaded side.
            float shade=extinction*reach*(veil_of(water(p+sun*reach*.5,false))+veil_of(water(p+sun*reach*1.6,false)));
            light+=part*mix(vec3(.60,.655,.74),vec3(.965,.97,.975),exp(-.17*shade));
            clear-=part;
            if(clear<.015)break;
        }
        p+=ray*step_m;
    }
    ALPHA=1.-clear;
    ALBEDO=daylight*light/max(.001,1.-clear);
}
