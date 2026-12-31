// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float night;
uniform vec3 haze;
#include "res://shaders/air.gdshaderinc"
uniform float extinction;
uniform float convergence;
uniform float altitude;
uniform vec2 origin;
uniform vec2 scales;
uniform float reach;
uniform sampler2D ground:filter_linear,repeat_disable;
varying flat float shape;
varying flat float arterial;
varying float brightness;
varying float width_weight;
varying float range_m;
void vertex(){
    vec3 centre=MODEL_MATRIX[3].xyz;
    shape=UV2.y;
    arterial=INSTANCE_CUSTOM.w;
    brightness=INSTANCE_CUSTOM.z;
    width_weight=0.;
    float distance_m=length(centre-CAMERA_POSITION_WORLD);
    range_m=distance_m;
    float limit=shape>2.5?reach:1750.;
    if(distance_m>limit || (shape>2.5 && night<.004)){
        // Collapse off-range quadrilaterals before any elevation lookup.
        POSITION=vec4(2.,2.,.5,1.);
    }else{
        vec3 local=VERTEX;
        if(local.y>0.)local.y+=INSTANCE_CUSTOM.y-10.;
        vec3 at=(MODEL_MATRIX*vec4(local,1.)).xyz;
        float raise=centre.y+altitude-INSTANCE_CUSTOM.x;
        float landing=1.-smoothstep(.94,2.74,max(.0,raise));
        if(landing>.001){
            vec2 coord=origin+vec2(centre.x,-centre.z)/scales;
            float bed=textureLod(ground,(coord*900.+.5)/2701.,0.).r;
            at.y+=landing*(max(0.,bed)-INSTANCE_CUSTOM.x);
        }
        at.x+=at.x*at.z*convergence;
        at.y+=.066-dot(at.xz,at.xz)/12742000.;
        vec3 ray=at-CAMERA_POSITION_WORLD;
        float pixel=max(.001,2.*distance_m/(VIEWPORT_SIZE.y*abs(PROJECTION_MATRIX[1][1])));
        float diameter=2.*UV2.x;
        if(shape>2.5){
            float footprint=max(2.15*diameter,1.62*pixel);
            at+=(INV_VIEW_MATRIX[0].xyz*UV.x+INV_VIEW_MATRIX[1].xyz*UV.y)*footprint*.5;
            width_weight=min(1.,diameter*1.7/footprint);
        }else{
            vec3 axis=mat3(MODEL_MATRIX)*NORMAL;
            vec3 side=cross(ray,axis);
            float footprint=max(diameter,pixel);
            at+=side/max(length(side),.01)*UV.x*footprint*.5;
            width_weight=diameter/footprint;
        }
        POSITION=PROJECTION_MATRIX*VIEW_MATRIX*vec4(at,1.);
        width_weight*=1.-smoothstep(limit*.68,limit,distance_m);
    }
}
void fragment(){
    float trans=exp(-range_m*extinction);
    vec3 bulb=mix(vec3(1.,.538,.221),vec3(1.,.788,.482),arterial);
    if(shape>2.5){
        float r=dot(UV,UV);
        float flux=exp(-r*8.)+exp(-r*2.62)*.24;
        ALBEDO=bulb*4.72;
        ALPHA=clamp(width_weight*flux*brightness*night*trans,0.,1.);
    }else{
        vec3 paint=vec3(.28,.303,.321)*(.68+.32*(1.-UV.x*UV.x));
        vec3 color=mix(paint,shape>1.5?bulb:.065*bulb,night);
        ALBEDO=mix(airlight(haze,normalize(mat3(INV_VIEW_MATRIX)*VERTEX),extinction),color,trans);
        ALPHA=width_weight;
    }
}
