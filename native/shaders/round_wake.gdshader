// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;
instance uniform float brightness : instance_index(0) = .65;
varying float trail;
void vertex(){
    // The capsule's negative Y end is just behind the projectile.
    trail=clamp(VERTEX.y+.5,0.,1.);
    VERTEX.xz*=.45+.42*trail;
}
void fragment(){
    float limb=clamp(dot(normalize(NORMAL),normalize(VIEW)),0.,1.);
    float glow=exp(-3.65*trail)*(1.-smoothstep(.68,.995,trail));
    ALBEDO=mix(vec3(2.5,.45,.055),vec3(6.2,3.45,.95),glow);
    ALPHA=brightness*glow*limb*limb;
}
