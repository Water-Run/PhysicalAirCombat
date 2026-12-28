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
        if(style<.5 && min(dimensions.x,dimensions.z)>14.) {
            vec2 room=(metres-.5*dimensions.xz);
            float inner=frame_edge(room/vec2(7.413,8.367),vec2(.34,.39));
            c*=.81+.23*inner;
        }
    } else if(style<.5) {
        vec2 grid=vec2(metres.x/3.19,metres.y/3.18);
        pane=frame_edge(grid,vec2(.292,.275))*smoothstep(2.54,4.2,metres.y);
        float mullion=frame_edge(grid*vec2(2.,1.),vec2(.465,.499));
        pane*=mix(.94,mullion,fine);
        float ac=frame_edge(grid+vec2(.38,-.194),vec2(.107,.087));
        c=mix(c,c*1.24+vec3(.024),ac);
        c*=.922+.082*frame_edge(grid+vec2(.0,.1),vec2(.468,.433));
        float chance=textureLod(grain,fract(floor(grid)/512.+dimensions.xy*.00349),0.).a;
        light=mix(vec3(1.,.468,.164),vec3(.531,.813,1.),grime.r)*night*pane*
              smoothstep(.604,.8,chance)*(.24+chance*.89);
    }else if(style<1.5){
        vec2 pane_grid=metres/vec2(3.45,7.18);
        float post=frame_edge(pane_grid,vec2(.484,.47));
        c*=.75+.25*post;
        pane=frame_edge(pane_grid,vec2(.442,.36))*smoothstep(.11,.19,metres.y/dimensions.y);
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
    ALBEDO=c*trans*mix(.62,1.,ao);
    AO=.45+.55*ao;
    METALLIC=mix(metal,.041,pane);
    ROUGHNESS=mix(clamp(rough-.22*wet+.094*(grime.g-.5),.14,.985),.145+.093*grime.g,pane);
    SPECULAR=.36+.22*pane;
    float distant=smoothstep(310.,3900.,length(VERTEX));
    float lobby=(1.-smoothstep(.0,6.,metres.y))*float(!roof);
    vec3 city=mix(vec3(.96,.548,.273),vec3(.53,.695,.94),grime.r);
    float room=style<1.5?.76:.44;
    vec3 indirect=city*night*room*(.028+.093*distant+.073*lobby)*(.65+.69*grime.g);
    if(roof)indirect*=.57;
    EMISSION=(light*1.81+indirect)*trans+haze*(1.-trans);
}
