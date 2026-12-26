// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
render_mode blend_disabled,unshaded;
uniform sampler2D climate:filter_linear_mipmap,repeat_enable;
uniform sampler3D volume:filter_linear,repeat_enable;
uniform sampler2D jitter_map:filter_nearest,repeat_enable;
uniform sampler2D prior:filter_linear,repeat_disable;
uniform bool reproject=false;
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

float density(vec3 point,bool detail){
    float h=(point.y-cloud_floor)/(cloud_top-cloud_floor);
    if(h<0. || h>1.)return 0.;
    vec2 uv=weather_uv+point.xz/65536.;
    vec2 coverage=textureLod(climate,uv,0.).rg;
    float field=mix(coverage.r,textureLod(climate,uv*2.51+.176,0.).g,.34);
    float cover=smoothstep(.562-cloud_cover*.446,.876-cloud_cover*.421,field);
    if(cover<.009)return 0.;
    float tall=smoothstep(.47,.82,coverage.g*.66+field*.34);
    float top=clamp(.256+cover*.558+tall*.294,.25,.999);
    float layer=smoothstep(.0,.086,h)*(1.-smoothstep(.32*top,top,h));
    vec3 p=vec3(uv.x,point.y/65536.,uv.y)*8.89;
    p.xz+=vec2(.139,-.11)*h;
    vec4 n=textureLod(volume,p,0.);
    float broad=n.r*.658+n.g*.526+.62*cover-.779;
    broad-=(1.-layer)*.528;
    if(broad<.012)return 0.;
    if(detail){
        vec3 curl=(n.gbr-.49)*.231;
        vec4 cells=textureLod(volume,p*3.61+curl+vec3(clock_s*.00074,0.,0.),0.);
        float texture_=cells.g*.65+cells.b*.246+cells.a*.104;
        broad-=.214*(1.-texture_)*(1.-smoothstep(.13,.58,broad));
        broad+=(cells.r-.54)*.082;
        if(quality>1.5 && broad>0. && broad<.33)
            broad+=.085*(textureLod(volume,p*12.74+curl,0.).g-.58);
    }
    return max(0.,min(1.,broad*2.62))*layer*cover;
}

vec4 optical(vec3 dir,vec2 pixel){
    float y=abs(dir.y)<.000036?(dir.y<0.?-.000036:.000036):dir.y;
    float a=(cloud_floor-eye.y)/y;
    float b=(cloud_top-eye.y)/y;
    float start=max(.0,min(a,b));
    float limit=min(max_range,max(a,b));
    if(limit<=start+.056 || cloud_cover<.01)return vec4(0.);
    float base_step=clamp((limit-start)/float(ray_steps),8.,496.);
    float jitter=fract(textureLod(jitter_map,pixel/512.,0.).a+jitter_frame);
    float t=start+base_step*jitter;
    float transmission=1., indirect=0., sunlight_factor=0., depth=0., energy=.96;
    int hits=0;
    for(int k=0;k<98;k++){
        if(k>=ray_steps+13 || t>=limit || transmission<.012)break;
        vec3 point=eye+dir*t;
        float rho=density(point,quality>.1 && t<29900.);
        if(rho<.0009){
            t+=base_step*(hits==0?1.31:1.03);
            continue;
        }
        float stride=min(base_step,limit-t);
        float absorb=1.-exp(-rho*stride*humidity*.0063);
        if((hits%3)==0){
            float tau=0.;
            float r=45.;
            for(int j=0;j<6;j++){
                if(j>=scatter_steps)break;
                tau+=density(point+sunlight*r,false)*r;
                r*=2.39;
            }
            float extinction=tau*humidity;
            energy=.849*exp(-extinction*.00818)+.247*exp(-extinction*.0016);
        }
        float weight=transmission*absorb;
        float powder=1.-exp(-rho*6.1);
        float height=clamp((point.y-cloud_floor)/(cloud_top-cloud_floor),0.,1.);
        indirect+=weight*(.18+.82*smoothstep(.021,.91,height))*(.72+.28*energy);
        sunlight_factor+=weight*energy*(.64+.36*powder);
        depth+=weight*t;
        transmission*=1.-absorb;
        ++hits;
        t+=base_step;
    }
    float alpha=1.-transmission;
    if(alpha<.002)return vec4(0.);
    float average=depth/alpha;
    return vec4(indirect,sunlight_factor,depth/max_range,alpha)*(1.-smoothstep(.72*max_range,max_range,average));
}

void fragment(){
    vec2 plane=(UV*2.-1.)*vec2(1.,-1.)*slope;
    vec3 dir=normalize(forward+right*plane.x+up*plane.y);
    vec4 now=optical(dir,FRAGCOORD.xy);
    if(reproject && now.a>.004){
        vec3 ray=dir*(max_range*now.b/now.a)+shift;
        float z=dot(ray,old_forward);
        vec2 uv=.5+.5*vec2(dot(ray,old_right),-dot(ray,old_up))/(max(z,.001)*old_slope);
        if(z>0. && all(greaterThan(uv,vec2(.001))) && all(lessThan(uv,vec2(.999)))){
            vec4 old=textureLod(prior,uv,0.);
            float far_z=abs(old.b/max(.003,old.a)-now.b/now.a);
            float history=.812*(1.-smoothstep(.08,.46,abs(old.a-now.a)))*
                               (1.-smoothstep(.001,.027,far_z));
            now=mix(now,old,history);
        }
    }
    COLOR=now;
}
