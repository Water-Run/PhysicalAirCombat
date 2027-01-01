// SPDX-License-Identifier: GPL-3.0-or-later
// Where trees stand. The crown meshes and the painted canopy beyond them must
// decide alike, or a wood would change its density with range.
float wood_share(vec4 land){
    // Class fractions prevent a 70 m sample from planting a whole suburban
    // block. A cell that is mostly trees keeps them beside a hamlet.
    float built=land.a*(1.-.86*smoothstep(.45,.82,land.r));
    return land.r*(1.-smoothstep(.038,.315,built));
}

float grove_share(vec4 land,float parks,float garden,vec3 photo,vec2 cell){
    float grass=smoothstep(.18,.33,parks)*(1.-smoothstep(.49,.62,parks));
    float lush=smoothstep(.018,.083,photo.g-photo.r);
    float odds=grass*.39*(1.-land.a);
    float grove=.5+.5*sin(cell.x*.273+cell.y*.315);
    odds=max(odds,.155*lush*(1.-smoothstep(.03,.14,land.a)));
    // Non-built vegetation surrounded by water includes the parks on
    // river islands. Use the local water mask only for exclusion.
    float island=smoothstep(.14,.44,land.g)*lush*(1.-smoothstep(.04,.21,land.a));
    odds=max(odds,island*(.57+.29*grove));
    odds=max(odds,max(garden*.68,grass*.29)*(.27+.73*grove));
    return odds>.018?odds:0.;
}

// Light on a stand against that on level ground. Crowns stand upright on any
// slope, but one that turns from the sun gets less of it on the same area and
// each crown lies in the shade of the next one uphill. Sky light remains.
float slope_light(vec3 slope,vec3 sun,float dark){
    float ratio=(max(0.,dot(slope,sun))+.24)/(max(.08,sun.y)+.24);
    return mix(clamp(ratio,.3,2.1),1.,dark);
}

// Light that crowns send to the eye, against that of the flat painted ones. A
// crown shows its lit side to an observer who has the sun behind, and its own
// shade to one who looks into the sun. The painted crown is a view from above
// and has neither. The logarithm is linear in the cosine between the eye and
// the sun and in the height of the sun. Under a cloud there is no lit side and
// a constant remains. Fitted to paired renders of three woods in clear and
// cloudy air: x for single crowns, y for the average of a stand. "--tones" in
// tests/woodland_pass.gd measures what is left.
vec2 crown_phase(vec3 to_eye,vec3 sun,float direct,float dark){
    float height=clamp(sun.y,.1,1.);
    vec2 lit=vec2(.15,.25)+vec2(.44,.35)*dot(to_eye,sun)-vec2(.81,.61)*height;
    return mix(exp(mix(vec2(.15,.34),lit,smoothstep(.2,1.,direct))),vec2(1.),dark);
}
