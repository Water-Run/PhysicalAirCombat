// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform sampler2D grain : filter_linear_mipmap_anisotropic,repeat_enable;
uniform float runway_length=2400.;
uniform bool parallel_lane=true;
uniform float runway_width=50.;
uniform vec4 numbers=vec4(0,8,2,6);
uniform vec2 modifiers=vec2(0.);
uniform float rain=0.;
uniform float extinction=.000025;
uniform vec3 haze=vec3(.57,.71,.85);
#include "res://shaders/air.gdshaderinc"
#define STREET_LEVEL
#include "res://shaders/surface_light.gdshaderinc"
uniform float night=0.;
uniform bool ground_ready=false;
uniform sampler2D detailed:filter_linear,repeat_disable;
uniform vec2 patch;
uniform vec2 scales;
uniform float latitude_factor;
uniform float origin_height;
uniform float rim=80.;
uniform float stride=8.;
uniform vec2 phase;
uniform vec2 runway_origin;
uniform vec2 runway_axis;
uniform vec3 runway_dims;
#include "res://shaders/road_clip.gdshaderinc"
#include "res://shaders/pavement_plane.gdshaderinc"
varying vec2 plan;

float rect(vec2 p,vec2 half_extent,vec2 aa) {
    vec2 coverage=1.-smoothstep(half_extent-aa,half_extent+aa,abs(p));
    return coverage.x*coverage.y;
}
float strip(float x,float half_width,float aa) {
    return 1.-smoothstep(half_width-aa,half_width+aa,abs(x));
}
float distance_line(vec2 p,vec2 a,vec2 b) {
    vec2 ab=b-a;
    return length(p-a-clamp(dot(p-a,ab)/dot(ab,ab),0.,1.)*ab);
}
float stencil(vec2 p,int n,float smoothness) {
    // Original segmented pavement stencil, with open chamfered corners.
    if(abs(p.y)>1.47 || abs(p.x)>1.32)return 0.;
    float d=8.;
    if(n==1){
        d=min(distance_line(p,vec2(0.,-.94),vec2(0.,.96)),distance_line(p,vec2(-.49,.59),vec2(0.,.94)));
    }else if(n==4) {
        d=min(distance_line(p,vec2(.28,-.94),vec2(.28,.94)),
            min(distance_line(p,vec2(-.58,-.31),vec2(.61,-.31)),distance_line(p,vec2(.19,.94),vec2(-.56,-.31))));
    }else{
        vec2 a=vec2(-.48,.9), b=vec2(.48,.9), c=vec2(.48,0.), e=vec2(.48,-.9);
        vec2 f=vec2(-.48,-.9), g=vec2(-.48,0.);
        if(n!=6)d=min(d,distance_line(p,a,b));
        if(n==6)d=min(d,distance_line(p,vec2(.19,.93),g));
        if(n!=0 && n!=7)d=min(d,distance_line(p,c,g));
        if(n!=7)d=min(d,distance_line(p,e,f));
        if(n!=6 && n!=5 && n!=7)d=min(d,distance_line(p,b,c));
        if(n!=2 && n!=7)d=min(d,distance_line(p,c,e));
        if(n==0 || n==2 || n==6 || n==8)d=min(d,distance_line(p,f,g));
        if(n==0 || n==5 || n==8 || n==9)d=min(d,distance_line(p,g,a));
        if(n==7)d=min(d,distance_line(p,b,vec2(-.19,-.93)));
    }
    return (1.-smoothstep(.097-smoothness,.115+smoothness,d))*step(abs(p.x),.583)*step(abs(p.y),1.0);
}

