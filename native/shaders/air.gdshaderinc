// SPDX-License-Identifier: GPL-3.0-or-later
// Light that the air adds along a ray, before the share 1-transmission. All
// surfaces of the scene use it, or buildings would stand out from the ground
// around them. Looking down there is less of it. Rain scatters so often that
// the direction no longer matters.
vec3 airlight(vec3 haze_,vec3 ray,float extinction_){
    float aspect=.63+.365*clamp(1.-abs(ray.y)*1.25,0.,1.);
    return haze_*mix(aspect,1.,smoothstep(.00012,.0009,extinction_));
}
