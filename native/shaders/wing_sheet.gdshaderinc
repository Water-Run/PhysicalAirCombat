// SPDX-License-Identifier: GPL-3.0-or-later
// Intact reference geometry and the live wing use exactly the same loss field.
vec2 sheet_sample(ivec2 index,int side){
    ivec2 cell=clamp(index,ivec2(0),ivec2(49,11));
    float strain=texelFetch(skeleton,cell+ivec2(0,36+12*side),0).a;
    return vec2(step(1.,strain),strain);
}
vec2 sheet_contour(vec2 uv,int side,vec3 material){
    vec2 address=uv*vec2(5.,12.)-.5;
    ivec2 index=ivec2(floor(address));
    vec2 f=fract(address);
    vec2 a=sheet_sample(index,side);
    vec2 b=sheet_sample(index+ivec2(1,0),side);
    vec2 c=sheet_sample(index+ivec2(0,1),side);
    vec2 d=sheet_sample(index+ivec2(1,1),side);
    vec2 field=mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
    if(field.x>0. && field.x<1.){
        vec2 fringe=vec2(tear_noise(material*32.)-.5,tear_noise(material.zyx*23.+vec3(3.))-.5);
        vec2 t=clamp(f+fringe*vec2(.41,.23),vec2(0.),vec2(1.));
        field=mix(mix(a,b,t.x),mix(c,d,t.x),t.y);
    }
    return field;
}
