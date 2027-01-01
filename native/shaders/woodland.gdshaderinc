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
#include "res://shaders/air.gdshaderinc"
uniform float extinction;
uniform float spacing;
uniform int cells;
// Every range is in metres from the observer. "arrive" and "depart" hold
// the centre and half-width of the exchange with the next finer and the
// next coarser mesh.
uniform vec2 arrive=vec2(-1.,1.);
uniform vec2 depart=vec2(1e6,1.);
// Contraction at either end of the range. It must hide one mesh inside the
// next, and no more: every bit of it moves outlines in every frame.
uniform vec2 tuck=vec2(.07);
uniform float rough=1.;
uniform vec2 sink=vec2(2600.,3900.);
uniform vec2 shade=vec2(60.,380.);
// Casters contract over this range. By then no crown shows their shadows, so
// that no outline is seen to move.
uniform vec2 cast=vec2(380.,770.);
uniform vec2 openings=vec2(20.,272.);
// Over this range a crown goes over from its own light to that of its stand.
// By the logarithm of the range, so that a dive meets the same change at every
// height.
uniform vec2 merge=vec2(1e6,2e6);
// The deck of cloud, so that its shadow falls on trees and ground alike.
#include "res://shaders/weather_span.gdshaderinc"
uniform sampler2D climate:filter_linear,repeat_enable;
uniform vec2 weather_uv;
uniform float coverage_scale=1.;
uniform float cloud_cover=.45;
uniform float surface_wetness=0.;
instance uniform vec2 block=vec2(0.);
varying vec3 leaf_color;
varying vec3 foliage_coord;
varying float overcast;
varying float ground_level;
varying float unshaded;
varying vec3 hillside;
#ifdef CLOSED_CROWNS
varying flat vec3 stand_normal;
varying flat vec4 stand; // part of it, tone of the leaves, light of the sky and of the sun
varying vec3 crown_normal;
varying vec2 crown_share;
#endif

#include "res://shaders/canopy.gdshaderinc"

// The lattice repeats after 512 cells, so that tools/canopy.py can draw it once.
vec3 variation(vec2 cell){
    vec3 t=fract(vec3(cell.xyx)*vec3(.13441,.19429,.15913));
    t+=dot(t,t.zxy+27.12);
    return fract((t.xxy+t.yzx)*t.zyx);
}

float inside_map(vec2 p){
    return 1.-step(.49999,max(abs(p.x-.5),abs(p.y-.5)));
}

