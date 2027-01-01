// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, depth_draw_never, blend_mix, unshaded, shadows_disabled;
uniform float daylight=1.;
varying flat vec4 burst;
varying float crest;
void vertex(){
    burst=INSTANCE_CUSTOM; // normalized age, wet, obliquity, seed
    vec2 p=UV*2.-1.;
    float r=length(p);
    float a=atan(p.y,p.x);
    float t=burst.x;
    float front=.105+.82*sqrt(t);
    float ridge=(r-front)*18.;
    crest=exp(-ridge*ridge);
    if(burst.y>.5){
        float jet=sin(11.*a+burst.w)+.55*sin(19.*a-burst.w);
        float skirt=exp(-pow(abs((r-.17-.48*t)*9.),2.));
        float crown=skirt*max(0.,1.+jet*.42+burst.z*p.x)*(1.-smoothstep(.055,.37,t));
        VERTEX.y+=.042*crest*(1.-t)+crown*(.06+.31*sin(min(3.14,t*10.)));
    }
}
void fragment(){
    vec2 p=UV*2.-1.;
    float t=burst.x;
    float grain=fract(sin(dot(floor(p*88.),vec2(12.43,64.73))+burst.w)*4187.);
    float a=atan(p.y,p.x);
    float r=length(p)+.015*sin(11.*a+burst.w)+.012*sin(17.*a+5.*t);
    float fade=1.-smoothstep(.46,1.,t);
    vec3 pigment;
    float coverage;
    if(burst.y>.5){
        float foam=exp(-r*r*16.)*(1.-smoothstep(.09,.78,t));
        float ripples=.5+.5*cos(49.*r-33.*sqrt(t));
        float wake=ripples*ripples*(1.-smoothstep(.0,.88,r))*smoothstep(.06,.33,t);
        pigment=mix(vec3(.18,.31,.39),vec3(.81,.91,.98),clamp(.47*crest+.43*foam+grain*.49,0.,1.));
        coverage=(.74*crest+.58*foam+.39*wake)*(.36+.87*grain);
    }else{
        // A darker indentation surrounded by fresh chips. No projection
        // off the contact plane and no depth writes across the airframe.
        float radius=r+.043*(grain-.5)+.048*sin(a*9.+burst.w);
        float core=1.-smoothstep(.081,.19,radius);
        float rim=1.-smoothstep(.01,.15,abs(radius-.21));
        pigment=mix(COLOR.rgb*(.54+.56*grain),vec3(.024,.021,.018),core);
        coverage=.91*core+rim*(.29+.48*grain);
    }
    ALBEDO=pigment*mix(.05,1.,daylight);
    ALPHA=min(.96,coverage*fade)*(1.-smoothstep(.86,1.,r));
}
