// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec3 haze;
#include "res://shaders/air.gdshaderinc"
uniform float extinction;
uniform float night;
uniform float reach;
uniform float convergence;
uniform sampler2D ground : filter_linear,repeat_disable;
uniform sampler2D grain : filter_linear_mipmap,repeat_enable;
uniform sampler2D satellite : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform vec2 origin;
uniform vec2 scales;
uniform float altitude;
uniform vec3 sun;
varying vec3 absolute;
varying vec2 terrain_uv;
varying float green;
varying flat vec3 eye;
varying flat vec3 span;
varying flat float panel;
varying vec3 local;
varying float range_m;
vec2 patch_at(vec2 p){
    vec2 metric=vec2(p.x,-p.y)/scales;
    metric.x*=1.-convergence*p.y;
    return origin+metric;
}
float elevation(vec2 p){
    return textureLod(ground,(patch_at(p)*900.+.5)/2701.,0.).r-altitude;
}
void vertex(){
    span=INSTANCE_CUSTOM.xyz;
    panel=UV2.x;
    green=0.;
    local=vec3(VERTEX.x,VERTEX.y*span.y+UV2.y,VERTEX.z*span.x*.5);
    if(panel>1.5 && panel<2.5){
        local.z=sign(local.z)*(span.x*.5+.712*UV.x);
    }
    if(panel>4.5){
        vec3 centre=MODEL_MATRIX[3].xyz;
        float t=panel>5.5?0.:VERTEX.x;
        vec2 axis=MODEL_MATRIX[0].xz;
        // A sloping open cutting and an underpass are not the same
        // silhouette. Use the local DEM slope to determine exposed fill.
        float rise=elevation(centre.xz+axis*47.)-centre.y;
        float hill=smoothstep(.2,6.,rise+.012*clamp(altitude+centre.y,0.,240.));
        float extent=span.x*.5+.715;
        float verge=mix(1.11,6.34,hill)*(1.+t*.45);
        float outside=panel>5.5?VERTEX.x:clamp((abs(VERTEX.z)-.48)/.52,0.,1.);
        local.x=-.93+t*mix(5.42,25.,hill)-outside*1.3*(1.-t);
        local.z=sign(VERTEX.z)*(extent*min(1.,abs(VERTEX.z)/.48)+outside*verge);
        float top=span.y+.714+.36*sin(t*3.14);
        float fill=1.-smoothstep(.0,1.,outside);
        float side=1.-smoothstep(.17,1.,t);
        vec3 below=(MODEL_MATRIX*vec4(local,1.)).xyz;
        float base=elevation(below.xz)-centre.y;
        local.y=mix(base-.26,max(base+.06,top),fill*side);
        if(panel>5.5){
            local.x-=.042;
            if(VERTEX.y<.5)local.y=base-.49;
        }
        green=hill*fill;
    }
    vec3 p=(MODEL_MATRIX*vec4(local,1.)).xyz;
    terrain_uv=patch_at(p.xz)*vec2(.33333333,-.33333333)+vec2(0.,1.);
    absolute=p;
    float adjust=p.x*p.z*convergence;
    p.x+=adjust;
    float curve=dot(p.xz,p.xz)/12742000.;
    p.y-=curve;
    eye=mat3(inverse(MODEL_MATRIX))*(CAMERA_POSITION_WORLD-MODEL_MATRIX[3].xyz-vec3(adjust,-curve,0.));
    range_m=length(p.xz);
    POSITION=PROJECTION_MATRIX*VIEW_MATRIX*vec4(p,1.);
}
float narrow(float offset,float w){
    float filter_m=max(fwidth(offset)*.5,.0001);
    return (1.-smoothstep(w-filter_m,w+filter_m,abs(offset)))*min(1.,w/filter_m);
}
void fragment(){
    if((eye.x>-.3 && panel<4.5) || range_m>reach)discard;
    float width=span.x;
    bool rail=span.z>.5;
    float day=1.-night;
    vec3 concrete=mix(vec3(.045,.043,.039),vec3(.324,.323,.303),day);
    vec3 ink=concrete;
    vec3 amber=vec3(1.,.432,.092);
    if(panel<.5){
        // Clip a barrel-vault profile to the existing clear width. The
        // wall and ceiling colours are sampled along the eye ray, not
        // painted on the terrain at a prescribed heading.
        float lateral=abs(2.*UV.x-1.);
        float arch=.615+.353*sqrt(max(0.,1.-lateral*lateral));
        float surround=smoothstep(arch-.02,arch+.003,UV.y);
        vec3 v=local-eye;
        vec2 ray=v.yz/max(.08,v.x);
        float end_y=(ray.x>=0.?span.y:0.)-local.y;
        float end_z=sign(ray.y)*width*.5-local.z;
        float wy=abs(end_y)/max(.0001,abs(ray.x));
        float wz=abs(end_z)/max(.0001,abs(ray.y));
        float z=min(wy,wz);
        vec2 mark=local.yz+ray*min(z,120.);
        float depth_loss=exp(-z*.079);
        bool side=wz<wy;
        vec3 lining=vec3(.019,.021,.022);
        if(side){
            float tiles=step(fract(mark.x*.88),.07)*.08;
            lining=vec3(.106,.111,.112)*(1.-tiles);
            lining*=.47+.52*smoothstep(0.,1.6,mark.x);
            lining+=vec3(.21,.19,.144)*narrow(mark.x-1.2,.09);
        }else if(ray.x<0.){
            float edge=min(abs(mark.y+.422*width),abs(mark.y-.422*width));
            if(rail)edge=abs(abs(mark.y)-.7175);
            lining+=vec3(.228)*narrow(edge,.072);
        }
        float pitch=fract(z/9.);
        float lamp=exp(-abs(pitch-.5)*31.);
        float row=abs(mark.x/span.y-.83);
        float glow=lamp*exp(-row*43.)*float(side);
        vec3 warm=vec3(.99,.61,.294);
        float carpet=(.36+.64*pow(max(sin(3.141593*pitch),0.),2.));
        float reflected=.013+.047*carpet;
        if(side)reflected*=.64+exp(-row*14.);
        if(ray.x<0. && !side){
            float edge=abs(abs(mark.y)-width*.4);
            reflected+=.131*narrow(edge,.074);
            if(!rail)reflected+=.077*narrow(mark.y,.076)*smoothstep(.04,.22,pitch)*(1.-smoothstep(.37,.51,pitch));
        }
        float depth=exp(-z*.041);
        vec3 recess=lining*depth_loss*(.4+.51*day)+warm*reflected*depth*(.38+1.43*night);
        recess+=amber*glow*depth_loss*(.75+night*1.3);
        ink=mix(recess,concrete*(.81+.19*UV.y),surround);
        ink*=1.-.22*(1.-smoothstep(.0,.011,abs(arch-UV.y)));
    }else if(panel<1.5){
        ink*=.78+smoothstep(.12,.28,UV.y)*.22;
        ink*=1.-.22*smoothstep(.85,.92,UV.y);
    }else if(panel<3.5){
        float y=local.y;
        float band=smoothstep(.34,.51,y)*(1.-smoothstep(1.51,1.68,y));
        float phase=fract(y*1.4+UV.x*.55);
        vec3 paint=mix(vec3(.026),vec3(.745,.488,.062),step(.5,phase));
        ink=mix(concrete,paint*(.46+.54*day),band);
    }else if(panel>5.5){
        float joint=abs(fract(local.y/.638)-.5);
        float seam=.724+.276*smoothstep(.001,.043,joint);
        float stratum=.89+.11*sin(local.z*1.7-local.y*.62);
        ink=concrete*seam*stratum*(.56+.23*UV.y);
    }else if(panel>4.5){
        vec3 surface=texture(satellite,terrain_uv).rgb;
        vec4 micro=texture(grain,local.xz/17.);
        vec3 n=normalize(cross(dFdx(absolute),dFdy(absolute)));
        if(n.y<0.)n*=-1.;
        n=normalize(mix(n,vec3(0.,1.,0.),.67));
        float exposure=.73+1.18*max(0.,dot(n,sun));
        vec3 soil=mix(surface,vec3(.137,.185,.092),.23*green);
        ink=soil*(day*exposure+.024)*(.806+.36*micro.r+.087*micro.a);
    }else{
        vec2 p=(UV-.5)*vec2(2.45,1.);
        float halo=exp(-dot(p,p)*9.);
        ink=mix(concrete,amber*(1.41+night*2.06),halo);
    }
    float dist=length(eye-local);
    float trans=exp(-dist*extinction);
    ALBEDO=mix(airlight(haze,normalize(mat3(INV_VIEW_MATRIX)*VERTEX),extinction),ink,trans);
}