void vertex() {
    plan=vec2(VERTEX.x,-VERTEX.z);
    vec3 world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
    RECEIVE(world.xz,world.y+air_origin.z)
    VERTEX.y-=dot(world.xz,world.xz)/12742000.;
    // Distant paint can lie entirely under a coarse terrain triangle.
    // Match that triangle when away from the survey plane on final.
    float radial=max(abs(world.x),abs(world.z));
    if(ground_ready && radial>1100.){
        vec2 a,u,v;
        float bed=road_plane(world.xz,a,u,v).x-origin_height-MODEL_MATRIX[3].y;
        VERTEX.y+=max(0.,bed+.066-VERTEX.y)*smoothstep(1100.,3300.,radial);
    }
}
void fragment(){
    vec2 aa=clamp(fwidth(plan)*.714,vec2(.0015),vec2(1.,4.));
    vec2 p=plan;
    float h=.5*runway_width;
    float l=runway_length;
    float x=abs(p.x),u=min(p.y,l-p.y);
    float axial=clamp(p.y,0.,l);
    float taxi=133.;
    float entry=clamp(0.035*l,61.,93.);
    float spacing=(l-2.*entry)/4.;
    float exit_center=entry+clamp(round((p.y-entry)/spacing),0.,4.)*spacing;
    float trans=p.y-exit_center;
    float shoulder=max(x-h,max(-p.y,p.y-l));
    vec2 yard=vec2(p.x-194.,p.y-l*.52);
    float apron=rect(yard,vec2(65.,l*.183),aa);
    float link=rect(vec2(p.x-taxi*.5,trans),vec2(taxi*.5,10.75),aa);
    float parallel=rect(vec2(p.x-taxi,p.y-l*.5),vec2(10.75,l*.5-entry+10.75),aa);
    float threshold=step(0.,u);
    float runway=step(x,h)*threshold;
    float joins=1.-smoothstep(16.,22.,length(vec2(max(0.,p.x-taxi+12.),max(0.,abs(trans)-9.))));
    float broad=step(0.,p.x)*step(p.x,taxi)*step(abs(trans),14.)*joins;
    float paved=parallel_lane ? max(max(apron,link),max(parallel,broad)) : 0.;
    if(shoulder>4.82 && paved<.01 && (x>h || u< -47.))discard;
    vec4 noisy=texture(grain,p/11.57);
    vec4 pores=texture(grain,p/1.07);
    vec4 weather=texture(grain,p/141.);
    float fine=1.-smoothstep(7.,126.,length(VERTEX));
    float aggregate=(pores.a-.5)*.189+(noisy.r-.5)*.117+(weather.r-.5)*.13;
    float groove=sin(plan.y*101.)*.016*(1.-smoothstep(.004,.047,aa.y));
    vec2 slab=abs(mod(p+vec2(.593,.112),vec2(5.4,6.9))-vec2(2.7,3.45));
    float slit=max(strip(slab.x,.013,aa.x),strip(slab.y,.011,aa.y));
    float tar=strip(abs(mod(p.x+3.8,3.8)-1.9),.011,aa.x);
    float joint=strip(u+2.,.16,aa.y);
    vec3 asphalt=vec3(.102,.105,.11)*(1.+aggregate+groove-tar*.25-slit*.08);
    vec3 concrete=vec3(.197,.191,.175)*(1.+aggregate-slit*.24);
    vec3 color=mix(vec3(.084,.081,.079)*(1.+aggregate),mix(asphalt,concrete,apron),paved);
    color=mix(color,asphalt*(1.-joint*.41),runway);
    float white=0.,yellow=0.,rubber=0.;
    if(runway>.5){
        white=strip(x-(h-.76),.417,aa.x);
        white=max(white,rect(vec2(x,mod(p.y,60.)-30.),vec2(.462,15.),aa)*step(99.,u));
        float dash=strip(abs(mod(x-.91,3.33)-1.665),.91,aa.x);
        white=max(white,dash*step(1.01,x)*step(x,h-2.)*strip(u-21.5,14.7,aa.y));
        bool front=p.y<l*.5;
        vec2 number=front?numbers.xy:numbers.zw;
        float sign_x=front?p.x:-p.x;
        if(u>38. && u<83.){
            vec2 q=vec2(sign_x/4.1,(u-59.)/10.1);
            float factor=clamp(aa.x/4.1+aa.y/10.,.002,.35);
            float digit=stencil(vec2(q.x+.79,q.y),int(number.x),factor);
            digit=max(digit,stencil(vec2(q.x-.79,q.y),int(number.y),factor));
            white=max(white,digit);
            float letter=front?modifiers.x:modifiers.y;
            if(letter>.5){
                vec2 v=vec2(sign_x/3.,(u-78.)/6.);
                vec2 stroke=aa/vec2(3.,6.);
                float shape=rect(v+vec2(.405,0.),vec2(.118,.766),stroke);
                if(letter<1.5 || letter>2.5)
                    shape=max(shape,rect(v+vec2(0.,.67),vec2(.51,.1),stroke));
                if(letter>1.5)
                    shape=max(shape,rect(v-vec2(0.,.67),vec2(.51,.1),stroke));
                if(letter>1.5 && letter<2.5){
                    shape=max(shape,rect(v-vec2(.396,.33),vec2(.118,.349),stroke));
                    shape=max(shape,rect(v,vec2(.51,.086),stroke));
                    float diagonal=distance_line(v,vec2(-.33,0.),vec2(.411,-.689));
                    shape=max(shape,1.-smoothstep(.108-factor,.11+factor,diagonal));
                }
                white=max(white,shape);
            }
        }
        float aim=min(318.,l*.21);
        white=max(white,rect(vec2(x-h*.523,u-aim),vec2(min(3.26,h*.16),min(22.1,l*.016)),aa));
        if(l>1350. && u>101. && u<817.){
            float band=round(u/150.);
            float bars=strip(mod(x-h*.409,3.)-1.5,.8,aa.x)*strip(u-150.*band,11.,aa.y);
            if(band!=2.)white=max(white,bars*step(h*.409,x)*step(x,h*.409+(band<2.?9.:band<4.?6.:3.)));
        }
        float tire0=texture(grain,vec2(p.x*.036,u*.000584)).a;
        float tire1=texture(grain,vec2(p.x*.37,u*.0039)).r;
        float track=exp(-pow(abs(x-2.37)/2.03,2.))*1.18+exp(-x*.76)*.36;
        rubber=smoothstep(55.,aim,u)*(1.-smoothstep(aim+40.,min(l*.49,930.),u))*track*(.14+.51*tire0+.28*tire1);
        color*=1.-clamp(rubber,.0,.766);
    }else if(u<0. && x<h){
        yellow=strip(mod(u-x+7.2,11.4)-5.7,.482,aa.y)*step(3.,-u);
    }
    if(paved>.01){
        yellow=max(yellow,strip(p.x-taxi,.124,aa.x)*parallel);
        yellow=max(yellow,strip(trans,.119,aa.y)*link);
        yellow=max(yellow,strip(abs(abs(trans)-9.48)-.34,.072,aa.y)*link*step(h+2.,p.x));
        yellow=max(yellow,strip(abs(p.x-taxi)-9.91,.119,aa.x)*parallel);
        if(link>.5){
            white=max(white,strip(abs(p.x-h-25.)-.47,.147,aa.x)*step(abs(trans),9.9));
        }
        if(apron>.5 && p.x>taxi+9.){
            float lane=mod(yard.y,47.1)-23.55;
            yellow=max(yellow,step(p.x,218.)*strip(lane,.074,aa.y));
            yellow=max(yellow,rect(vec2(p.x-214.,lane),vec2(.161,2.8),aa));
        }
    }
    float pigment=(1.-.38*noisy.a*fine)*(1.-.49*rubber)*(.89+.084*weather.b);
    color=mix(color,vec3(.755,.531,.045),yellow*pigment);
    color=mix(color,vec3(.86,.832,.759),white*pigment);
    float film=rain*smoothstep(.25,.83,weather.r+noisy.r*.18);
    float distance_m=length(VERTEX);
    float high=max(0.,origin_height+INV_VIEW_MATRIX[3].y+.45*(mat3(INV_VIEW_MATRIX)*VERTEX).y);
    float air=exp(-distance_m*extinction*exp(-high*.000155));
    ALBEDO=color*air*(1.-film*.36);
    EMISSION=airlight(haze,normalize(mat3(INV_VIEW_MATRIX)*VERTEX),extinction)*(1.-air);
    ROUGHNESS=clamp(.824+aggregate*.33-.57*film-.09*white,.13,.96);
    METALLIC=.012;
    SPECULAR=.331+film*.149;
    NORMAL=normalize(mat3(VIEW_MATRIX)*normalize(vec3((pores.g-.5)*.19*fine,1.,(pores.b-.5)*.19*fine)));
    SURFACE_LIGHT;
}
