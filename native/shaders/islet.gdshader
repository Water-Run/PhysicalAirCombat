// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled,world_vertex_coords,diffuse_burley,specular_schlick_ggx;
uniform sampler2D grain : filter_linear_mipmap_anisotropic,repeat_enable;
uniform float origin_height;
uniform float convergence;
uniform vec2 phase;
uniform float night;
uniform vec3 haze;
#include "res://shaders/air.gdshaderinc"
#include "res://shaders/surface_light.gdshaderinc"
uniform float extinction;
varying vec2 shore;
varying float relief;

void vertex(){
    VERTEX.x+=VERTEX.x*VERTEX.z*convergence;
    relief=VERTEX.y+origin_height;
    shore=VERTEX.xz+phase;
    RECEIVE(VERTEX.xz,relief)
    VERTEX.y-=dot(VERTEX.xz,VERTEX.xz)/12742000.;
}

void fragment(){
    vec3 n=normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
    NORMAL=dot(n,VIEW)<0. ? -n : n;
    float up=clamp((INV_VIEW_MATRIX*vec4(NORMAL,0.)).y,0.,1.);
    vec3 rough=texture(grain,shore/64.).rgb;
    vec3 fine=texture(grain,shore/4.).rgb;
    float dry=smoothstep(.06,.88,relief+rough.g*.18);
    float sediment=smoothstep(.74,.99,up)*(1.-smoothstep(.8,2.8,relief));
    vec3 base=mix(vec3(.102,.097,.085),vec3(.29,.253,.19),sediment);
    base*=mix(.39,1.,dry)*(.63+rough.r*.46+fine.b*.28);
    float transmission=exp(-length(VERTEX)*extinction);
    ALBEDO=base*transmission;
    EMISSION=airlight(haze,normalize(mat3(INV_VIEW_MATRIX)*VERTEX),extinction)*(1.-transmission)*mix(1.,.32,night);
    ROUGHNESS=mix(.27,.87,dry);
    SPECULAR=mix(.58,.25,dry);
    SURFACE_LIGHT;
}
