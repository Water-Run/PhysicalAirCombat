// SPDX-License-Identifier: GPL-3.0-or-later
// One geographic lattice of trees, shared by every mesh. A cell always
// yields the same position, species and size, whatever draws it.
uniform sampler2D detailed:filter_linear,repeat_disable;
uniform sampler2D landcover:filter_linear_mipmap,repeat_disable;
uniform sampler2D satellite:source_color,filter_linear_mipmap,repeat_disable;
uniform sampler2D rivers:hint_default_black,filter_linear_mipmap,repeat_disable;
uniform sampler2D streets:hint_default_black,filter_linear_mipmap,repeat_disable;
uniform sampler2D local_streets:hint_default_black,filter_linear_mipmap,repeat_disable;
uniform sampler2D grain:filter_linear_mipmap,repeat_enable;
uniform bool has_grounds=false;
uniform sampler2D grounds:hint_default_black,filter_linear_mipmap,repeat_disable;
uniform sampler2D littoral:hint_default_black,filter_linear_mipmap,repeat_disable;
uniform sampler2D tree_clearance:hint_default_white,filter_linear_mipmap,repeat_disable;
uniform vec4 water_map;
uniform vec4 street_map;
uniform vec2 city_origin;
uniform vec2 patch;
uniform vec2 scales;
uniform vec2 grid_origin;
uniform float origin_height;
uniform float latitude_factor;
uniform vec2 runway_origin;
uniform vec2 runway_axis;
uniform vec3 runway_dims;
uniform vec2 breeze;
uniform vec3 sunlight;
uniform float night;
uniform float sim_clock;
uniform vec3 haze;
uniform float extinction;
uniform float spacing;
uniform int cells;
uniform int level;
// Every range is in metres from the observer. "arrive" and "depart" hold
// the centre and half-width of the exchange with the next finer and the
// next coarser mesh. "merge" is where three trees of a 2 x 2 group shrink
// away while the fourth takes over their ground area.
uniform vec2 arrive=vec2(-1.,1.);
uniform vec2 depart=vec2(1e6,1.);
uniform vec2 merge=vec2(900.,1600.);
uniform vec2 sink=vec2(2600.,3900.);
uniform vec2 shade=vec2(185.,285.);
uniform vec2 openings=vec2(102.,204.);
instance uniform vec2 block=vec2(0.);
varying vec3 leaf_color;
varying vec3 foliage_coord;

vec3 variation(vec2 cell){
    vec3 t=fract(vec3(cell.xyx)*vec3(.13441,.19429,.15913));
    t+=dot(t,t.zxy+27.12);
    return fract((t.xxy+t.yzx)*t.zyx);
}

float inside_map(vec2 p){
    return 1.-step(.49999,max(abs(p.x-.5),abs(p.y-.5)));
}

vec2 representative(vec2 parent){
    return parent*2.+floor(variation(parent+vec2(2.17,10.36)).xy*2.);
}

