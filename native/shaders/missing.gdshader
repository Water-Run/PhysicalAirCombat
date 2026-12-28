// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
render_mode unshaded;
void fragment() {
    vec2 u=vec2(TEXTURE_PIXEL_SIZE.x*1.38,0.);
    vec2 v=vec2(0.,TEXTURE_PIXEL_SIZE.y*1.38);
    float a=texture(TEXTURE,UV+u).a-texture(TEXTURE,UV-u).a;
    float b=texture(TEXTURE,UV+v).a-texture(TEXTURE,UV-v).a;
    float outline=smoothstep(.11,.69,length(vec2(a,b)));
    // One diagonal phase can disappear for a parallel trailing edge.
    // Use the dominant screen tangent so each long edge gets full dashes.
    float segment=fract((abs(a)>abs(b)?FRAGCOORD.y:FRAGCOORD.x)/10.8);
    COLOR=vec4(.732,.775,.841,outline*(1.-smoothstep(.51,.63,segment))*.89);
}
