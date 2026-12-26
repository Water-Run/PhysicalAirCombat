// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx, diffuse_burley;

uniform sampler2D screen_tex : source_color, filter_linear, hint_default_black, repeat_disable;
uniform vec4 screen_rect=vec4(0.,0.,1.,1.);
uniform float light=1.0;
uniform bool crt=false;
void fragment() {
    vec3 col=texture(screen_tex,screen_rect.xy+UV*screen_rect.zw).rgb;
    float gamma=1.0;
    if(crt && UV.y>.5) {
        vec2 p=fract(UV*2.)*2.-1.;
        float f=1.-smoothstep(.43,1.66,dot(p,p))*.26;
        gamma=f*(1.0+.036*sin(UV.y*2668.)*(1.-smoothstep(.0001,.002,fwidth(UV.y))));
    }
    ALBEDO=(crt && UV.y>.5) ? vec3(.0032,.008,.008) : col*.57;
    ROUGHNESS=.36;
    METALLIC=.09;
    SPECULAR=.22;
    EMISSION=col*light*gamma;
}
