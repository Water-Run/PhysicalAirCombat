// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled,diffuse_burley,specular_schlick_ggx;
// Cloth of a wind direction indicator, and its fixed parts. The solver gives
// the axis of the cloth and how far each section stands open.
uniform bool cloth=false;
uniform vec4 spine[17];         // downwind, up, slope below the horizontal, opening
uniform float radius[17];
uniform float night=0.;
uniform vec3 haze=vec3(.54,.68,.75);
#include "res://shaders/air.gdshaderinc"
uniform float extinction=.000025;
varying float drape;
varying float lamp;
void vertex(){
    drape=0.;
    if(cloth){
        int i=int(round(UV.x*16.));
        vec4 s=spine[i];
        float r=radius[i],open=s.w,turn=UV.y*TAU;
        // Empty cloth keeps its girth: the section closes to a flat fold.
        float deep=r*mix(.10,1.,open),wide=sqrt(max(0.,2.*r*r-deep*deep));
        vec2 down=vec2(cos(s.z),-sin(s.z)),up=vec2(sin(s.z),cos(s.z));
        float a=sin(turn)*deep,b=cos(turn)*wide;
        VERTEX=vec3(s.x+up.x*a,s.y+up.y*a,b);
        vec2 out_=up*(sin(turn)/deep);
        NORMAL=normalize(vec3(out_+down*.062/r,cos(turn)/wide).xyz);
        TANGENT=normalize(vec3(down,0.));
        BINORMAL=normalize(cross(NORMAL,TANGENT));
        drape=(1.-open)*smoothstep(.3,.5,UV.x);
    }
    // The lamps stand on arms above the mouth. Their light falls off with
    // the distance from there, down the mast and over the band.
    vec3 from=VERTEX-(cloth?vec3(0.,1.3,0.):vec3(0.,6.6,0.));
    lamp=1.7/(1.7+dot(from,from)*.25);
    vec3 world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
    float lift=cloth?0.:(1.-COLOR.a)*min(.6,length(world.xz)*.0004);
    VERTEX+=(inverse(MODEL_MATRIX)*vec4(0.,lift-dot(world.xz,world.xz)/12742000.,0.,0.)).xyz;
}
void fragment(){
    vec3 c=COLOR.rgb;
    if(cloth){
        // Seams between the panels, and the folds of empty cloth.
        float seam=smoothstep(.47,.5,abs(fract(UV.x*6.)-.5))*(1.-smoothstep(.0,.02,fwidth(UV.x)));
        c*=1.-.25*seam-.22*drape*(.5+.5*sin(UV.y*TAU*9.+UV.x*5.));
        BACKLIGHT=c*.45;
    }
    float trans=exp(-length(VERTEX)*extinction);
    ALBEDO=c*trans;
    ROUGHNESS=cloth?.83:.6;
    SPECULAR=.3;
    EMISSION=c*night*lamp*.62*trans+airlight(haze,normalize(mat3(INV_VIEW_MATRIX)*VERTEX),extinction)*(1.-trans);
}
