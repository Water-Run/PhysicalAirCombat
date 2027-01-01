// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
// Bubbles left in the water where work was done on it. They rise, spread with
// the turbulence and burst.
render_mode cull_disabled, depth_draw_never, blend_mix, shadows_disabled, unshaded;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float clock=0.;
uniform float daylight=1.;
varying flat vec3 look;  // cover, seed, age
varying vec2 disc;
varying vec2 ground;
void vertex(){
    vec3 along=MODEL_MATRIX[0].xyz,form=MODEL_MATRIX[2].xyz; // half width, work J/m, seed
    vec3 at=MODEL_MATRIX[3].xyz;
    float age=max(0.,clock-INSTANCE_CUSTOM.x),life=INSTANCE_CUSTOM.y;
    float half_m=length(along);
    vec3 dir=half_m>.001?along/half_m:vec3(1.,0.,0.);
    vec3 side=vec3(-dir.z,0.,dir.x);
    // Turbulence from a source of finite work spreads as t^(2/5).
    float wide=form.x+.55*pow(max(0.,form.y/1000.),.2)*pow(age,.4);
    // Share of the surface that bubbles cover: work for each square metre.
    look=vec3(.94*(1.-exp(-form.y/(wide*5200.)*exp(-age/(.2*life)))),form.z,age);
    disc=VERTEX.xz*2.;
    vec3 p=at+dir*disc.x*(half_m+.5*wide)+side*disc.y*wide;
    ground=p.xz;
    vec4 eye=VIEW_MATRIX*vec4(p,1.);
    eye.xyz*=1.-min(.5,.4/max(1.,length(eye.xyz))); // over the nearest waves
    bool gone=clock<INSTANCE_CUSTOM.x||age>=life||look.x<.01;
    POSITION=gone?vec4(2.,2.,2.,1.):PROJECTION_MATRIX*eye;
}
void fragment(){
    float coarse=texture(noise_tex,ground*.037+look.y).r;
    float fine=texture(noise_tex,ground*.19-look.y*.7+look.z*.006).r;
    float grit=texture(noise_tex,ground*.83+look.y*.3).r;
    float grain=coarse*.34+fine*.38+grit*.28;
    float r=abs(disc.y)+(coarse-.5)*.8+(fine-.5)*.4;
    float ends=1.-smoothstep(.6,1.,abs(disc.x));
    float cover=look.x*(1.-smoothstep(.25,1.,r))*ends;
    // Bubbles gather in strings between patches of open water.
    float lace=smoothstep(.72-.62*cover,.92-.5*cover,grain);
    ALBEDO=vec3(.66,.74,.79)*mix(.78,1.08,grit)*mix(.03,1.,daylight);
    ALPHA=lace*smoothstep(0.,.3,cover)*.86;
}
