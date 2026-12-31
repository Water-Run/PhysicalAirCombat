// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, diffuse_burley,specular_schlick_ggx;
uniform float length_m=15.;
uniform float span_m=9.;
uniform float lift=0.;
uniform bool apron=false;
varying vec3 local;
void vertex(){local=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
float line(float value,float width,float aa){return 1.-smoothstep(width,width+aa,abs(value));}
float hash(vec2 p){
    vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
void fragment(){
    vec2 pos=local.xz;
    float length_=max(length_m,span_m);
    vec2 st=pos/(length_*.32);
    float aa=max(.0001,length(fwidth(pos))*.617);
    vec2 c=abs(fract(st+.5)-.5);
    float strip=line(min(c.x,c.y)*length_*.32,.006,aa);
    float glare=smoothstep(.577,.995,hash(floor(pos*175.)));
    vec3 base=mix(vec3(.043,.058,.079),vec3(.013,.018,.029),smoothstep(.16,1.43,length(st)*.16));
    base*=.974+.062*hash(floor(st+.5))+.091*glare;
    base*=1.-.43*strip*clamp(.09/aa,0.,1.);
    vec2 offset=pos+vec2(0.,.085*length_m);
    float r=length(offset);
    float angle=atan(offset.y,offset.x);
    float perimeter=length_*.587;
    float radius=r-perimeter;
    float paint=line(radius,.026,aa)+line(radius-.14,.012,aa);
    float marks=fract(angle*42./3.14159265);
    paint+=line(marks-.5,.035,max(.001,aa*.29))*(1.-smoothstep(.091,.115,abs(radius+.17)));
    float guide=line(abs(offset.x)-length_*.68,.038,aa);
    float centre=line(offset.x,.035,aa)*smoothstep(.435,.458,abs(offset.y/length_));
    vec3 stripe=mix(vec3(.27,.35,.441),vec3(.56,.37,.152),clamp(guide+centre,0.,1.));
    if(apron){
        base=vec3(.167,.178,.191)*(.93+.108*hash(floor(st+.5))+.107*glare);
        base*=1.-.32*strip*clamp(.09/aa,0.,1.);
        float stop=line(offset.y+length_*.309,.068,aa)*(1.-smoothstep(.16,.164,abs(offset.x/length_)));
        float approach=line(offset.x,.075,aa)*step(offset.y,-length_*.309);
        float perimeter_=line(abs(offset.x)-length_*.733,.064,aa);
        base=mix(base,vec3(.81,.493,.038),clamp(stop+approach,0.,.92));
        base=mix(base,vec3(.654,.167,.078),perimeter_*.89);
    }else{
        base=mix(base,stripe,clamp(paint+guide+centre,0.,.77));
    }
    float satin=exp(-dot(offset/vec2(length_*.74,length_*.69),offset/vec2(length_*.74,length_*.69)));
    vec2 from=offset/vec2(length_m*.14,length_m*.36);
    vec2 wing=pos/vec2(span_m*.351,length_m*.136);
    float shadow=exp(-dot(from,from))*.66+exp(-dot(wing,wing))*.39;
    base*=1.-clamp(shadow,.0,.846);
    ALBEDO=base*(apron?1.:(1.-smoothstep(length_*1.98,length_*4.5,r)))*(1.-lift);
    METALLIC=.168;
    ROUGHNESS=.68-.097*satin+.054*glare;
    SPECULAR=.173;
    // Bounce from the lamps of the hall. Concrete outdoors only has the sky.
    EMISSION=apron?vec3(0.):vec3(.005,.009,.016)+satin*vec3(.011,.013,.016)*(1.-shadow);
}