void vertex(){
    vec2 cell=block+vec2(float(INSTANCE_ID%cells),float(INSTANCE_ID/cells));
    bool kept=true;
    if(level>0)cell=representative(cell);
    else kept=all(equal(cell,representative(floor(cell*.5))));
    vec3 rng=variation(cell);
    vec2 plane=(cell*spacing-grid_origin)+(.06+.88*rng.xy)*spacing;
    vec2 delta=plane/vec2(100120.,-110790.);
    vec2 xz=delta*vec2(scales.x,-scales.y);
    xz.x*=1.-latitude_factor*delta.y;
    vec2 coords=delta+patch;
    vec2 uv=vec2(coords.x,3.-coords.y)/3.;
    float surface=textureLod(detailed,(coords*900.+.5)/2701.,0.).r;
    vec3 origin=vec3(xz.x,surface-origin_height-dot(xz,xz)/12742000.,xz.y);
    // The node position only serves culling. Leaving the mesh in its own
    // space keeps the crown shape identical when a block is moved.
    vec3 base=MODEL_MATRIX[3].xyz;
    // Neighbours change a little apart. The spread stays small against
    // the length of each band, so no tree changes faster than its range.
    float phase=fract(rng.x*3.62+rng.y*.91);
    float dist=length(origin-MAIN_CAM_INV_VIEW_MATRIX[3].xyz)*(.95+.1*phase);
    // The incoming mesh first grows inside the crown that is still drawn.
    // Only then does the old one contract into it. Neither is ever thin.
    float incoming=(dist-arrive.x)/arrive.y;
    float outgoing=(dist-depart.x)/depart.y;
    float fit=1.-.22*clamp(-incoming,0.,1.)-.22*clamp(outgoing,0.,1.);
    // Four crowns become one of equal footprint over a long approach.
    float joined=smoothstep(merge.x,merge.y,dist);
    float small=1.-joined;
    float spread=kept?sqrt(4.-3.*small*small):small;
    float lift=(kept?1.+.24*joined:small)*(1.-smoothstep(sink.x,sink.y,dist));
    // Casters contract with range too. Otherwise the shadows of a whole
    // stand would switch off at the ring where the next mesh takes over.
    if(IN_SHADOW_PASS)fit*=1.-smoothstep(shade.x,shade.y,dist);
    bool alive=surface>1.15 && fit>.03 && incoming>-1. && outgoing<1. && min(spread,lift)>.03 && inside_map(uv)>.5;
    float wooded=0.;
    if(alive){
        vec2 rel=xz-runway_origin;
        float runway=max(abs(dot(rel,runway_axis)-runway_dims.x*.5)-runway_dims.x*.5-305.,
                          abs(dot(rel,vec2(-runway_axis.y,runway_axis.x)))-runway_dims.y-94.);
        // Class fractions prevent a 70 m sample from planting a whole
        // suburban block. Higher resolution water and road masks win.
        // A cell that is mostly trees keeps them beside a hamlet.
        vec4 land=textureLod(landcover,uv,0.);
        float built=land.a*(1.-.86*smoothstep(.45,.82,land.r));
        wooded=land.r*(1.-smoothstep(.038,.315,built));
        vec2 local_uv=(coords+street_map.xy)*street_map.zw;
        vec2 hydro=(coords+water_map.xy)*water_map.zw;
        vec2 town=(coords-city_origin-vec2(.1393333333,.1423333333))*vec2(100069.35/32000.,-110788.87/24000.)+.5;
        vec2 zones=textureLod(local_streets,local_uv,1.1).rg*inside_map(local_uv);
        if(inside_map(town)>.5)zones=max(zones,textureLod(streets,town,1.2).rg);
        float basin=textureLod(rivers,hydro,1.1).r*inside_map(hydro);
        vec2 cove=textureLod(littoral,local_uv,.0).rg;
        float reserved=textureLod(tree_clearance,local_uv,.0).r;
        vec4 area=has_grounds?textureLod(grounds,local_uv,.0):vec4(0.);
        // A missing page must not allow natural trees to grow through
        // an authored building, viaduct or playing field.
        alive=runway>0. && area.a<.043 && inside_map(local_uv)>.5 && reserved<.045 && max(cove.r,cove.g)<.11
            && zones.r<.038 && zones.g<.61 && basin<.19;
        if(alive && rng.z>=wooded){
            float grass=smoothstep(.18,.33,zones.g)*(1.-smoothstep(.49,.62,zones.g));
            vec3 photo=textureLod(satellite,uv,0.).rgb;
            float lush=smoothstep(.018,.083,photo.g-photo.r);
            float odds=grass*.39*(1.-land.a);
            float grove=.5+.5*sin(cell.x*.273+cell.y*.315);
            odds=max(odds,.155*lush*(1.-smoothstep(.03,.14,land.a)));
            // Non-built vegetation surrounded by water includes the parks on
            // river islands. Use the local water mask only for exclusion.
            float island=smoothstep(.14,.44,land.g)*lush*(1.-smoothstep(.04,.21,land.a));
            odds=max(odds,island*(.57+.29*grove));
            odds=max(odds,max(area.r*.68,grass*.29)*(.27+.73*grove));
            alive=odds>.018 && rng.z<odds;
        }
    }
    if(alive){
        vec3 j=variation(cell+vec2(.649,87.02));
        float height=(6.4+9.9*j.y)*mix(.62,1.,smoothstep(.04,.78,wooded));
        float radius=height*(.83+.43*j.z)*1.14;
        float slender=smoothstep(.67,.95,rng.x)*smoothstep(.14,.7,wooded);
        radius*=1.-.28*slender;
        // Crowns meet in a closed stand and stay round in open ground.
        radius*=1.+.27*smoothstep(.55,.95,wooded);
        float a=6.2831853*j.x;
        mat2 spin=mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
        vec3 v=VERTEX;
        float crown=1.-UV.x;
        vec3 lobe=variation(floor(v.xy*97.+v.z*43.)+cell);
        v.xz*=1.+crown*(lobe.x-.46)*.47;
        v.xz*=1.+crown*slender*(.42-v.y);
        v.y+=crown*(lobe.y-.5)*.12;
        v.y+=slender*crown*max(0.,v.y-.5)*.48;
        v.xz=spin*v.xz;
        NORMAL.xz=spin*NORMAL.xz;
        float strength=clamp(length(breeze)*.064,0.,1.);
        v.xz+=breeze*.0024*max(0.,v.y)*max(0.,v.y)*(.81+.46*sin(sim_clock*(1.18+strength)+a));
        radius*=spread*fit;
        VERTEX=origin-base+v*vec3(radius,height*lift*fit,radius);
        vec3 green=mix(vec3(.017,.041,.015),vec3(.073,.143,.039),clamp(.64*rng.x+.41*j.z,0.,1.));
        green=mix(green,vec3(.013,.054,.039),.66*slender);
        green*=.86+.26*lobe.z;
        leaf_color=mix(green,vec3(.095,.055,.024),UV.x);
        leaf_color*=.48+smoothstep(.11,.95,UV.y)*.71;
        foliage_coord=v+vec3(j.x,0.,j.y);
    }else{
        // Collapse a rejected instance before rasterization.
        VERTEX=origin-base;
        leaf_color=vec3(0.);
        foliage_coord=vec3(0.);
    }
}