void vertex(){
    vec2 cell=block+vec2(float(INSTANCE_ID%cells),float(INSTANCE_ID/cells));
    vec2 known=mod(cell,512.);
    vec3 rng=variation(known);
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
    float fit=1.-tuck.x*clamp(-incoming,0.,1.)-tuck.y*clamp(outgoing,0.,1.);
    // At an even rate, which moves the fewest outlines in any one frame.
    float sunk=clamp((dist-sink.x)/(sink.y-sink.x),0.,1.);
    // Casters contract with range too. Otherwise the shadows of a whole
    // stand would switch off at the ring where the next mesh takes over. The
    // root makes the area of a shadow on open ground shrink at an even rate.
    if(IN_SHADOW_PASS)fit*=sqrt(1.-clamp((dist-cast.x)/(cast.y-cast.x),0.,1.));
    bool alive=surface>1.15 && fit>.03 && incoming>-1. && outgoing<1. && sunk<1. && inside_map(uv)>.5;
    float wooded=0.;
    if(alive){
        vec2 rel=xz-runway_origin;
        float runway=max(abs(dot(rel,runway_axis)-runway_dims.x*.5)-runway_dims.x*.5-305.,
                          abs(dot(rel,vec2(-runway_axis.y,runway_axis.x)))-runway_dims.y-94.);
        // Higher resolution water and road masks win over the land cover.
        vec4 land=textureLod(landcover,uv,0.);
        wooded=wood_share(land);
        vec2 local_uv=(coords+street_map.xy)*street_map.zw;
        vec2 hydro=(coords+water_map.xy)*water_map.zw;
        vec2 town=(coords-city_origin-vec2(.1393333333,.1423333333))*vec2(100069.35/32000.,-110788.87/24000.)+.5;
        vec2 zones=textureLod(local_streets,local_uv,1.1).rg*inside_map(local_uv);
        if(inside_map(town)>.5)zones=max(zones,textureLod(streets,town,1.2).rg);
        float basin=textureLod(rivers,hydro,1.1).r*inside_map(hydro);
        // The street window follows the aircraft. Until it has moved after a
        // jump, the land cover of the whole map decides alone: it leaves out
        // towns and water, and no wood is empty first and full a second later.
        float mapped=inside_map(local_uv);
        vec2 cove=textureLod(littoral,local_uv,.0).rg*mapped;
        float reserved=textureLod(tree_clearance,local_uv,.0).r*mapped;
        vec4 area=has_grounds?textureLod(grounds,local_uv,.0)*mapped:vec4(0.);
        alive=runway>0. && area.a<.043 && reserved<.045 && max(cove.r,cove.g)<.11
            && zones.r<.038 && zones.g<.61 && basin<.19;
        if(alive && rng.z>=wooded){
            alive=rng.z<grove_share(land,zones.g,area.r,textureLod(satellite,uv,0.).rgb,cell);
        }
    }
    if(alive){
        vec3 j=variation(known+vec2(.649,87.02));
        float height=(6.4+9.9*j.y)*crown_height(wooded);
        // Crowns meet in a closed stand and stay round in open ground.
        float radius=(6.4+9.9*j.y)*crown_girth(wooded)*(.83+.43*j.z)*1.4478;
        float slender=smoothstep(.67,.95,rng.x)*smoothstep(.14,.7,wooded);
        radius*=1.-.28*slender;
        float a=6.2831853*j.x;
        mat2 spin=mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
        vec3 v=VERTEX;
        float crown=1.-UV.x;
        // The last mesh has less of its own, to stay closer to the one before.
        vec3 lobe=mix(vec3(.46,.5,.5),variation(floor(v.xy*97.+v.z*43.)+known),rough);
        v.xz*=1.+crown*(lobe.x-.46)*.47;
        v.xz*=1.+crown*slender*(.42-v.y);
        v.y+=crown*(lobe.y-.5)*.12;
        v.y+=slender*crown*max(0.,v.y-.5)*.48;
        // The next mesh has no side limbs. Draw them into the main crown
        // before this one is dropped, or they would go all at once.
        v.xz*=1.-.22*UV2.x*pow(clamp((dist-60.)/(depart.x+depart.y-60.),0.,1.),1.3);
        v.xz=spin*v.xz;
        NORMAL.xz=spin*NORMAL.xz;
        float strength=clamp(length(breeze)*.064,0.,1.);
        v.xz+=breeze*.0024*max(0.,v.y)*max(0.,v.y)*(.81+.46*sin(sim_clock*(1.18+strength)+a));
        radius*=fit;
        // In a closed stand the ground has risen by then, and it is enough to
        // pass below it. A tree that stands alone shrinks away.
        if(sunk>0.){
            vec2 local_uv=(coords+street_map.xy)*street_map.zw;
            float lod=floor_lod(dist);
            float risen=inside_map(local_uv)*crown_floor(wooded,textureLod(tree_clearance,local_uv,lod).r,textureLod(local_streets,local_uv,lod).r,
                textureLod(rivers,(coords+water_map.xy)*water_map.zw,1.).r);
            height*=1.-mix(1.,.22,risen)*sunk;
        }
        VERTEX=origin-base+v*vec3(radius,height*fit,radius);
        vec3 green=mix(vec3(.017,.041,.015),vec3(.073,.143,.039),clamp(.64*rng.x+.41*j.z,0.,1.));
        green=mix(green,vec3(.013,.054,.039),.66*slender);
        green*=.86+.26*lobe.z;
        leaf_color=mix(green,vec3(.095,.055,.024),UV.x);
        foliage_coord=v+vec3(j.x,0.,j.y);
        // Shade of the clouds and rain, as in ground.gdshader.
        vec4 above=textureLod(climate,weather_uv+xz/WX_WIDTH,0.);
        float depth=max(0.,above.r*5100.-surface);
        vec2 past=xz+sunlight.xz*depth/max(.14,sunlight.y);
        float shadow=smoothstep(.21,.94,textureLod(climate,weather_uv+past/WX_WIDTH,0.).b*coverage_scale);
        shadow*=smoothstep(0.,.06,cloud_cover)*smoothstep(0.,560.,depth);
        overcast=(1.-.405*shadow)*mix(1.,.752,.79*surface_wetness);
        // The slope of the terrain mesh under this tree.
        hillside=hillside_at(detailed,coords,scales);
        overcast*=slope_light(hillside,sunlight,night);
#ifdef CLOSED_CROWNS
        stand.x=clamp(log(dist/merge.x)/log(merge.y/merge.x),0.,1.);
        if(stand.x>0.){
            vec3 to_eye=normalize(INV_VIEW_MATRIX[3].xyz-origin);
            float sky_gain=stand_sky(to_eye,hillside);
            float gain=stand_gain(sunlight,to_eye,hillside,0.)/sky_gain;
            stand.yzw=vec3(1.08*stand_tone(to_eye,hillside),sky_gain,gain);
            stand_normal=stand_face(sunlight,to_eye,hillside,gain);
        }
#endif
        ground_level=surface;
    }else{
        // Collapse a rejected instance before rasterization.
        VERTEX=origin-base;
        leaf_color=vec3(0.);
        foliage_coord=vec3(0.);
        overcast=1.;
        ground_level=0.;
        hillside=vec3(0.,1.,0.);
    }
}

