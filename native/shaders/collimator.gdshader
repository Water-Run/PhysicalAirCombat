// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
// The virtual image is additive radiance, clipped in depth by the actual
// bracket and panel. There is no screen-space overlay or camera-locked quad.
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, fog_disabled, shadows_disabled;
uniform sampler2D symbols : filter_linear,repeat_disable,hint_default_black;
uniform mat4 body_from_glass;
uniform vec2 tangent_half=vec2(.2,.15);
uniform vec2 eye_box=vec2(.108,.073);
uniform float axis_y=-.028;
uniform vec3 phosphor=vec3(.077,1.,.21);
uniform float intensity=1.5;
uniform vec2 texel=vec2(.00065104,.000868055);
varying vec3 to_combiner;
varying flat vec3 eye;
void vertex() {
    vec3 observer=(inverse(MODELVIEW_MATRIX)*vec4(0.,0.,0.,1.)).xyz;
    eye=(body_from_glass*vec4(observer,1.)).xyz;
    to_combiner=mat3(body_from_glass)*(VERTEX-observer);
}
void fragment(){
    if(to_combiner.z>=-.0001)discard;
    // A collimator makes the exit angle, not the point on the glass, the
    // independent variable. Translating the eye changes the visible aperture.
    vec2 tangent=to_combiner.xy/(-to_combiner.z);
    vec2 st=(tangent-vec2(0.,axis_y))*vec2(.5,-.5)/tangent_half+.5;
    if(any(lessThanEqual(st,vec2(0.))) || any(greaterThanEqual(st,vec2(1.))))discard;
    vec2 e=(eye.xy+tangent*eye.z)/eye_box;
    float throughput=(1.-smoothstep(.79,1.33,length(e)))*
          (1.-smoothstep(.144,.278,abs(eye.z)));
    float vignette=1.-smoothstep(.88,1.14,max(abs(st.x-.5),abs(st.y-.5))*2.);
    // Integrate the angular footprint of one display pixel. The projected
    // texel density varies with eye translation and the glass inclination.
    vec2 du=dFdx(st)*.292;
    vec2 dv=dFdy(st)*.292;
    float ray=texture(symbols,st).a*.276;
    ray+=.181*(texture(symbols,st+du+dv).a+texture(symbols,st-du+dv).a+
              texture(symbols,st+du-dv).a+texture(symbols,st-du-dv).a);
    float bloom=texture(symbols,st+texel*3.).a+texture(symbols,st-texel*3.).a;
    ALBEDO=phosphor*(ray+.054*bloom)*intensity*throughput*vignette;
    ALPHA=1.;
}
