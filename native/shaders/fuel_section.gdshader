// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
uniform vec4 limit_plane;
uniform bool exposed;
varying vec3 local;
void vertex(){
    local=VERTEX;
}
void fragment(){
    float h=dot(limit_plane,vec4(local,1.0));
    if(h>0.)discard;
    float edge=length(limit_plane.xyz)>.5?1.-smoothstep(.001,.0025+fwidth(h),-h):0.;
    vec3 fill=exposed?vec3(.028,.57,.56):vec3(.009,.32,.406);
    ALBEDO=mix(fill,vec3(.43,1.,.895),edge);
    ALPHA=mix(exposed?.77:.44,1.,edge);
}
