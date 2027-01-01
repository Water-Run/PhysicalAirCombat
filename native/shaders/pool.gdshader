// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_front, depth_test_disabled, depth_draw_never, blend_mix, shadows_disabled, unshaded, fog_disabled;
uniform sampler3D eddies:filter_linear,repeat_enable;
uniform sampler2D depth_tex:hint_depth_texture,filter_nearest,repeat_disable;
instance uniform vec4 fire; // age, metres, burning fraction, phase
instance uniform vec2 tilt;
uniform int resolution=25;
varying vec3 view_p;
varying vec3 at;
void vertex(){
    view_p=(MODELVIEW_MATRIX*vec4(VERTEX,1.)).xyz;
    at=MODELVIEW_MATRIX[3].xyz;
}
void fragment(){
    vec3 ray=normalize(view_p);
    vec3 d=mat3(INV_VIEW_MATRIX)*ray;
    vec3 eye=-(mat3(INV_VIEW_MATRIX)*at)/fire.y;
    // Invert the wind shear applied to the bounding mesh. Keep the
    // world ray parameter so depth clipping still matches the runway.
    eye.xz-=tilt*eye.y;
    d.xz-=tilt*d.y;
    vec3 inv_d=1./(d+vec3(.000001));
    vec3 lo=(vec3(-1.25,-.5,-1.25)-eye)*inv_d;
    vec3 hi=(vec3(2.,4.,1.25)-eye)*inv_d;
    vec3 first=min(lo,hi),last=max(lo,hi);
    float start=max(0.,max(first.x,max(first.y,first.z)));
    float stop=min(last.x,min(last.y,last.z));
    float depth=textureLod(depth_tex,SCREEN_UV,0.).r;
    vec4 clip=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
    stop=min(stop,length(clip.xyz/max(.0000001,clip.w))/fire.y);
    if(stop<=start)discard;
    float t=fire.x;
    float power=fire.z;
    float stride=(stop-start)/float(resolution);
    vec3 hash=fract(FRAGCOORD.xyx*vec3(.1031,.1030,.0973));
    hash+=dot(hash,hash.yzx+33.33);
    vec3 p=eye+d*(start+stride*fract((hash.x+hash.y)*hash.z));
    vec3 luminance=vec3(0.);
    float through=1.;
    for(int i=0;i<resolution;i++){
        float h=max(0.,p.y);
        vec3 q=vec3(p.x,h,p.z);
        float radius=length(q.xz);
        if(radius<1.19){
            float mix_=smoothstep(.12,1.36,h);
            vec3 coord=q*mix(vec3(.634,.238,.634),vec3(.223,.207,.223),mix_);
            coord.y-=t*.284;
            vec4 n=textureLod(eddies,coord+fire.w,0.);
            vec4 f=textureLod(eddies,2.97*coord+.218*n.rgb+vec3(.092*t,.187*t,0.),0.);
            float turbulent=1.28*(n.r-.53)+.61*(n.g-.46)+.474*(f.r-.54)+.327*(f.g-.47);
            float foot=mix(.548,.381,mix_)+h*.094;
            float weight=smoothstep(-.12,.349,foot-radius+turbulent);
            weight*=1.-smoothstep(.714,1.2,radius);
            weight*=smoothstep(-.349,.022,p.y)*(1.-smoothstep(1.81,4.,h));
            float heat=(1.29-h*1.42-radius*.889+turbulent*1.92)*power;
            heat*=mix(.25,1.,smoothstep(.04,.86,weight));
            vec3 gas=vec3(.022,.02,.018)+vec3(.102,.101,.091)*smoothstep(.2,.842,.374+q.x*.42+n.b*.44-weight*.23);
            vec3 temp=mix(vec3(.91,.083,.001),vec3(6.23,1.541,.026),smoothstep(.281,1.,heat));
            temp=mix(temp,vec3(7.24,3.12,.64),smoothstep(1.13,1.98,heat));
            gas+=temp*smoothstep(.064,.724,heat);
            float tau=exp(-weight*power*stride*(6.7-3.48*mix_));
            luminance+=gas*(1.-tau)*through;
            through*=tau;
            if(through<.014)break;
        }
        p+=d*stride;
    }
    ALPHA=1.-through;
    ALBEDO=luminance/max(.0001,1.-through);
}
