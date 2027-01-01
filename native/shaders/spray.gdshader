// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
// Water in the air. The path of every parcel follows from its first velocity,
// the drag of its drops and gravity, its density from its mass and its size.
render_mode cull_disabled, depth_draw_never, blend_mix, shadows_disabled, unshaded;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float clock=0.;
uniform float daylight=1.;
uniform vec3 sunward=vec3(0.,1.,0.);
// Drops of 2.5 mm, which fall at 7.4 m/s, so that lag = 7.4/9.81 s.
uniform float lag=.75;       // s in which the drops take on the speed of the air
uniform float drop_m=.0025;  // mean diameter of the drops
uniform float beat=.025;     // s of flow in one parcel
varying flat vec4 look;      // optical depth, seed, age, stretch
varying flat float centre_depth;
varying flat float size_m;
varying vec2 disc;
varying float above;
void vertex(){
    // The columns of the instance hold the velocity, the wind, and radius,
    // mass and seed. There is no rotation in it.
    vec3 first=MODEL_MATRIX[0].xyz,wind=MODEL_MATRIX[1].xyz,form=MODEL_MATRIX[2].xyz;
    float age=clock-INSTANCE_CUSTOM.x,life=INSTANCE_CUSTOM.y,level=INSTANCE_CUSTOM.z;
    float decay=exp(-max(age,0.)/lag),run=(1.-decay)*lag;
    vec3 at=MODEL_MATRIX[3].xyz+wind*age+(first-wind)*run-vec3(0.,9.81*lag*(age-run),0.);
    vec3 now=wind+(first-wind)*decay-vec3(0.,9.81*run,0.);
    // A cloud of drops widens by a part of the way it has gone through the air.
    float radius=form.x+.17*length(first-wind)*run+.25*max(age,0.);
    float fallen=smoothstep(level-.6*radius,level+.35*radius,at.y);
    look=vec4(3.*form.y/(1000.*drop_m*PI*radius*radius)*fallen,form.z,age,0.);
    vec3 centre=(VIEW_MATRIX*vec4(at,1.)).xyz;
    vec2 along=(VIEW_MATRIX*vec4(now,0.)).xy;
    float speed=length(along);
    along=speed>.01?along/speed:vec2(1.,0.);
    float stretch=radius+.5*speed*beat;
    look.w=stretch/radius;
    size_m=radius;
    disc=VERTEX.xy*2.;
    vec3 p=centre+vec3(along*disc.x*stretch+vec2(-along.y,along.x)*disc.y*radius,0.);
    centre_depth=-centre.z;
    above=(INV_VIEW_MATRIX*vec4(p,1.)).y-level;
    bool gone=age<0.||age>=life||look.x<.004;
    POSITION=gone?vec4(2.,2.,2.,1.):PROJECTION_MATRIX*vec4(p,1.);
}
void fragment(){
    vec2 uv=disc*vec2(look.w,1.)*.19+vec2(look.y,look.y*1.7);
    float coarse=texture(noise_tex,uv+vec2(look.z*.05,0.)).r;
    float fine=texture(noise_tex,uv*3.3+vec2(.37,look.z*.11)).r;
    float grit=texture(noise_tex,uv*9.7+vec2(look.z*.23,.61)).r;
    float r=length(disc);
    float ball=1.-smoothstep(.05,1.,r+(coarse-.5)*.9+(fine-.5)*.35);
    // The sheet tears into strings, so mass gathers in some places.
    float strings=smoothstep(.34,.72,coarse*.42+fine*.36+grit*.22);
    float depth=look.x*ball*mix(.12,2.3,strings);
    float cover=1.-exp(-depth);
    // White drops scatter all colours. The sky lights the top of a cloud of
    // them, and its thick parts hold their own light back.
    float day=mix(.03,1.,daylight);
    float top=clamp(.5+above/max(1.,size_m*5.),0.,1.);
    float open=exp(-.28*look.x*ball*(1.-strings*.5));
    vec3 sky=vec3(.50,.585,.67),sun=vec3(.34,.325,.30)*clamp(sunward.y*1.6,0.,1.);
    vec3 lit=sky*mix(.62,1.,top)*mix(.80,1.,strings)+sun*mix(.25,1.,top*.5+open*.5)*mix(.55,1.,strings);
    ALBEDO=lit*day;
    float scene=textureLod(depth_tex,SCREEN_UV,0.).r;
    vec4 clip=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,scene,1.);
    float gap=-clip.z/max(clip.w,1.e-7)-centre_depth;
    ALPHA=cover*smoothstep(0.,max(.05,.35*size_m),gap+.1*size_m);
}
