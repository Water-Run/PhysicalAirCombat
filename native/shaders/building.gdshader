// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode diffuse_burley,specular_schlick_ggx;
uniform sampler2D grain : repeat_enable,filter_linear_mipmap;
uniform vec3 haze=vec3(.54,.68,.75);
uniform float extinction=.000025;
uniform float night=0.;
uniform float wet=0.;
uniform float fade_start=13000.;
uniform float fade_end=22400.;
uniform float convergence;
varying vec3 dimensions;
varying vec3 local;
varying vec3 axis;
varying float style;
#include "res://shaders/residential.gdshaderinc"


float frame_edge(vec2 p,vec2 width) {
    vec2 delta=max(fwidth(p)*.55,vec2(.0017));
    vec2 v=1.-smoothstep(width-delta,width+delta,abs(fract(p)-.5));
    return v.x*v.y;
}

void vertex() {
    dimensions=max(vec3(.001),INSTANCE_CUSTOM.rgb);
    local=(VERTEX+vec3(.5))*dimensions;
    axis=NORMAL;
    style=INSTANCE_CUSTOM.a;
    vec3 world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
    world.x+=world.x*world.z*convergence;
    float d=length(world.xz);
    float drop=smoothstep(fade_start,fade_end,d);
    world.y-=dot(world.xz,world.xz)/12742000.+drop*(dimensions.y+8.);
    VERTEX=(inverse(MODEL_MATRIX)*vec4(world,1.)).xyz;
}

void fragment() {
    vec3 c=pow(max(vec3(0.),COLOR.rgb),vec3(2.2));
    bool roof=axis.y>.49;
    vec2 metres=roof?local.xz:vec2(abs(axis.x)>.45?local.z:local.x,local.y);
    vec4 grime=texture(grain,metres/19.3);
    float fine=1.-smoothstep(245.,1490.,length(VERTEX));
    float pane=0.;
    vec3 light=vec3(0.);
    float rough=.747;
    float metal=.094;
    // Infill style 1 contains both large offices and apartment slabs.
    // The dimensions never change as the world origin is rebased.
    float finish=fract(dot(dimensions.xz,vec2(.4357,.639)));
    bool homes=style<.5 || (style<1.5 && dimensions.y>17. && finish<.76 && dimensions.z<26.);
    if(style>5.5){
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
    }else if(roof){
        vec2 pat=metres/vec2(.613,8.414);
        float rib=1.-frame_edge(pat,vec2(.451,.489));
        c*=1.-rib*.23*fine;
        if(homes)c=estate_roof(metres,dimensions.xz,finish);
    }else if(homes){
        float width=abs(axis.x)>.45?dimensions.z:dimensions.x;
        float h=max(3.,dimensions.y-3.2);
        float bay=width/max(1.,floor(width/3.31+.5));
        float storey=h/max(1.,floor(h/3.14+.5));
        vec2 facade=metres-vec2(0.,3.2);
        vec2 room=facade/vec2(bay,storey);
        float chance=room_seed(floor(room),finish);
        c=estate_wall(facade,finish,bay,storey,chance,pane);
        float room_detail=1.-smoothstep(.24,.88,max(fwidth(room.x),fwidth(room.y)));
        light=mix(vec3(1.,.429,.177),vec3(.58,.814,1.),smoothstep(.855,.98,chance))*
            pane*room_light(night,chance,room_detail,.348,facade,finish)*.182;
    }else if(style<1.5){
        float width=abs(axis.x)>.45?dimensions.z:dimensions.x;
        float span=width/max(1.,floor(width/1.71+.5));
        vec2 grid=(metres-vec2(0.,3.2))/vec2(span,3.67);
        float floor_strip=frame_edge(grid,vec2(.5,.353));
        float post=frame_edge(grid,vec2(.468,.49));
        float leg=1.-smoothstep(.24,.62,min(metres.x,width-metres.x));
        float sill=1.-smoothstep(.51,1.2,dimensions.y-metres.y);
        float mask=max(leg,sill);
        c=mix(c*.53,vec3(.457,.467,.451),mask);
        float detail=1.-smoothstep(.19,.77,max(fwidth(grid.x),fwidth(grid.y)));
        pane=mix(.65,post*floor_strip,detail)*(1.-mask);
        float office=room_seed(floor(grid*vec2(.33,1.)),finish);
        light=mix(vec3(.68,.859,1.),vec3(1.,.773,.532),finish)*pane*
              room_light(night,office,detail,.259,metres,finish)*.132;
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
    c=mix(c,mix(vec3(.025,.054,.074),vec3(.095,.187,.271),sky),pane);
    float ao=smoothstep(.0,min(dimensions.y,5.1),local.y);
    float trans=exp(-length(VERTEX)*extinction);
    float visibility=block_visibility(length(VERTEX),night);
    ALBEDO=c*trans*mix(.62,1.,ao)*visibility;
    AO=.45+.55*ao;
    METALLIC=mix(metal,.041,pane);
    ROUGHNESS=mix(clamp(rough-.22*wet+.094*(grime.g-.5),.14,.985),.145+.093*grime.g,pane);
    SPECULAR=.36+.22*pane;
    float lobby=(1.-smoothstep(.0,6.,metres.y))*float(!roof);
    vec3 city=mix(vec3(.96,.548,.273),vec3(.53,.695,.94),grime.r);
    float room=style<1.5?.76:.44;
    vec3 indirect=city*night*room*block_spill(length(VERTEX),lobby)*(.65+.69*grime.g);
    if(roof)indirect*=.57;
    EMISSION=(light*1.81+indirect)*trans*visibility+haze*(1.-trans);
}
