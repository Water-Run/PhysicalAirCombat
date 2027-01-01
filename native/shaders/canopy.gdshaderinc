// SPDX-License-Identifier: GPL-3.0-or-later
// Where trees stand. The crown meshes and the painted canopy beyond them must
// decide alike, or a wood would change its density with range.
float wood_share(vec4 land){
    // Class fractions prevent a 70 m sample from planting a whole suburban
    // block. A cell that is mostly trees keeps them beside a hamlet.
    float built=land.a*(1.-.86*smoothstep(.45,.82,land.r));
    return land.r*(1.-smoothstep(.038,.315,built));
}

// Crowns are smaller outside a closed stand: height and girth of a tree for the
// share of wood around it, as a part of those at a share of one.
float crown_height(float share){return mix(.62,1.,smoothstep(.04,.78,share));}
// Outline of a crown against that from straight above, for its height as a part
// of the full one and the sine of the angle at which it is seen.
float crown_outline(float height,float steep){return sqrt(mix(.49*height*height,1.,steep*steep));}
float crown_girth(float share){return crown_height(share)*(1.+.27*smoothstep(.55,.95,share))/1.27;}

// Where the ground rises with range to stand for the crowns of a closed wood. It
// leaves every road, house and shore a valley as wide as a cell of the terrain
// mesh, which grows with range by wood_grid metres in each. The meshes sink and
// the painted canopy comes up by this same part, or a wood with many clearings
// would show its crowns twice before they go.
uniform float wood_grid=.0175;
float floor_lod(float range_m){return log2(max(1.,range_m*wood_grid/13.))+.6;}
float crown_floor(float share,float cleared,float street,float river){
    return smoothstep(.45,.85,share)*(1.-smoothstep(.004,.05,cleared))
        *(1.-smoothstep(.008,.05,street))*(1.-smoothstep(.02,.16,river));
}
// By how many metres, over the range where it rises.
float crown_lift(float range_m,vec2 rising){
    return 12.5*clamp((range_m-rising.x)/(rising.y-rising.x),0.,1.)*(1.-smoothstep(7600.,11000.,range_m));
}

// How much of the painted canopy has to show at a given range. Where the ground
// rises, one part of the outline of a mean crown has gone below it or is
// sinking. In thin and in cut woods it stays low. Their crowns lie down where
// they stand, which shows less of them the flatter the view, and go one by one
// over the tenth of the range by which woodland.gdshaderinc sets neighbours
// apart. The painted crowns stand where the meshes do, so few of them fall into
// the gaps between those, and they have to come up ahead of the part that is gone.
float crown_gone(float share,float range_m,vec2 rising,vec2 sinking,float floor_share,float steep){
    float sunk=clamp((range_m-sinking.x)/(sinking.y-sinking.x),0.,1.);
    float closed=(1.-sunk)*smoothstep(-.17,.79,1.-.22*sunk-crown_lift(range_m,rising)/(11.35*crown_height(share)));
    float thin=clamp((sinking.y/max(1.,range_m)-.95)/.1,0.,1.);
    thin*=crown_outline(1.-sunk,steep)/crown_outline(1.,steep);
    float left=mix(thin,closed,floor_share);
    return 1.-left*left*left;
}

