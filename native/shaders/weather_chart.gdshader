// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
render_mode blend_disabled,unshaded;
uniform sampler2D climate:filter_linear,repeat_enable;
uniform sampler3D volume:filter_linear,repeat_enable;
uniform vec2 weather_uv;
uniform float cloud_floor;
uniform float cloud_top;
uniform float cloud_cover;
uniform float humidity;
uniform float clock_s;
uniform float quality=0.;
uniform bool wet=false;
uniform vec2 span;
uniform vec2 translation;
#include "res://shaders/cloud_field.gdshaderinc"
void fragment(){
    vec2 p=(UV-.5)*span+translation;
    float step_size=(cloud_top-cloud_floor)/24.;
    float sum=0.;
    float summit=0.;
    if(cloud_cover>.001){
        for(int i=0;i<24;i++){
            float h=cloud_floor+(float(i)+.5)*step_size;
            float d=density(vec3(p.x,h,p.y),false,0.);
            sum+=d*step_size;
            if(d>.062)summit=h/15000.;
        }
    }
    vec4 column=textureLod(climate,weather_uv+p/WX_WIDTH,0.);
    float cover=clamp(column.b*coverage_scale,0.,1.);
    float growth=.87+.13*sin(clock_s*.0033+column.a*6.2+column.b*4.7);
    float lift=column.a*growth;
    float local_top=column.r*5100.+max(80.,column.g*15300.-column.r*5100.)*(.8+.2*growth);
    float precip=wet?cover*(1.7+39.*lift*lift):0.;
    // At regional scale integrate unresolved structure as projected
    // fractional cover, keeping texture detail when zoomed in.
    float regional=smoothstep(46000.,184000.,span.y);
    float resolved=(1.-exp(-sum*.00168*humidity))*(.48+.52*cover);
    float mean_layer=smoothstep(.13,.94,cover);
    float opacity=mix(resolved,mean_layer,.73*regional);
    COLOR=vec4(opacity,max(summit,local_top/15000.),precip/42.,1.);
}
