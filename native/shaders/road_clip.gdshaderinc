// SPDX-License-Identifier: GPL-3.0-or-later
// Shared by the terrain clipmap and every terrain-conforming road face.
// The two axes use the same doubled lattice at every outside edge.
vec2 clip_corner(vec2 cell,float width,vec2 origin_phase,float grid_radius){
    vec2 p=cell*width-mod(origin_phase,vec2(width));
    float k=max(abs(cell.x),abs(cell.y))/grid_radius;
    vec2 parity=mod(cell+floor(origin_phase/width),vec2(2.));
    return p-parity*width*smoothstep(.735,1.,k);
}

vec2 metric_geo(vec2 p,vec2 metres,float convergence){
    vec2 result=vec2(p.x,-p.y)/metres;
    result.x*=1.+convergence*result.y;
    return result;
}

float runway_fraction(vec2 p,vec2 start,vec2 axis,vec3 size_m){
    vec2 rel=p-start;
    float axial=dot(rel,axis);
    float across=abs(dot(rel,vec2(-axis.y,axis.x)));
    return 1.-smoothstep(0.,90.,max(across-size_m.y*1.45,
                          abs(axial-size_m.x*.5)-size_m.x*.5-79.));
}

// Filter RF sample heights in metres rather than normalised hardware
// texture coordinates. On a steep face one 1/256 texel filter step can
// exceed the whole 66 mm wearing surface. A vertex/fragment precision
// change near such a step used to manufacture an 8 m-wide stripe.
float clip_detail(sampler2D map,vec2 location){
    vec2 p=clamp(location*900.,vec2(0.),vec2(2700.));
    ivec2 i=ivec2(min(floor(p),vec2(2699.)));
    vec2 uv=p-vec2(i);
    float a=texelFetch(map,i,0).r;
    float b=texelFetch(map,i+ivec2(1,0),0).r;
    float c=texelFetch(map,i+ivec2(0,1),0).r;
    float d=texelFetch(map,i+ivec2(1),0).r;
    return mix(mix(a,b,uv.x),mix(c,d,uv.x),uv.y);
}
