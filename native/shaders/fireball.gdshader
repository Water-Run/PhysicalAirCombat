// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_front, depth_test_disabled, depth_draw_never, blend_mix, shadows_disabled, unshaded, fog_disabled;
uniform sampler3D eddies:filter_linear,repeat_enable;
uniform sampler2D depth_tex:hint_depth_texture,filter_nearest,repeat_disable;
instance uniform vec4 plume; // time s, radius m, fuel fraction or water (<0), seed
uniform int samples=36;
instance uniform vec4 strand=vec4(0.,0.,0.,1.); // release chord with axial scale
instance uniform vec4 jet=vec4(0.); // advection vector and flight time

varying vec3 v;
varying vec3 origin;
void vertex(){
    v=(MODELVIEW_MATRIX*vec4(VERTEX,1.)).xyz;
    origin=MODELVIEW_MATRIX[3].xyz;
}
vec3 density(vec3 p,float t,float hot,float wet,float seed){
    float distance_=length(p);
    float r=length(p.xz);
    float roll=atan(p.y+.03,r-.39)+t*.94;
    vec3 eddy=vec3(p.x*cos(roll),sin(roll)*.43,p.z*cos(roll));
    vec3 coord=p*.434+eddy*.172+vec3(seed,-t*.108,0.);
    vec4 n=textureLod(eddies,coord,0.);
    vec4 mid=textureLod(eddies,coord*2.84+n.gbr*.163+vec3(-.016*t,0.,.03*t),0.);
    vec4 fine=textureLod(eddies,coord*7.94+mid.rgb*.31+vec3(0.,-.076*t,0.),0.);
    vec3 q=p+(n.rbg-vec3(.54,.48,.48))*.426+(mid.rgb-.49)*.175;
    float a=length((q-vec3(.10,.112,-.161))*vec3(.943,1.08,.86))-.452;
    float b=length((q-vec3(-.26,.299,.187))*vec3(1.04,.857,1.016))-.318;
    float c=length((q-vec3(-.16,-.192,.132))*vec3(.787,1.21,.866))-.427;
    float base=length(vec2(length(q.xz)-.472,(q.y+.267)*1.54))-.171;
    float shell=min(min(a,b),min(c,base));
    float noise=dot(n.rgb-vec3(.54,.48,.48),vec3(.47,.644,.32))+
                dot(mid.rgb-vec3(.54,.48,.48),vec3(.263,.29,.186))+(fine.r-.54)*.124;
    float cloud=noise-shell;
    float gas=smoothstep(-.084,.217,cloud)*(1.-smoothstep(.806,.987,distance_));
    float temperature=.721-.78*distance_-.324*q.y+1.77*(mid.r-.54)+1.232*(n.g-.48)
                     +.71*(fine.r-.54)+.67*noise;
    float burn=hot*max(0.,temperature);
    float light=clamp(.182+.61*q.y-.21*q.x-.27*cloud+(mid.r-.51)*.53,.0,.93);
    return vec3(gas,burn,light);
}
void fragment(){
    vec3 eye=-(mat3(INV_VIEW_MATRIX)*origin)/plume.y;
    vec3 ray=normalize(v);
    vec3 d=mat3(INV_VIEW_MATRIX)*ray;
    // Ray intersection is evaluated in the ellipsoid frame; keep the
    // conversion when clipping against the existing opaque depth buffer.
    float stretch=max(1.,strand.w);
    vec3 adjust=strand.xyz*(1./stretch-1.);
    eye+=adjust*dot(eye,strand.xyz);
    d+=adjust*dot(d,strand.xyz);
    float metric=length(d);
    d/=max(.001,metric);
    float b=dot(eye,d);
    float discr=b*b-dot(eye,eye)+1.;
    if(discr<=0.)discard;
    float start=max(0.,-b-sqrt(discr));
    float finish=-b+sqrt(discr);
    float depth=textureLod(depth_tex,SCREEN_UV,0.).r;
    vec4 clip=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
    float solid=length(clip.xyz/max(clip.w,1.e-7))/plume.y;
    finish=min(finish,solid*metric);
    if(finish<=start)discard;
    bool flowing=jet.w>0.;
    // Turbulence advances in simulation seconds, with faster eddies in
    // the moving slipstream. No wall-clock animation during a pause.
    float t=flowing?jet.w*3.65:plume.x;
    float wet=plume.z<0.?1.:0.;
    float fuel=max(0.,plume.z);
    float thermal=(1.-smoothstep(.281,1.1+fuel*1.41,t))*smoothstep(.001,.18,fuel);
    float fade=1.-smoothstep(4.3,7.7+fuel*6.8,t);
    if(flowing){
        thermal=smoothstep(.0,.38,fuel)*(.82+.66*fuel);
        fade=1.;
    }
    float step_m=(finish-start)/float(samples);
    float jitter=fract(52.982*fract(dot(FRAGCOORD.xy,vec2(.06711056,.00583715))));
    vec3 p=eye+d*(start+step_m*jitter);
    vec3 illumination=vec3(0.);
    float trans=1.;
    for(int i=0;i<samples;i++){
        vec3 at=p;
        if(flowing){
            float along=dot(p,jet.xyz);
            at+=.23*(p-jet.xyz*along)*length(jet.xyz);
            at.y-=.12*along;
            at+=jet.xyz*(.074*sin(t*3.7+plume.w+along*4.));
        }
        if(stretch>1.01){
            float along=dot(at,strand.xyz);
            float shear=sin(7.2*along+t*1.19+plume.w)*.061;
            at+=vec3(.72,1.,-.33)*shear;
        }
        vec3 sample_=density(at,t,thermal,wet,plume.w);
        float gas=sample_.x;
        if(gas>.006){
            // Entrainment changes volume without adding hot mass.
            float k=step_m*gas*fade*(5.2+fuel*4.5)/(metric*pow(stretch,.79));
            float tau=exp(-k);
            float heat=sample_.y;
            vec3 soot=mix(vec3(.157,.124,.089),vec3(.011,.009,.008),fuel);
            soot+=vec3(.268,.257,.244)*sample_.z*sample_.z;
            soot=mix(soot,vec3(.41,.53,.58)*(.73+gas*.55),wet);
            vec3 blackbody=mix(vec3(.62,.052,.001),vec3(4.12,.551,.012),smoothstep(.18,.91,heat));
            blackbody=mix(blackbody,vec3(11.2,5.18,.83),smoothstep(.85,1.73,heat));
            vec3 colour=soot+blackbody*smoothstep(.084,.653,heat);
            colour+=vec3(1.63,.53,.12)*thermal*exp(-t*16.5)*gas;
            illumination+=colour*trans*(1.-tau);
            trans*=tau;
            if(trans<.018)break;
        }
        p+=d*step_m;
    }
    ALPHA=1.-trans;
    ALBEDO=illumination/max(.001,1.-trans);
}
