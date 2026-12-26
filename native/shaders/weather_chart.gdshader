// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
render_mode blend_disabled,unshaded;
uniform sampler2D climate:filter_linear_mipmap,repeat_enable;
uniform sampler3D volume:filter_linear,repeat_enable;
uniform vec2 weather_uv;
uniform float cloud_floor;
uniform float cloud_top;
uniform float cloud_cover;
uniform float humidity;
uniform float clock_s;
uniform float quality=0.;
uniform vec2 span;
uniform vec2 translation;
#include "res://shaders/cloud_field.gdshaderinc"
void fragment(){
    vec2 p=(UV-.5)*span+translation;
    float step_size=(cloud_top-cloud_floor)*.1;
    float sum=0.;
    float summit=0.;
    if(cloud_cover>.001){
        for(int i=0;i<10;i++){
            float h=cloud_floor+(float(i)+.5)*step_size;
            float d=density(vec3(p.x,h,p.y),false);
            sum+=d*step_size;
            if(d>.062)summit=(float(i)+.5)*.1;
        }
    }
    float opacity=1.-exp(-sum*.0063*humidity);
    COLOR=vec4(opacity,summit,clamp(1.-exp(-sum*.0015),0.,1.),1.);
}
