// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
render_mode blend_disabled,unshaded;
uniform sampler2D climate:filter_linear,repeat_enable;
uniform sampler3D volume:filter_linear,repeat_enable;
uniform sampler2D jitter_map:filter_nearest,repeat_enable;
uniform sampler2D prior:filter_linear,repeat_disable;
uniform bool reproject=false;
uniform float pixel_motion=0.;
uniform vec3 eye;
uniform vec3 right;
uniform vec3 up;
uniform vec3 forward;
uniform vec2 slope;
uniform vec3 old_right;
uniform vec3 old_up;
uniform vec3 old_forward;
uniform vec3 shift;
uniform vec2 old_slope;
uniform vec2 weather_uv;
uniform vec3 sunlight;
uniform float clock_s;
uniform float cloud_floor;
uniform float cloud_top;
uniform float cloud_cover;
uniform float humidity;
uniform float jitter_frame;
uniform float max_range;
uniform float quality;
uniform int ray_steps;
uniform int scatter_steps;

uniform float parity;
uniform bool interleave=false;
#include "res://shaders/cloud_field.gdshaderinc"

vec4 optical(vec3 dir,vec2 pixel){
    float y=abs(dir.y)<.000036?(dir.y<0.?-.000036:.000036):dir.y;
    float a=(cloud_floor-eye.y)/y;
    float b=(cloud_top-eye.y)/y;
    float start=max(.0,min(a,b));
    float limit=min(max_range,max(a,b));
    if(limit<=start+.056 || cloud_cover<.01)return vec4(0.);
    float base_step=clamp((limit-start)/float(ray_steps),8.,496.);
    float jitter=fract(textureLod(jitter_map,pixel/512.,0.).a+jitter_frame);
    // Do not leave a hole between the observer and the first sample
    // while crossing a cloud. Refine the fog column immediately.
    if(start<1. && quality>1.5)jitter*=.37;
    float t=start+base_step*jitter;
    bool refined=false;
    float transmission=1., indirect=0., sunlight_factor=0., depth=0., energy=.96;
    int hits=0;
    for(int k=0;k<112;k++){
        if(k>=ray_steps+24 || t>=limit || transmission<.01)break;
        vec3 point=eye+dir*t;
        float rho=density(point,quality>.1 && t<29900.,t);
        if(rho<.0009){
            t+=base_step*(hits==0?1.31:1.03);
            continue;
        }
        // Re-enter the first occupied interval with a smaller step.
        // The entry point drives both silver lining and parallax.
        if(!refined && quality>1.5){
            refined=true;
            t=max(start,t-base_step*(.91-.32*jitter));
            continue;
        }
        float detail_stride=quality>1.5 && hits<8?mix(.326,.78,smoothstep(900.,12200.,t)):1.;
        float stride=min(base_step*detail_stride,limit-t);
        float absorb=1.-exp(-rho*stride*humidity*.0063);
        if(hits==0 || (quality>1.5 && hits<5) || (hits%3)==0){
            float tau=0.;
            float r=quality>1.5?31.:45.;
            for(int j=0;j<6;j++){
                if(j>=scatter_steps)break;
                if(tau*humidity>493.)break;
                float delta=r*1.41;
                tau+=density(point+sunlight*r,j==0 && quality>1.5,t)*delta;
                r+=delta;
            }
            float extinction=tau*humidity;
            // Direct, once-scattered and diffuse terms. Attenuation
            // decreases between orders, as does the incident energy.
            energy=.902*exp(-extinction*.00669)+.29*exp(-extinction*.00187)+
                   .085*exp(-extinction*.00041);
        }
        float weight=transmission*absorb;
        float powder=1.-exp(-rho*6.1);
        // Normalize against the local deck rather than the deepest
        // cloud anywhere on the map. Shallow clouds can have lit tops.
        vec4 layer=textureLod(climate,weather_uv+point.xz/WX_WIDTH,0.);
        float height=clamp((point.y-5100.*layer.r)/max(80.,15300.*layer.g-5100.*layer.r),0.,1.);
        float occlusion=(.122+.85*smoothstep(.03,.93,height))*(.49+.51*energy);
        indirect+=weight*occlusion*(1.-.27*layer.a*(1.-height));
        sunlight_factor+=weight*energy*(.69+.31*powder);
        depth+=weight*t;
        transmission*=1.-absorb;
        ++hits;
        t+=stride;
    }
    float alpha=1.-transmission;
    if(alpha<.002)return vec4(0.);
    float average=depth/alpha;
    return vec4(indirect,sunlight_factor,depth/max_range,alpha)*(1.-smoothstep(.72*max_range,max_range,average));
}

vec4 solve_clouds(vec2 screen_uv,vec2 coord){
    vec2 plane=(screen_uv*2.-1.)*vec2(1.,-1.)*slope;
    vec3 dir=normalize(forward+right*plane.x+up*plane.y);
    // Alternate ray families. Reconstruct the previous sample at its
    // inferred scattering distance, recompute newly exposed image edges.
    if(interleave && reproject && mod(floor(coord.x)+floor(coord.y)+parity,2.)<1.){
        float projection=dot(dir,old_forward);
        vec2 coords=.5+.5*vec2(dot(dir,old_right),-dot(dir,old_up))/(max(.001,projection)*old_slope);
        if(projection>0. && all(greaterThan(coords,vec2(.002))) && all(lessThan(coords,vec2(.998)))){
            vec4 old=textureLod(prior,coords,0.);
            if(old.a<.003 && pixel_motion<.45 && length(shift)<1.6)return vec4(0.);
            float depth=max_range*old.b/max(.003,old.a);
            vec3 ray=dir*depth+shift;
            float z=dot(ray,old_forward);
            vec2 corrected=.5+.5*vec2(dot(ray,old_right),-dot(ray,old_up))/(max(.001,z)*old_slope);
            if(z>0. && distance(coords,corrected)<.011 && all(greaterThan(corrected,vec2(.001))) && all(lessThan(corrected,vec2(.999)))){
                vec4 sample_=textureLod(prior,corrected,0.);
                if(old.a>=.003 && abs(sample_.a-old.a)<.16 && abs(old.b-sample_.b)<.021){
                    sample_.b=max(0.,sample_.b-sample_.a*dot(dir,shift)/max_range);
                    return sample_;
                }
            }
        }
    }
    vec4 now=optical(dir,coord);
    if(reproject && now.a>.004){
        vec3 ray=dir*(max_range*now.b/now.a)+shift;
        float z=dot(ray,old_forward);
        vec2 uv=.5+.5*vec2(dot(ray,old_right),-dot(ray,old_up))/(max(z,.001)*old_slope);
        if(z>0. && all(greaterThan(uv,vec2(.001))) && all(lessThan(uv,vec2(.999)))){
            vec4 old=textureLod(prior,uv,0.);
            float far_z=abs(old.b/max(.003,old.a)-now.b/now.a);
            float history=mix(.775,.429,smoothstep(.7,7.,pixel_motion))*
                            (1.-smoothstep(.046,.37,abs(old.a-now.a)))*
                            (1.-smoothstep(.001,.024,far_z));
            // Reprojection may smooth noise, but cannot import a bright
            // cloud edge from another depth or its old scattering range.
            old.b=max(0.,old.b-old.a*dot(dir,shift)/max_range);
            vec4 radius=vec4(.215,.244,.016,.201);
            now=mix(now,clamp(old,now-radius,now+radius),history);
        }
    }
    return now;
}
void fragment(){COLOR=solve_clouds(UV,FRAGCOORD.xy);}
