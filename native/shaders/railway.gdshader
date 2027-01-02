// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled,world_vertex_coords,diffuse_burley,specular_schlick_ggx;
uniform int feature;
uniform float reach;
uniform sampler2D terrain_grid:filter_linear,repeat_disable;
uniform vec2 patch;
uniform vec2 scales;
uniform float latitude_factor;
uniform float half_gauge=.7175;
uniform float inner_gauge=0.;
uniform float step_size;
uniform float altitude;
uniform float rim;
uniform vec2 phase;
uniform float night;
uniform vec3 haze;
#include "res://shaders/air.gdshaderinc"
#define STREET_LEVEL
#include "res://shaders/surface_light.gdshaderinc"
uniform float extinction;
varying float range_m;
varying float chain;
varying vec2 local;
varying float layer;
float ground(vec2 v){
    vec2 q=v*vec2(1.,-1.)/scales;
    q.x*=1.+latitude_factor*q.y;
    return max(0.,textureLod(terrain_grid,((patch+q)*900.+.5)/2701.,0.).r);
}
float bed(vec2 p,float stride){
    vec2 f=fract((p+phase)/stride);
    vec2 a=p-f*stride;
    float x=ground(a),y=ground(a+vec2(stride,0.));
    float z=ground(a+vec2(0.,stride)),w=ground(a+vec2(stride));
    return x+(y-x)*f.x+(z-x)*f.y+(x-y-z+w)*max(0.,f.x+f.y-1.);
}
void vertex(){
    local=UV;
    layer=UV2.x;
    if(feature<2 || feature==4){
        VERTEX.xz+=INSTANCE_CUSTOM.zw*UV.x*UV.y*scales/vec2(100120.,110790.);
    }
    VERTEX.x+=VERTEX.x*VERTEX.z*latitude_factor/scales.y;
    range_m=length(VERTEX-CAMERA_POSITION_WORLD);
    if(feature<2 || feature==4){
        vec2 p=VERTEX.xz;
        float m=max(abs(p.x),abs(p.y));
        float stride=step_size*exp2(max(0.,ceil(log2(max(.001,m/(step_size*rim))))));
        float t=smoothstep(.735,1.,m/(stride*rim));
        float surface_y=bed(p,stride);
        if(t>0.)surface_y=mix(surface_y,bed(p,stride*2.),t);
        float rise=mix(INSTANCE_CUSTOM.x,abs(INSTANCE_CUSTOM.y),UV.y);
        float grade=surface_y-altitude+UV2.y+rise;
        VERTEX.y=mix(grade,VERTEX.y,smoothstep(.8,3.4,rise));
        VERTEX.y+=min(1.4,range_m*.000095);
        chain=UV.y*max(1.,round(length(MODEL_MATRIX[2].xz)/.62));
        if(layer>3.5 && (INSTANCE_CUSTOM.y>=0. || range_m>2400.))layer=-1.;
    }
    RECEIVE(VERTEX.xz,VERTEX.y+air_origin.z)
    VERTEX.y-=dot(VERTEX.xz,VERTEX.xz)/12742000.;
}
void fragment(){
    float horizon=feature==3?7400.:reach;
    if(range_m>horizon || (feature<2 && layer<-.5))discard;
    vec3 albedo=vec3(.193,.177,.151);
    float rough=.87;
    if(feature==3){
        albedo=vec3(.185,.166,.146);
    }else if(feature==2){
        albedo=vec3(.36,.342,.309)*(.84+.16*smoothstep(0.,.15,local.y));
    }else if(feature==4){
        albedo=mix(vec3(.419,.416,.392),vec3(.91,.591,.105),smoothstep(.79,.84,abs(local.x)));
    }else if(layer>3.5){
        albedo=vec3(.115,.101,.088);
        METALLIC=.64;
    }else if(layer<.5){
        float alias=clamp(.5*fwidth(chain),.005,.5);
        float sleeper=1.-smoothstep(.179-alias,.179+alias,abs(fract(chain)-.5));
        sleeper*=1.-smoothstep(1.237,1.298,abs(local.x));
        float chip=fract(sin(dot(floor(vec2(local.x,chain*.62)*28.),vec2(3.224,17.441)))*8748.);
        albedo*=1.+(chip-.5)*.49*(1.-smoothstep(48.,173.,range_m));
        albedo=mix(albedo,vec3(.341,.324,.296),sleeper);
        float width=max(.017,fwidth(local.x));
        float separation=abs(abs(local.x)-half_gauge);
        if(inner_gauge>0.)separation=min(separation,abs(local.x-inner_gauge+half_gauge));
        float rails=1.-smoothstep(.024,.065+width,separation);
        albedo=mix(albedo,vec3(.038,.034,.029),rails*smoothstep(.02,.45,width)*.78);
    }else if(layer<1.5){
        albedo=mix(vec3(.091,.071,.058),vec3(.35,.367,.38),clamp(NORMAL.y,0.,1.));
        METALLIC=.72;rough=.384;
    }else if(feature==1)albedo=vec3(.297,.283,.261);
    // Distant ballast and the bridges receive the same atmosphere
    // as roads. Fog is added after lighting, including at night.
    float height=max(0.,altitude+.45*(INV_VIEW_MATRIX*vec4(VERTEX,1.)).y);
    float trans=exp(-range_m*extinction*exp(-height*.000155));
    vec3 ray=normalize(mat3(INV_VIEW_MATRIX)*VERTEX);
    vec3 air=airlight(haze,ray,extinction);
    float spill=feature==4?.163:(feature==1?.026:.008);
    ALBEDO=albedo*trans;
    EMISSION=air*(1.-trans)+night*trans*spill*vec3(1.,.766,.569);
    ROUGHNESS=rough;
    SURFACE_LIGHT;
}
