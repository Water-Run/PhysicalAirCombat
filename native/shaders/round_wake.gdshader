// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;
instance uniform float brightness : instance_index(0) = .65;
varying float trail;
varying flat float tail_view;
void vertex(){
    // The capsule's negative Y end is just behind the projectile.
    trail=clamp(VERTEX.y+.5,0.,1.);
    tail_view=dot(normalize(-MODELVIEW_MATRIX[3].xyz),normalize(MODELVIEW_MATRIX[1].xyz));
    VERTEX.xz*=.95-.76*trail;
}
void fragment(){
    float limb=clamp(dot(normalize(NORMAL),normalize(VIEW)),0.,1.);
    float glow=exp(-2.9*trail)*(1.-smoothstep(.68,.995,trail));
    float aft=smoothstep(-.86,.91,tail_view);
    ALBEDO=mix(vec3(3.6,.27,.022),vec3(9.2,4.56,1.26),glow);
    ALPHA=brightness*(.21+.79*aft)*glow*limb;
}