void fragment(){
    vec2 uv=foliage_coord.xz+foliage_coord.y*vec2(.49,.16);
    vec4 leaves=texture(grain,uv*.64);
    float d=length(VERTEX);
    float trans=exp(-d*extinction*exp(-max(0.,origin_height)*.000155));
    vec2 branch=vec2(foliage_coord.x+.21*foliage_coord.z,foliage_coord.y+.41*foliage_coord.z);
    vec3 fine=texture(grain,branch*1.89+leaves.rb*.11).rgb;
    float clump=leaves.g*.53+leaves.r*.21+fine.x*.26;
    float detail=1.-smoothstep(96.,595.,d);
    float fronds=.54*clump+.31*fine.g+.15*leaves.b;
#ifndef CLOSED_CROWNS
    // Openings follow actual leaf clumps and close before the crown is
    // handed to the opaque mesh, so the exchange leaves no thin stage.
    float silhouette=clamp(1.-abs(dot(normalize(NORMAL),VIEW)),0.,1.);
    float edge=pow(silhouette,1.65);
    float gap=(.14+.095*detail+edge*(.17+.16*detail))*(1.-smoothstep(openings.x,openings.y,d));
    if(UV.x<.5 && fronds<gap)discard;
#endif
    float local=.38+1.02*smoothstep(.23,.74,fronds);
    local*=1.+(leaves.g-.5)*.63*detail;
    // A stand loses light to its own shadows, more under a low sun. Keep
    // that loss where the casters have faded, or the wood would brighten
    // with range. Fitted to paired renders at 9, 13 and 16:30 local time.
    local*=1.-.078/clamp(sunlight.y,.22,1.)*smoothstep(shade.x,shade.y,d);
    NORMAL=normalize(NORMAL+(fine-.5)*(.48+detail*.94)*(1.-UV.x));
    ALBEDO=leaf_color*local*trans;
    ROUGHNESS=.91;
    EMISSION=haze*(1.-trans)*mix(1.,.27,night)+leaf_color*.12*(1.-night);
}
