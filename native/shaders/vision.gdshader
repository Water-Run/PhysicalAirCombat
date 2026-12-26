// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
uniform float black;
uniform float red;
void fragment(){
    float edge=length((UV-.5)*vec2(1.68,1.31));
    float occlusion=smoothstep(.0,1.,black*1.36+(edge-.5)*.86*sqrt(black));
    float crimson=smoothstep(.0,.98,red*(.61+edge*1.21));
    COLOR=vec4(.36*crimson,.0,.0,max(crimson*.9,occlusion));
}
