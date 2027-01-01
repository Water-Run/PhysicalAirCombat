// SPDX-License-Identifier: GPL-3.0-or-later
// Single scattering below a broken deck. Reuse the advected 3D density
// and evaporating rain of the cloud marcher, including its absolute datum.
uniform sampler2D climate:filter_linear,repeat_enable;
uniform sampler3D volume:filter_linear,repeat_enable;
uniform vec2 weather_uv;
uniform float clock_s;
uniform float humidity;
#include "res://shaders/cloud_field.gdshaderinc"

// Slant optical depth from a drop toward the key light. Estimate the layer at
// the intercept, then sample its broad density (no sub-voxel erosion).
float beam_visibility(vec3 p,float rain){
    float inv_sine=1./max(.045,sunlight.y);
    float slant=max(0.,rain_base-p.y)*inv_sine;
    vec2 uv=weather_uv+(p.xz+sunlight.xz*slant)/WX_WIDTH;
    vec4 cell=textureLod(climate,uv,0.);
    float base=5100.*cell.r;
    float width=max(80.,15300.*cell.g-base);
    if(p.y>=base+width)return 1.;
    float sample_m=max(0.,base+.34*width-p.y)*inv_sine;
    float depth=density(p+sunlight*sample_m,false,sample_m)*humidity*.0063*
        min((base+width-max(base,p.y))*.68*inv_sine,12000.);
    // Within a rain shaft, attenuate the incident leg as well.
    return exp(-depth-rain*min(6000.,max(0.,base-p.y)*inv_sine));
}

// Primary bow. One internal reflection between two refractions; the
// stationary deviation gives sin²(i)=(4-n²)/3. The spectral indices are
// fixed for liquid water, so the driver can fold the three peak angles.
vec3 primary_bow(float mu){
    const vec3 n=vec3(1.331,1.336,1.343);
    vec3 sine_i=sqrt((4.-n*n)/3.);
    vec3 radius=degrees(4.*asin(sine_i/n)-2.*asin(sine_i));
    float angle=degrees(acos(clamp(-mu,-1.,1.)));
    // Fitted bandwidth includes the finite solar disc.
    vec3 offset=(angle-radius)/vec3(.43,.46,.51);
    return exp(-.5*offset*offset);
}

vec3 air_light(vec3 eye,vec3 ray,float mu,float end_m){
    bool bow=solar_gate>0. && showers && mu>-.79 && mu<-.71;
    if(!bow && mu<=.58)return vec3(0.);
    // The lower atmosphere ends at the cloud base. A view from above can
    // enter it through a hole. No samples behind opaque scene geometry.
    float start=ray.y<-.0001?max(0.,(eye.y-5100.)/-ray.y):0.;
    float stop=min(16000.,end_m);
    if(ray.y>.0001)stop=min(stop,(5100.-eye.y)/ray.y);
    if(ray.y<-.0001)stop=min(stop,eye.y/-ray.y);
    if(stop<=start || (eye.y>=5100. && ray.y>=0.))return vec3(0.);
    int steps=bow?12:(quality>2.5?10:6);
    float integral=0.,trans=1.;
    float last=start;
    for(int i=0;i<12;i++){
        if(i>=steps || trans<.005)break;
        float f=(float(i)+1.)/float(steps);
        float next=mix(start,stop,bow?f*f:f);
        float ds=next-last;
        vec3 p=eye+ray*(last+.5*ds);
        last=next;
        float mist=max(0.,extinction-.6*rain_haze)*exp(-max(p.y,0.)/5400.);
        float rain=showers?shower(p):0.;
        float sigma=mist+rain;
        float absorbed=1.-exp(-sigma*ds);
        float scatter=bow?rain:mist+.24*rain;
        if(scatter>0.){
            float light=beam_visibility(p,rain);
            integral+=trans*absorbed*light*scatter/max(1.e-8,sigma);
        }
        trans*=1.-absorbed;
    }
    // The scene already includes the extinction and diffuse sky terms.
    // Add only directional in-scattering. phase() is normalized to 4 pi.
    if(bow)return sun_color*solar_gate*integral*1.18*primary_bow(mu);
    vec3 light=sun_color*solar_gate+vec3(.048,.069,.102)*lunar_filter*moonlight*(1.-daylight);
    return light*integral*.083*phase(.71,mu)*smoothstep(.58,.88,mu);
}
