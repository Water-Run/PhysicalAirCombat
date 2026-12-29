// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx, diffuse_burley;

// Fitted head-level optics. The image plane is expressed in design-eye
// angles. Its real, rounded bevel clips a parallel bundle as the eye moves.
uniform sampler2D screen_tex : source_color, filter_linear, hint_default_black, repeat_disable;
uniform vec4 screen_rect;
uniform vec2 aperture_m;
uniform vec3 reference_eye;
uniform float light=1.;
varying vec3 ray;
varying flat vec3 observer;

void vertex() {
    observer=(inverse(MODELVIEW_MATRIX)*vec4(0.,0.,0.,1.)).xyz;
    ray=VERTEX-observer;
}

void fragment(){
    // Intersect a parallel ray from the reference eye with z=0 of the
    // local optical plate. At the design eye this reproduces the authored UV.
    vec2 image=reference_eye.xy+ray.xy*(reference_eye.z/max(.0001,-ray.z));
    vec2 uv=.5+vec2(1.,-1.)*image/aperture_m;
    vec2 field=abs(uv-.5)*2.;
    float edge=max(field.x,field.y);
    float inside=1.-smoothstep(.975,1.,edge);
    vec2 shift=(observer.xy-reference_eye.xy)/vec2(.117,.084);
    float pupil=(1.-smoothstep(.6,1.35,length(shift)))*
        (1.-smoothstep(.105,.253,abs(observer.z-reference_eye.z)));
    // Stay inside this atlas quadrant, even at grazing angles.
    vec2 guard=.5/(vec2(textureSize(screen_tex,0))*screen_rect.zw);
    vec3 signal=texture(screen_tex,screen_rect.xy+clamp(uv,guard,1.-guard)*screen_rect.zw).rgb;
    float limb=length((UV-.5)*2.);
    vec3 lens=mix(vec3(.002,.008,.007),vec3(.018,.029,.023),smoothstep(.64,1.25,limb));
    ALBEDO=lens;
    ROUGHNESS=.275;
    METALLIC=.06;
    SPECULAR=.17;
    EMISSION=signal*light*(1.65-.39*smoothstep(.72,1.,limb))*inside*pupil*step(.0001,-ray.z);
}
