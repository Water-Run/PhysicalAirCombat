// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode diffuse_burley,specular_schlick_ggx;
uniform sampler2D grain : repeat_enable,filter_linear_mipmap;
uniform vec3 haze=vec3(.54,.68,.75);
#include "res://shaders/air.gdshaderinc"
#include "res://shaders/surface_light.gdshaderinc"
uniform float extinction=.000025;
uniform float night=0.;
uniform float wet=0.;
uniform float fade_start=13000.;
uniform float fade_end=22400.;
uniform float zoom_reach=0.;
uniform float ridge_range=1.e8;
uniform float convergence;
uniform sampler2D lot_height : filter_linear,repeat_disable;
uniform float datum;
varying vec3 dimensions;
varying vec3 local;
varying vec3 axis;
varying float style;
#include "res://shaders/residential.gdshaderinc"
#include "res://shaders/settlement.gdshaderinc"
#include "res://shaders/works.gdshaderinc"
varying flat vec3 neighbourhood;
varying flat float low_home;
varying flat float ridge_height;
varying flat float works;
varying flat vec3 works_wall;
varying flat vec3 works_roof;
varying flat float works_mill;



float frame_edge(vec2 p,vec2 width) {
    vec2 delta=max(fwidth(p)*.55,vec2(.0017));
    vec2 v=1.-smoothstep(width-delta,width+delta,abs(fract(p)-.5));
    return v.x*v.y;
}

