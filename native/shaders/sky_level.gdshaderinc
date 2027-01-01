// SPDX-License-Identifier: GPL-3.0-or-later
// Heights against a layer of cloud, on a scale with room for what happens in it:
// a quarter for the air below, a half for the layer, a quarter for the air above.
const float LEVELS=32.;
const float COVERS=8.;
// The table is WIDE texels across. Below the LEVELS rows of light on six faces lies
// the sky over the ground itself, a tile of TILE by TILE directions for every cover.
const float WIDE=64.;
const float TILE=8.;
float sky_level(float height_m,float base,float top){
    if(height_m<base)return .25*max(0.,height_m)/max(1.,base);
    if(height_m<top)return .25+.5*(height_m-base)/max(1.,top-base);
    return .75+.25*min(1.,(height_m-top)/9000.);
}
float level_height(float level,float base,float top){
    if(level<.25)return base*level*4.;
    if(level<.75)return mix(base,top,(level-.25)*2.);
    return top+9000.*(level-.75)*4.;
}
// The upper half of the sphere on a square, with the horizon along its edge.
vec2 sky_square(vec3 ray){
    vec2 p=ray.xz/(abs(ray.x)+max(0.,ray.y)+abs(ray.z));
    return .5+.5*vec2(p.x+p.y,p.x-p.y);
}
vec3 square_ray(vec2 uv){
    vec2 q=uv*2.-1.;
    vec2 p=.5*vec2(q.x+q.y,q.x-q.y);
    return normalize(vec3(p.x,1.-abs(p.x)-abs(p.y),p.y));
}