// Normal of a crown around its trunk, from broad below to a point, for the height on
// it from zero to one. The first mesh has the same at its rings.
vec3 crown_face(vec2 aside,float height){
    vec4 rings=clamp((vec4(height)-vec4(.26,.41,.618,.902))/vec4(.15,.208,.284,.098),0.,1.);
    return normalize(vec3(0.,-1.101+.64*(rings.x+rings.y+rings.z+rings.w),0.)+vec3(aside.x,0.,aside.y)/max(1e-3,length(aside)));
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

// The slope that carries a stand, from the posts of the map on either side and
// not from the grid in use, which grows coarse and smooth with range. Under a
// low sun a smooth hill gets more light than a rough one.
vec3 hillside_at(sampler2D heights,vec2 coords,vec2 metres){
    vec2 post=(coords*900.+.5)/2701.;
    const float NEXT=1./2701.;
    float east=textureLod(heights,post+vec2(NEXT,0.),0.).r-textureLod(heights,post-vec2(NEXT,0.),0.).r;
    float north=textureLod(heights,post+vec2(0.,NEXT),0.).r-textureLod(heights,post-vec2(0.,NEXT),0.).r;
    return normalize(vec3(-east*450./metres.x,1.,north*450./metres.y));
}

// Light on a stand against that on level ground. Crowns stand upright on any
// slope, but one that turns from the sun gets less of it on the same area and
// each crown lies in the shade of the next one uphill. Sky light remains.
float slope_light(vec3 slope,vec3 sun,float dark){
    float ratio=(max(0.,dot(slope,sun))+.24)/(max(.08,sun.y)+.24);
    return mix(clamp(ratio,.3,2.1),1.,dark);
}

// Share of the direct light on visible crowns that their neighbours let pass,
// for the cosine between the light and the slope. The path of a ray through a
// closed stand grows as the light comes in flatter to the ground, and what
// passes falls off with that path. Meshes use it where the shadow map no longer
// reaches and the painted canopy uses it everywhere. tools/wood_light.py
// measures it against shadow maps over slopes of all directions.
float crown_lit(float facing){
    return 1.-.97*exp(-3.3*max(0.,facing));
}

// What a clear night leaves visible where no lamp is near. It falls on leaves as it
// does on grass, or a wood would stand out black from its clearings and grow darker
// on the way down, where the meshes take over from the painted ground.
vec3 night_glow(vec3 surface){return vec3(.005,.007,.012)*(.39+.61*surface.g);}

// Light of the sky mirrored by the skin of the leaves. It has the colour of the
// sky and not that of the leaf. The engine gives it to a mesh by its normals and
// cannot give the same to one face that stands for a stand, so neither gets it
// from there. Fitted to what the meshes had, by clear and by covered sky.
vec3 leaf_sheen(vec3 haze_,float cover){
    return haze_*mix(vec3(.0088,.0100,.0125),vec3(.0232,.0208,.0202),smoothstep(.1,.9,cover));
}

// Direct light on the visible leaves of a closed stand, as the mean cosine
// with the unshaded crowns. The eye sees the sides of the crowns that face it,
// so the light grows when it comes from behind the eye. Along a slope only the
// upper parts of the crowns are in sight, square to it also their lower sides.
// Fitted to pictures of the meshes in sunlight alone, from a hundred directions
// over five woods: tools/wood_light.py --fit repeats it. Their normals alone
// would not do, since a crown has its light leaves where it gets most sun.
float stand_light(vec3 lamp,vec3 to_eye,vec3 slope){
    float across=dot(lamp.xz,to_eye.xz);
    float facing=max(0.,dot(lamp,slope));
    float square=dot(to_eye,slope);
    return max(.012,.174+square*(.172+.484*across)
        +facing*(.331*facing+.447*to_eye.y-.466*square+across*(.799-1.155*square)));
}

// The same with the shade of the neighbours. A single crown departs from it.
float stand_gain(vec3 lamp,vec3 to_eye,vec3 slope,float apart){
    return clamp(stand_light(lamp,to_eye,slope)+apart,.012,1.)*crown_lit(dot(lamp,slope));
}

// Crowns are open to the sky on all sides. The one face that stands for them
// sees this much less of it.
float stand_sky(vec3 to_eye,vec3 slope){
    return (.735+.31*clamp(dot(to_eye,slope),0.,1.))*(1.05*slope.y-.05);
}

// From above the eye meets more of the dark lower leaves.
float stand_tone(vec3 to_eye,vec3 slope){
    return 1.13-.215*clamp(dot(to_eye,slope),0.,1.);
}

// One face that returns a given part of the light. It starts from the mean of
// the visible normals, which also sets the light of the sky. They point all
// ways, so their mean is short: take the height of it and let the sides fill
// the rest, or the face would look up more than the leaves do.
vec3 stand_face(vec3 lamp,vec3 to_eye,vec3 slope,float gain){
    gain=min(gain,1.);
    vec3 mean_n=normalize(vec3(.54*to_eye.x+.35*slope.x,.15+.1*to_eye.y,.54*to_eye.z+.35*slope.z));
    vec3 aside=normalize(mean_n-dot(mean_n,lamp)*lamp+vec3(1e-4,1e-4,-1e-4));
    vec3 face=gain*lamp+sqrt(1.-gain*gain)*aside;
    // The engine adds the Burley term of this face. The mean has it already.
    float half_way=clamp(dot(lamp,normalize(to_eye+lamp)),0.,1.);
    float bend=2.*half_way*half_way*.87-.5;
    gain/=(1.+bend*pow(1.-clamp(dot(face,to_eye),0.,1.),5.))*(1.+bend*pow(1.-clamp(gain,0.,1.),5.));
    gain=clamp(gain,.01,.99);
    return gain*lamp+sqrt(1.-gain*gain)*aside;
}

// Crowns that a ray meets on its way through a closed stand, in the mean. The
// gaps left are exp(-this). A crown is an upright spheroid, .7 as high as wide.
// From the side it has a smaller outline, and a slope that faces the eye has
// less ground in view for each tree, since trees keep their distance in plan.
// The count straight from above is that of the tile of tools/canopy.py.
float crowns_above(float share){return share*(.806+1.07*share);}
float crowns_met(float share,float girth,vec3 to_eye,vec3 slope){
    return crowns_above(share)*girth*girth*crown_outline(1.,to_eye.y)*slope.y/clamp(dot(to_eye,slope),.12,1.);
}