void vertex() {
    dimensions=max(vec3(.001),INSTANCE_CUSTOM.rgb);
    axis=NORMAL;
    // The roof and its host share the same LOD displacement. Style
    // -1 is reserved for housing rows. Old positive codes remain valid.
    float material_or_height=INSTANCE_CUSTOM.a;
    bool rooftop=material_or_height< -34.;
    style=rooftop?5.:material_or_height;
    works=float(style>2.1 && style<2.4);
    if(works>.5){
        // Per building and flat, so no distance or page changes the colour.
        works_wall=works_wall_colour(COLOR.a);
        works_roof=works_roof_colour(COLOR.a);
        works_mill=step(.45,works_hash(COLOR.a,3.));
    }
    float host_height=rooftop?-material_or_height:dimensions.y;
    neighbourhood=settlement(MODEL_MATRIX[3].xz);
    float h=dimensions.y-3.2;
    float finish=COLOR.a;
    float county=1.-smoothstep(.23,.58,neighbourhood.x);
    low_home=float(style>=0. && style<.5 && h>2.8 && h<19. && dimensions.x<41. && dimensions.z<32.);
    float share=(.38+.39*county+.17*neighbourhood.y)*(1.-.62*neighbourhood.z);
    float gable=low_home*step(finish,share);
    ridge_height=gable*min(min(.22*dimensions.z,2.67),.247*h);
    float slant=length(MODEL_MATRIX[3].xyz-MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
    float ridge_detail=1.-smoothstep(.66*ridge_range,ridge_range,slant);
    // Keep the mean roof height as its ridge becomes subpixel. Both
    // meshes now have exactly the same edge vertices at the handover.
    VERTEX.y-=step(.499,VERTEX.y)*mix(.5,abs(VERTEX.z)*2.,ridge_detail)*ridge_height/dimensions.y;
    // Reuse the buried bottom face for the lot. Sample the terrain at
    // each corner. A shallow skirt outside the foundation meets the
    // door without a separate object or a vertical collision obstacle.
    bool plot=axis.y<-.49 && style<1.5 && known_region;
    if(plot){
        float front=low_home>.5?3.8:5.1;
        VERTEX.x*=-1.-(4.8+finish*2.6)/dimensions.x;
        VERTEX.z*=1.+(3.1+front)/dimensions.z;
        VERTEX.z+=(front-3.1)*.5/dimensions.z;
        NORMAL=vec3(0.,1.,0.);
    }
    local=(VERTEX+vec3(.5))*dimensions;
    vec3 world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
    float shift=world.x*world.z*convergence;
    world.x+=shift;
    // All corners, including the transformed bottom face and rooftop
    // plant, use the observer's distance to this one building. Origin
    // rebases must not bury its lot or change its silhouette.
    vec2 centre=MODEL_MATRIX[3].xz;
    centre.x+=centre.x*centre.y*convergence;
    float d=length(centre-MAIN_CAM_INV_VIEW_MATRIX[3].xz);
    float dy=0.;
    if(plot){
        vec2 coord=district_patch+world.xz*vec2(1.,-1.)/metres_per_degree;
        float floor_m=textureLod(lot_height,(coord*900.+.5)/2701.,0.).r;
        float bias=.047+finish*.018+min(.24,d*.00005);
        dy=floor_m-datum+bias-1.5*smoothstep(1610.,2350.,d)-world.y;
    }
    RECEIVE(world.xz,world.y+dy+air_origin.z)
    float extra=zoom_reach*(1.-smoothstep(.20,1.,lens_scale));
    float drop=smoothstep(fade_start+.79*extra,fade_end+extra,d);
    dy-=dot(world.xz,world.xz)/12742000.+drop*(host_height+8.);
    // City batches are upright yawed boxes, with different horizontal
    // scales per district. Invert the two displacements, not a translated
    // 4x4 position for every vertex (precision matters on narrow rooftops).
    if(known_region){
        float det=MODEL_MATRIX[0].x*MODEL_MATRIX[2].z-MODEL_MATRIX[2].x*MODEL_MATRIX[0].z;
        VERTEX.xz+=vec2(MODEL_MATRIX[2].z,-MODEL_MATRIX[0].z)*(shift/det);
        VERTEX.y+=dy/MODEL_MATRIX[1].y;
    }else{
        VERTEX+=mat3(inverse(MODEL_MATRIX))*vec3(shift,dy,0.);
    }
}

void fragment() {
    vec3 c=pow(max(vec3(0.),COLOR.rgb),vec3(2.2));
    bool roof=axis.y>.49;
    vec2 metres=roof?local.xz:vec2(abs(axis.x)>.45?local.z:local.x,local.y);
    vec4 grime=texture(grain,metres/19.3);
    float d=length(VERTEX);
    float fine=1.-smoothstep(245.,1490.,d*lens_scale);
    float pane=0.;
    vec2 module=vec2(0.);
    vec2 extent=vec2(3.,3.);
    float tenancy=0.;
    vec3 light=vec3(0.);
    float rough=.747;
    float metal=.094;
    // Infill style 1 contains both large offices and apartment slabs.
    // The dimensions never change as the world origin is rebased.
    float finish=COLOR.a;
    bool homes=style<.5 || (style<1.5 && dimensions.y>17. && finish<.76 && dimensions.z<26.);
    bool paved=axis.y<-.49 && style<1.5 && known_region;
    if(paved){
        vec2 offset=abs(local.xz-dimensions.xz*.5)-dimensions.xz*.5;
        float beyond=max(offset.x,offset.y);
        vec2 outside=vec2(2.4+1.3*finish,(local.z<0.?3.1:(low_home>.5?3.8:5.1)))-offset;
        float border=min(outside.x,outside.y);
        vec2 path=local.xz;
        vec4 speckle=texture(grain,path/13.);
        float slabs=frame_edge(path*vec2(1.61,1.27),vec2(.48));
        float joint=frame_edge(path*vec2(.3,.31),vec2(.496));
        float grass=step(.54,finish)*smoothstep(.12,.43,border)*(1.-smoothstep(1.46,1.68,border));
        float entry=1.-smoothstep(1.41,1.73,abs(local.x-dimensions.x*.5));
        grass*=1.-entry*step(dimensions.z,local.z);
        vec3 pavers=mix(vec3(.148,.137,.117),vec3(.231,.223,.211),finish);
        pavers*=.79+.15*slabs+.06*joint;
        pavers=mix(pavers,vec3(.303,.28,.24),.69*(1.-smoothstep(.045,.17,border)));
        c=mix(pavers,vec3(.065,.118,.039),grass);
        c*=.66+.64*speckle.g;
        c*=.42+.58*smoothstep(.0,2.1,beyond);
        rough=.924;
        metal=.0;
    }else if(style>5.5){
        if(style<6.5){
            // Reflective edge panels on tunnel piers and retaining wings.
            bool upright=dimensions.y>dimensions.z;
            float bands=step(.5,fract((metres.x+metres.y)*1.45));
            vec3 stripe=mix(vec3(.038,.036,.033),vec3(.83,.57,.09),bands);
            c=mix(vec3(.31,.297,.267),stripe,(!roof && upright && local.y<3.7)?fine:0.);
        }else if(style<7.5){
            c=mix(vec3(.38,.36,.32),vec3(.86,.54,.08),step(.42,abs(local.z/dimensions.z-.5)));
        }else{
            c=roof?vec3(.078,.213,.267):vec3(.20,.265,.285);
            metal=.47;
            light=vec3(.96,.82,.62)*night*step(.2,dimensions.z)*(roof?0.:.60);
        }
    }else if(works>.5){
        if(roof){
            c=works_roof_surface(works_roof,metres,dimensions.xz);
        }else{
            float width=abs(axis.x)>.45?dimensions.z:dimensions.x;
            c=works_facade(works_wall,metres-vec2(0.,3.2),width,dimensions.y-3.2,
                works_mill,abs(axis.z)>.45?1.:0.,finish,pane);
        }
        rough=.66;
        // Painted sheet and render are not bare metal.
        metal=.03;
    }else if(roof){
        vec2 pat=metres/vec2(.613,8.414);
        float rib=1.-frame_edge(pat,vec2(.451,.489));
        c*=1.-rib*.23*fine;
        if(homes)c=estate_roof(metres,dimensions.xz,finish);
        if(low_home>.5){
            float pitched=step(.05,ridge_height);
            c=village_roof(metres,finish,neighbourhood,pitched);
            float ridge=1.-smoothstep(.07,.16+fwidth(local.z),abs(local.z-.5*dimensions.z));
            c*=1.+ridge*pitched*.42;
            if(pitched>.5){
                vec3 n=normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
                NORMAL=dot(n,VIEW)<0.?-n:n;
            }
        }
    }else if(low_home>.5){
        float width=abs(axis.x)>.45?dimensions.z:dimensions.x;
        float level=max(2.1,dimensions.y-3.2-ridge_height);
        vec2 facade=metres-vec2(0.,3.2);
        c=courtyard_wall(facade,width,level,finish,neighbourhood,pane);
        extent=vec2(width/clamp(floor(width/3.48+.5),2.,10.),level/max(1.,floor(level/3.27+.36)));
        vec2 cell=facade/extent;
        module=cell;
        float chance=room_seed(floor(cell),finish);
        float sharpness=1.-smoothstep(.32,1.04,max(fwidth(cell.x),fwidth(cell.y)));
        light=vec3(1.,.478,.215)*pane*room_light(night,chance,sharpness,.25*room_use.x,facade,finish)*.185;
    }else if(homes){
        float width=abs(axis.x)>.45?dimensions.z:dimensions.x;
        float h=max(3.,dimensions.y-3.2);
        float bay=width/max(1.,floor(width/3.31+.5));
        float storey=h/max(1.,floor(h/3.14+.5));
        vec2 facade=metres-vec2(0.,3.2);
        vec2 room=facade/vec2(bay,storey);
        extent=vec2(bay,storey);
        module=room;
        float chance=room_seed(floor(room),finish);
        float room_detail=1.-smoothstep(.32,1.07,max(fwidth(room.x),fwidth(room.y)));
        c=estate_wall(facade,finish,bay,storey,mix(.56,chance,room_detail),pane);
        if(style<-.5){
            // HP01 rows share one orientation and palette. The narrow
            // ends carry fewer windows; adjacent homes are independent.
            float end_wall=step(.45,abs(axis.x));
            float top=1.-smoothstep(.09,.32,h-facade.y);
            float side_clearance=min(metres.x,width-metres.x);
            float return_wall=(1.-smoothstep(.24,.91,side_clearance))*fine;
            float lower=1.-smoothstep(2.63,3.66,facade.y);
            vec3 facing=mix(vec3(.62,.33,.19),vec3(.21,.275,.30),smoothstep(.29,.64,finish));
            float core=1.-smoothstep(.047,.089+fwidth(room.x)*.16,abs(fract(room.x*.25)-.5));
            float stripe=clamp(.56*core+.52*lower+.66*return_wall,0.,1.);
            c=mix(c*.81+vec3(.065,.062,.046),facing,stripe);
            c*=1.-.19*top;
            pane*=1.-.68*end_wall;
        }
        float band=step(.68,fract(metres.x/max(2.9,bay*3.)));
        float terracotta=(1.-smoothstep(.27,.79,neighbourhood.x))*(.24+.46*band);
        c=mix(c,c*vec3(1.09,.72,.59),terracotta*fine);
        light=mix(vec3(1.,.429,.177),vec3(.58,.814,1.),mix(.269,smoothstep(.855,.98,chance),room_detail))*
            pane*room_light(night,chance,room_detail,.348*room_use.x,facade,finish)*.182;
    }else if(style<1.5){
        float width=abs(axis.x)>.45?dimensions.z:dimensions.x;
        float span=width/max(1.,floor(width/1.71+.5));
        vec2 grid=(metres-vec2(0.,3.2))/vec2(span,3.67);
        module=vec2(grid.x*.5,grid.y);
        extent=vec2(2.*span,3.67);
        tenancy=1.;
        float floor_strip=frame_edge(grid,vec2(.5,.353));
        float post=frame_edge(grid,vec2(.468,.49));
        float leg=1.-smoothstep(.24,.62,min(metres.x,width-metres.x));
        float sill=1.-smoothstep(.51,1.2,dimensions.y-metres.y);
        float mask=max(leg,sill);
        c=mix(c*.53,vec3(.457,.467,.451),mask);
        float detail=1.-smoothstep(.26,1.01,max(fwidth(grid.x),fwidth(grid.y)));
        pane=mix(.65,post*floor_strip,detail)*(1.-mask);
        float office=room_seed(floor(grid*vec2(.33,1.)),finish);
        light=mix(vec3(.68,.859,1.),vec3(1.,.773,.532),finish)*pane*
              room_light(night,office,detail,.259*room_use.y,metres,finish)*.132;
        metal=.282;
    }else if(style<2.5){
        c*=.784+.216*frame_edge(metres/vec2(.296,3.15),vec2(.447,.469));
        pane=frame_edge(metres/vec2(2.153,2.738),vec2(.43,.196))*
             smoothstep(.62,.73,local.y/dimensions.y);
        metal=.327;
    }else if(style<3.5){
        c*=.62+.38*frame_edge(metres/vec2(5.83,.336),vec2(.493,.43));
        metal=.29;
    }else if(style<4.5){
        pane=frame_edge(metres/vec2(1.52,dimensions.y),vec2(.46,.433));
        light=night*pane*vec3(.61,.417,.239);
    }
    c*=.86+.195*grime.r+.048*(grime.a-.5)*fine;
    float sky=clamp(dot(normalize(mat3(INV_VIEW_MATRIX)*VIEW),vec3(0.,-1.,0.)),0.,1.);
    vec3 glass_colour=mix(vec3(.025,.054,.074),vec3(.095,.187,.271),sky);
    if(tenancy>.5 && style>.5 && style<1.5){
        vec3 tint=mix(vec3(.058,.156,.148),vec3(.086,.13,.188),smoothstep(.2,.68,finish));
        tint=mix(tint,vec3(.152,.15,.146),smoothstep(.77,.95,finish));
        glass_colour=mix(glass_colour,tint*(.68+.89*sky),.753);
    }
    c=mix(c,glass_colour,pane);
    if(!roof && !paved && style<1.5){
        if((axis.x<-.45)||(axis.z>.45))module.x=-module.x;
        room_section(c,light,module,extent,VIEW,NORMAL,VIEW_MATRIX[1].xyz,finish,tenancy,pane,length(VERTEX));
    }
    float ao=paved?1.:smoothstep(.0,min(dimensions.y,5.1),local.y);
    float trans=city_transmission(d,(mat3(INV_VIEW_MATRIX)*VERTEX).y,extinction,INV_VIEW_MATRIX[3].y);
    ALBEDO=c*trans*mix(.62,1.,ao);
    AO=.45+.55*ao;
    METALLIC=mix(metal,.041,pane);
    ROUGHNESS=mix(clamp(rough-.22*wet+.094*(grime.g-.5),.14,.985),.145+.093*grime.g,pane);
    SPECULAR=.36+.22*pane;
    float lobby=(1.-smoothstep(.0,6.,metres.y))*float(!roof);
    vec3 city=mix(vec3(.96,.548,.273),vec3(.53,.695,.94),grime.r);
    float room=style<1.5?.76:.44;
    vec3 indirect=city*night*room*block_spill(length(VERTEX),lobby)*(.65+.69*grime.g);
    if(roof)indirect*=.57;
    if(paved)indirect*=.29;
    EMISSION=(light*1.81+indirect)*trans+airlight(haze,normalize(mat3(INV_VIEW_MATRIX)*VERTEX),extinction)*(1.-trans);
    SURFACE_LIGHT;
}
