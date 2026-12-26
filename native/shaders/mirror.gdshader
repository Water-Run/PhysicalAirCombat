// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled;
uniform sampler2D reflection : source_color, filter_linear, repeat_disable;
uniform bool enabled=false;
void fragment(){
    vec2 p=abs(UV-.5)*2.;
    float r=length(max(vec2(0.),p-vec2(.892,.766))*vec2(1.,.448));
    if(r>.101)discard;
    vec3 sample_color=texture(reflection,vec2(1.-UV.x,UV.y)).rgb;
    float glazing=1.-smoothstep(.048,.078,r);
    ALBEDO=mix(vec3(.015,.018,.022),sample_color*vec3(.864,.912,.888),glazing*float(enabled));
}
