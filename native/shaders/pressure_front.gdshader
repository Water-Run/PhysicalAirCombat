// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, blend_mix;

uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D texture_air : repeat_enable, filter_linear_mipmap;
uniform float clock;
uniform float strength;
uniform float moisture;
uniform float gradient;
varying vec3 local;
void vertex() {
    // Parametric sheet running aft parallel to the current air velocity.
    float az=UV.x*6.28318530718;
    float r=UV.y;
    local=vec3(cos(az)*r,sin(az)*r,r*gradient);
    VERTEX=local;
    NORMAL=normalize(vec3(cos(az)*gradient,sin(az)*gradient,-1.0));
}
void fragment() {
    float rho=length(local.xy);
    vec3 v=normalize(VIEW);
    float grazing=1.0-abs(dot(NORMAL,v));
    vec2 n=texture(texture_air,local.xy*1.4+vec2(local.z*.75-clock*.74,clock*.15)).rg-.5;
    float radial=smoothstep(.075,.17,rho)*(1.-smoothstep(.48,.98,rho+n.r*.15));
    float rim=pow(grazing,5.);
    float wave=radial*strength*(.17+.83*rim);
    vec2 offset=(NORMAL.xy+.33*n)*wave*.0052;
    vec3 behind=textureLod(scene,clamp(SCREEN_UV+offset,vec2(.001),vec2(.999)),0.).rgb;
    float water=radial*moisture*smoothstep(.08,.84,.45+n.r+.18*n.g+rim*.34);
    ALBEDO=mix(behind,vec3(.88,.927,.99),clamp(.054*wave+water*.84,0.,1.));
    ALPHA=clamp(1.5*wave+water*.7,0.,.88);
}
