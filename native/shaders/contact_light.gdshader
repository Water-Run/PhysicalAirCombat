// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;
varying float longitudinal;
void vertex(){
    longitudinal=VERTEX.z;
}
void fragment(){
    float tip=1.-smoothstep(.07,.53,abs(longitudinal));
    float limb=max(0.,dot(normalize(NORMAL),normalize(VIEW)));
    ALBEDO=COLOR.rgb*(1.+2.8*COLOR.a);
    ALPHA=COLOR.a*(.22+.78*tip)*limb*limb;
}
