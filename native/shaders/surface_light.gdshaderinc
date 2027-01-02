// SPDX-License-Identifier: GPL-3.0-or-later
// The engine's own light on a rough surface, Burley and GGX, but with the sun of
// the point itself. vertex() or fragment() has to call RECEIVE, and the last line
// of fragment() is SURFACE_LIGHT.
#include "res://shaders/received_light.gdshaderinc"
varying float specular_here;
#ifdef WOOD_FLOOR
varying float wood_floor; // part of the shade of the crowns that the surface has in its own tone
#endif
#ifdef STREET_LEVEL
#include "res://shaders/town_shade.gdshaderinc"
varying float street_sun; // direct light that distant buildings leave on the ground
#define SURFACE_LIGHT RECEIVE_SKY;RECEIVE_REFLECTION;specular_here=SPECULAR;street_sun=town_sun((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xz,-VERTEX.z)
#else
#define SURFACE_LIGHT RECEIVE_SKY;RECEIVE_REFLECTION;specular_here=SPECULAR
#endif

float fresnel_rise(float u){float m=1.-u;return m*m*m*m*m;}

void light(){
    float lit=clamp(dot(NORMAL,LIGHT),0.,1.);
    if(lit>0.){
        float open=ATTENUATION;
#ifdef WOOD_FLOOR
        if(LIGHT_IS_DIRECTIONAL)open=mix(open,1.,wood_floor);
#endif
#ifdef STREET_LEVEL
        if(LIGHT_IS_DIRECTIONAL)open*=street_sun;
#endif
        vec3 lamp=LIGHT_COLOR*open*(LIGHT_IS_DIRECTIONAL?sun_here:vec3(1.));
        float facing=max(dot(NORMAL,VIEW),1e-4);
        vec3 half_way=normalize(VIEW+LIGHT);
        float bend=clamp(dot(LIGHT,half_way),0.,1.);
        float rise=2.*bend*bend*ROUGHNESS-.5;
        DIFFUSE_LIGHT+=lamp*lit/PI*(1.+rise*fresnel_rise(facing))*(1.+rise*fresnel_rise(lit));
        float a=max(.0064,ROUGHNESS*ROUGHNESS);
        float near=clamp(dot(NORMAL,half_way),0.,1.);
        float k=a/(1.-near*near+near*near*a*a);
        float shape=k*k/PI*.5/mix(2.*lit*facing,lit+facing,a);
        vec3 front=mix(vec3(.16*specular_here*specular_here),ALBEDO,METALLIC);
        float edge=clamp(dot(front,vec3(16.5)),METALLIC,1.);
        SPECULAR_LIGHT+=lamp*lit*shape*(front+(edge-front)*fresnel_rise(bend))*SPECULAR_AMOUNT;
    }
}
