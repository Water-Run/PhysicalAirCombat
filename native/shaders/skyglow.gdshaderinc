// SPDX-License-Identifier: GPL-3.0-or-later
// The same linear two-channel light atlas the terrain draws. Its mip levels
// conserve area averages. Only the receiving footprint grows with height.
uniform sampler2D city_emitters : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform vec4 city_uv=vec4(0.); // camera UV and signed UV / metre east, south
uniform vec3 city_use=vec3(0.); // residential, work, public
uniform float city_sigma=0.; // near-surface aerosol extinction, 1/m
uniform int city_steps=8;

vec3 upward_light(vec2 offset,float height_m,float footprint_m){
    vec2 uv=city_uv.xy+city_uv.zw*offset;
    vec2 margin=min(uv,1.-uv);
    if(any(lessThanEqual(margin,vec2(0.))))return vec3(0.);
    vec2 scale=vec2(textureSize(city_emitters,0))*city_uv.zw;
    float pitch=max(scale.x,scale.y);
    // A diffuse ground patch seen from height h is weighted by
    // h²/(pi*(r²+h²)²). Two nested footprints approximate its core and
    // tail. Include the step length to keep distant towns continuous.
    float diameter=max(max(720.,1.75*height_m),footprint_m);
    float lod=log2(max(1.,diameter*pitch));
    vec2 local=textureLod(city_emitters,uv,lod).rg;
    vec2 wide=textureLod(city_emitters,uv,lod+1.55).rg;
    vec2 source=mix(local,wide,.32);
    float blocks=source.r*mix(city_use.x,city_use.y,.39);
    float roads=source.g*city_use.z*(.16+.84*smoothstep(.001,.11,source.r));
    // Window and street lamp spectra are representative RGB fits.
    vec3 flux=blocks*vec3(2.2,1.66,1.21)+roads*vec3(1.48,.745,.274);
    float edge=smoothstep(0.,diameter*max(city_uv.z,city_uv.w),min(margin.x,margin.y));
    float up_tau=city_sigma*2100.*(1.-exp(-height_m/2100.));
    return flux*edge*exp(-1.5*up_tau);
}

// First scattering in the boundary layer. Integrate along this particular
// sightline, including curvature and transmission on both light paths.
vec3 urban_sky(vec3 ray,float eye_m,float distance_m,float rain,float base_m){
    if(city_sigma<=0. || distance_m<1. || (eye_m>=16000. && ray.y>=0.))return vec3(0.);
    float stop=min(60000.,distance_m);
    if(ray.y>.01)stop=min(stop,(16000.-eye_m)/ray.y);
    if(ray.y<-.001)stop=min(stop,eye_m/-ray.y);
    if(rain>0. && eye_m<base_m)stop=min(stop,max(4./rain,1000.));
    float last=0.,through=1.;
    vec3 result=vec3(0.);
    for(int i=0;i<8;++i){
        if(i>=city_steps)break;
        float f=(float(i)+1.)/float(city_steps);
        float next=stop*f*f;
        float ds=next-last;
        float t=last+.5*ds;
        last=next;
        vec2 offset=ray.xz*t;
        float h=eye_m+ray.y*t+dot(offset,offset)/12742000.;
        if(h<0.)break;
        float aerosol=city_sigma*exp(-h/2100.);
        float drops=rain*(1.-smoothstep(base_m,base_m+80.,h));
        float extinction_m=aerosol+drops;
        float absorbed=1.-exp(-ds*extinction_m);
        // Large drops scatter mostly forward. Only a small diffuse share
        // returns to the eye. Include the wet upward leg from the ground.
        float scatter=(.235*aerosol+.033*drops)/max(1.e-9,extinction_m);
        vec3 source=upward_light(offset,h,.82*ds)*exp(-.55*rain*min(h,base_m));
        result+=through*absorbed*scatter*source;
        through*=1.-absorbed;
    }
    return result;
}
