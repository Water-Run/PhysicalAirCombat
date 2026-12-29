// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_back,depth_draw_never;

uniform float exposure_weight=0.;
varying float span_cut;

void vertex(){
    // Per-instance local cut coordinates come from the same solved
    // segment limits as the primary blade and the collision mesh.
    span_cut=INSTANCE_CUSTOM.x>0. ? VERTEX.x-INSTANCE_CUSTOM.x : -1.;
}

void fragment(){
    if(span_cut>0.)discard;
    ALBEDO=pow(max(COLOR.rgb,vec3(0.)),vec3(2.2));
    ROUGHNESS=.48;
    METALLIC=.21;
    ALPHA=exposure_weight;
}
