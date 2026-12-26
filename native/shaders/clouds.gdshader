// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled, blend_mix;

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D climate : filter_linear_mipmap,repeat_enable;
uniform sampler3D volume : filter_linear,repeat_enable;
uniform sampler2D jitter_map : filter_nearest,repeat_enable;
uniform vec2 weather_uv;
uniform vec3 sunlight=vec3(0,1,0);
uniform vec3 sun_color=vec3(1.,.913,.761);
uniform vec3 haze;
uniform float altitude;
uniform float clock_s;
uniform float cloud_floor=1700.;
uniform float cloud_top=4560.;
uniform float cloud_cover=.48;
uniform float daylight=1.;
uniform float humidity=.81;
uniform int ray_steps=46;
uniform int scatter_steps=5;
uniform float extinction=.000024;
uniform float jitter_frame=0.;
uniform float max_range=65536.;
uniform float quality=1.;

void vertex(){
    POSITION=vec4(VERTEX.xy,1.0,1.0);
}

float density_at(vec3 world,bool fine) {
    float h=(world.y-cloud_floor)/(cloud_top-cloud_floor);
    if(h<0. || h>1.)return 0.;
    vec2 uv=weather_uv+world.xz/65536.;
    float weather=textureLod(climate,uv,0.).r;
    weather=mix(weather,textureLod(climate,uv*3.+.191,0.).g,.39);
    float platform=clamp((weather-.635+cloud_cover*.431)*3.81,0.,1.);
    if(platform<.012)return 0.;
    float body=smoothstep(.0,.104,h)*(1.-smoothstep(.46+.26*platform,.99,h));
    vec3 p=vec3(uv.x,world.y/65536.,uv.y)*10.;
    p.xz+=vec2(.044,-.107)*h;
    vec3 warping=textureLod(volume,p*1.67,0.).gba-.43;
    p+=warping*.17;
    vec4 shape=textureLod(volume,p,0.);
    float field=shape.r*.771+shape.g*.437+.385*platform-.672;
    field-=(1.-body)*.52;
    if(field<=.01)return 0.;
    if(fine) {
        vec3 q=p*3.+vec3(clock_s*.00134,0.,clock_s*.00067);
        vec4 detail=textureLod(volume,q,0.);
        float cuts=dot(detail.gba,vec3(.55,.295,.155));
        float folds=textureLod(volume,p*9.4+warping*.453,0.).g;
        field-=(.211*(1.-cuts)+.094*(.45-folds))*(1.-smoothstep(.176,.61,field));
    }
    return clamp(field*2.82,0.,1.)*platform*body;
}

float phase(float g,float mu){
    return (1.-g*g)/pow(max(.005,1.+g*g-2.*g*mu),1.5);
}

void fragment(){
    float z=textureLod(scene_depth,SCREEN_UV,0.).r;
    vec4 reconstructed=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,z,1.);
    vec3 eye_ray=reconstructed.xyz/max(reconstructed.w,.00000001);
    float far_m=z<=.0000001?max_range:min(max_range,length(eye_ray));
    vec3 dir=normalize(mat3(INV_VIEW_MATRIX)*eye_ray);
    vec3 origin=CAMERA_POSITION_WORLD+vec3(0.,altitude,0.);
    float vertical=abs(dir.y)<.00001 ? (dir.y<0.?-.00001:.00001) : dir.y;
    float near_t=(cloud_floor-origin.y)/vertical;
    float far_t=(cloud_top-origin.y)/vertical;
    float first=max(0.,min(near_t,far_t));
    float last=min(far_m,max(near_t,far_t));
    if(last-first<=.04 || far_m<.4 || cloud_cover<.001)discard;
    float mu=clamp(dot(dir,sunlight),-1.,1.);
    float forward=.26+.072*phase(.76,mu)+.103*phase(-.27,mu);
    float scatter=clamp(forward,.269,5.3);
    float step_m=clamp((last-first)/float(ray_steps),9.,395.);
    float jitter=fract(textureLod(jitter_map,FRAGCOORD.xy/512.,0.).a+jitter_frame);
    float distance_m=first+jitter*step_m;
    vec3 radiance=vec3(0.);
    float trans=1.;
    float thickness=0.;
    float irradiance=1.;
    float weighted_distance=0.;
    int hits=0;
    for(int k=0;k<96;k++){
        if(k>=ray_steps+12 || distance_m>=last || trans<.009)break;
        vec3 sample_p=origin+dir*distance_m;
        float rho=density_at(sample_p,quality>.5 && distance_m<36000.);
        float stride=min(step_m,max(.0,last-distance_m));
        if(rho>.001) {
            float normalized_alt=clamp((sample_p.y-cloud_floor)/(cloud_top-cloud_floor),0.,1.);
            float absorption=1.-exp(-rho*stride*humidity*.00627);
            if(hits%2==0){
                float toward=0.;
                float length_m=71.;
                float u=47.;
                for(int j=0;j<6;j++){
                    if(j>=scatter_steps)break;
                    toward+=density_at(sample_p+sunlight*u,false)*length_m;
                    length_m*=1.82;
                    u+=length_m;
                }
                float shadow=exp(-toward*.00693*humidity);
                // A broader second lobe stands in for multiple scattering.
                irradiance=.812*shadow+.287*exp(-toward*.00177*humidity);
            }
            hits++;
            float powder=1.-exp(-rho*6.17);
            float edge=mix(.69,1.,powder);
            vec3 ground_light=vec3(.087,.116,.157)*daylight;
            vec3 sky_light=vec3(.465,.546,.671)*daylight;
            vec3 indirect=mix(ground_light,sky_light,smoothstep(.03,.82,normalized_alt));
            indirect+=vec3(.001,.0022,.0045);
            vec3 direct=sun_color*daylight*irradiance*scatter*1.34;
            vec3 color=indirect*(.81+.19*irradiance)+direct*edge;
            float w=trans*absorption;
            radiance+=color*w;
            weighted_distance+=distance_m*w;
            trans*=1.-absorption;
            thickness+=rho*stride;
        }
        distance_m+=step_m;
    }
    float alpha=1.-trans;
    if(alpha<.003)discard;
    float average=weighted_distance/alpha;
    float veil=exp(-average*extinction*.64);
    vec3 integrated=mix(haze,radiance/alpha,veil);
    ALBEDO=integrated;
    ALPHA=clamp(alpha*(1.-smoothstep(max_range*.66,max_range,average)),0.,1.);
}