void fragment(){
    vec2 uv=foliage_coord.xz+foliage_coord.y*vec2(.49,.16);
    vec4 leaves=texture(grain,uv*.64);
    float d=length(VERTEX);
    // The air of ground.gdshader, or a wood would stand out from its hill.
    float trans=exp(-d*extinction*exp(-max(0.,.55*origin_height+.45*ground_level)*.000155));
    vec3 view_w=mat3(INV_VIEW_MATRIX)*VIEW;
    vec3 air=airlight(haze,view_w,extinction)
        +vec3(.14,.09,.055)*pow(max(0.,dot(-view_w,sunlight)),6.)*(1.-night);
    vec2 branch=vec2(foliage_coord.x+.21*foliage_coord.z,foliage_coord.y+.41*foliage_coord.z);
    vec3 fine=texture(grain,branch*1.89+leaves.rb*.11).rgb;
    float clump=leaves.g*.53+leaves.r*.21+fine.x*.26;
    float detail=1.-smoothstep(96.,595.,d);
    float fronds=.54*clump+.31*fine.g+.15*leaves.b;
#ifndef CLOSED_CROWNS
    // Openings follow actual leaf clumps and close before the crown is
    // handed to the opaque mesh, so the exchange leaves no thin stage. Most
    // leaves lie just outside the widest openings. Close those near the eye,
    // where the picture moves fast, or a dive would see them fill in.
    float silhouette=clamp(1.-abs(dot(normalize(NORMAL),VIEW)),0.,1.);
    float edge=pow(silhouette,1.65);
    float gap=(.14+.095*detail+edge*(.17+.16*detail))*pow(1.-clamp((d-openings.x)/(openings.y-openings.x),0.,1.),1.5);
    if(UV.x<.5 && fronds<gap)discard;
#endif
    float local=.38+1.02*smoothstep(.23,.74,fronds);
    local*=1.+(leaves.g-.5)*.63*detail;
    // Leaves deep in the stand see less of the sky. By the height of the pixel
    // itself, or meshes with few rings would come out darker than the others.
    vec3 leaf=leaf_color*(.48+smoothstep(.11,.95,UV.y)*.71);
    unshaded=clamp((d-shade.x)/(shade.y-shade.x),0.,1.);
    NORMAL=normalize(NORMAL+(fine-.5)*(.48+detail*.94)*(1.-UV.x));
    vec3 tint=leaf*local;
#ifdef CLOSED_CROWNS
    // light() adds the two in these parts. To mix the normals instead would
    // make both brighter halfway, as less of a crown turns from the sun.
    crown_normal=NORMAL;
    crown_share=vec2(1.,0.);
    if(stand.x>0.){
        const vec3 LUMA=vec3(.2126,.7152,.0722);
        vec3 mean_leaf=leaf_color*stand.y;
        vec2 parts=vec2((1.-stand.x)*dot(tint,LUMA),stand.x*stand.z*dot(mean_leaf,LUMA));
        crown_share=parts/max(1e-6,parts.x+parts.y);
        tint=mix(tint,mean_leaf*stand.z,stand.x);
        leaf=mix(leaf,mean_leaf,stand.x);
        NORMAL=normalize(mix(NORMAL,mat3(VIEW_MATRIX)*stand_normal,stand.x));
    }
#endif
    ALBEDO=tint*overcast*trans;
    ROUGHNESS=.91;
    SPECULAR=0.;
    EMISSION=air*(1.-trans)+(leaf*.12*(1.-night)+leaf_sheen(haze,cloud_cover))*trans;
}

void light(){
    // The built-in Burley term. Only the shadow differs: in every pixel it
    // goes over from the map to the share that a stand on this slope lets pass,
    // so that no outline of it has to move with range. Low quality has no
    // crowns in its shadow map and applies that share from the start.
    float seen=ATTENUATION;
    if(LIGHT_IS_DIRECTIONAL){
        float open=crown_lit(dot(hillside,mat3(INV_VIEW_MATRIX)*LIGHT));
        seen=shade.y<0.?ATTENUATION*open:mix(ATTENUATION,open,unshaded);
    }
#ifdef CLOSED_CROWNS
    vec3 normal=crown_normal;
#else
    vec3 normal=NORMAL;
#endif
    float lit=clamp(dot(normal,LIGHT),0.,1.);
    float facing=clamp(dot(normal,VIEW),1e-4,1.);
    float half_way=clamp(dot(LIGHT,normalize(VIEW+LIGHT)),0.,1.);
    float bend=2.*half_way*half_way*ROUGHNESS-.5;
    float burley=(1.+bend*pow(max(0.,1.-facing),5.))*(1.+bend*pow(max(0.,1.-lit),5.));
    lit*=burley*seen;
#ifdef CLOSED_CROWNS
    // The shade of the neighbours is in the light of the stand already.
    if(LIGHT_IS_DIRECTIONAL)lit=dot(crown_share,vec2(lit,stand.w));
#endif
    DIFFUSE_LIGHT+=LIGHT_COLOR*lit/PI;
}
