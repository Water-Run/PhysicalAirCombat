// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform mat4 reference;
uniform sampler2D skeleton : filter_nearest, repeat_disable;
uniform int member=-1;
uniform bool detached_piece=false;
varying vec3 location;
varying vec2 grid;
uniform vec3 spar;
uniform vec4 ribs[10];
uniform int rib_count=0;
#include "res://shaders/airframe.gdshaderinc"
#include "res://shaders/wing_sheet.gdshaderinc"
void vertex(){
    location=(reference*vec4(VERTEX,1.)).xyz;
    grid=vec2(0.);
    if(rib_count>1){
        float x=clamp(abs(location.x),spar.x,spar.z);
        bool inner=x<spar.y;
        float spacing=(inner?spar.y-spar.x:spar.z-spar.y)*.2;
        int r=1;
        for(int j=1;j<9;j++){
            if(j>=rib_count-1 || x<=ribs[j].x)break;
            r=j+1;
        }
        vec4 a=ribs[r-1],b=ribs[r];
        vec3 rib=mix(a.yzw,b.yzw,(x-a.x)/max(.0001,b.x-a.x));
        grid=vec2((inner?0.:5.)+(x-(inner?spar.x:spar.y))/spacing,
            clamp((location.z-rib.x)/max(.005,rib.y-rib.x),-.28,1.28));
    }
}
void fragment(){
    float damage=0.;
    int count=clamp(int(texelFetch(skeleton,ivec2(27,member),0).w),0,14);
    bool missing=false;
    if(rib_count>1 && abs(location.x)>=spar.x && grid.y>=-.002 && grid.y<=1.002){
        missing=sheet_contour(grid,location.x<0.?0:1,location).x>=.5;
    }
    if(!missing){
        float backing=0.;
        if(tail_count>1)missing=removed_surface(location,member,true,0,damage);
        if(!missing && count>0 && (tail_count>1 || has_wing_sheet(member))){
            if(!FRONT_FACING || !sheet_peeled(location,member,count,damage,backing))discard;
        }else if(!missing && !removed_surface(location,member,rib_count==0,count,damage))discard;
    }
    ALBEDO=vec3(1.);
}
