// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
render_mode unshaded;
uniform vec4 parts[25];
void fragment(){
    ivec2 dims=textureSize(TEXTURE,0);
    ivec2 at=clamp(ivec2(UV*vec2(dims)),ivec2(0),dims-1);
    vec2 id=texelFetch(TEXTURE,at,0).rg;
    int slot=clamp(int(round(id.x*255.)),0,24);
    vec4 ink=parts[slot];
    COLOR=vec4(ink.rgb*(.38+.62*id.y),ink.a);
}
