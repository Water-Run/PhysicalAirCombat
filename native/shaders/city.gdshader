// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled,diffuse_burley,specular_schlick_ggx;
uniform sampler2D grain : repeat_enable,filter_linear_mipmap;
uniform vec3 haze;
#include "res://shaders/air.gdshaderinc"
#include "res://shaders/surface_light.gdshaderinc"
uniform float extinction;
uniform float night;
uniform float view_range=21700.;
uniform float convergence;
varying float style;
varying float seed;
varying float up;
varying float drop;
#include "res://shaders/residential.gdshaderinc"
#include "res://shaders/settlement.gdshaderinc"
varying vec3 neighbourhood;

void vertex(){
    vec3 world=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
    float shift=world.x*world.z*convergence;
    VERTEX.x+=shift/MODEL_MATRIX[0].x;
    world.x+=shift;
    neighbourhood=settlement(world.xz);
    RECEIVE(world.xz,world.y+air_origin.z)
    style=UV2.x;
    seed=UV2.y;
    up=step(.53,NORMAL.y);
    drop=smoothstep(view_range*.77,view_range,length(world.xz-MAIN_CAM_INV_VIEW_MATRIX[3].xz));
    VERTEX.y-=dot(world.xz,world.xz)/12742000.+drop*drop*330.;
}
float inside(vec2 uv,vec2 size) {
    vec2 span=max(fwidth(uv)*.45,vec2(.0032));
    vec2 b=1.-smoothstep(size-span,size+span,abs(fract(uv)-.5));
    return b.x*b.y;
}

void fragment(){
    float d=length(VERTEX);
    vec2 grid=UV/vec2(2.67+seed*.924,3.17);
    vec2 uv=fract(grid);
    vec2 tile=floor(grid);
    vec4 stains=texture(grain,UV/14.);
    vec3 color=mix(vec3(.362,.306,.235),vec3(.527,.536,.528),seed);
    float metal=.121;
    float rough=.77;
    float fine=1.-smoothstep(670.,3910.,d*lens_scale);
    vec3 bulb=vec3(0.);
    if(up>.5){
        // The old WL01 triangulator emits top faces in x/z winding.
        // Godot flips back-face normals on double-sided surfaces. Keep
        // the upward direction of a mapped, flat roof under every view.
        NORMAL=normalize(VIEW_MATRIX[1].xyz);
        color=mix(vec3(.133,.137,.127),vec3(.391,.381,.348),seed);
        if(seed<.168)color=vec3(.126,.194,.247);
        if(seed>.804)color=vec3(.304,.125,.077);
        color*=.817+inside(UV/3.81,vec2(.47,.475))*.183;
        if(style<.5){
            float vernacular=1.-smoothstep(.17,.55,neighbourhood.x);
            color=mix(color,village_roof(UV,seed,neighbourhood,1.),vernacular*.89);
        }
    }else{
        float ledge=inside(grid+vec2(.0,.41),vec2(.488,.055));
        float glass=inside(grid,vec2(.309,.303));
        if(style>1.5){
            ledge*=.27;
            color=vec3(.392,.411,.416);
            glass*=smoothstep(2.8,4.,UV.y);
            metal=.33;
        }else if(style>.5){
            glass=inside(grid*vec2(1.7,1.),vec2(.464,.433));
            vec3 cast=mix(vec3(.286,.368,.387),vec3(.438,.354,.279),smoothstep(.11,.78,seed));
            float bay=inside(grid*vec2(.2,1.),vec2(.465,.476));
            float service=inside(grid/vec2(1.,9.),vec2(.5,.045));
            color=cast*(.8+.146*bay-.194*service);
            glass*=1.-service*.724;
            metal=.281;
        }
        float fold=inside(grid*vec2(2.,1.),vec2(.46,.49));
        glass*=mix(.87,fold,fine);
        float occupied=room_seed(tile,seed);
        float room_detail=1.-smoothstep(.32,1.07,max(fwidth(grid.x),fwidth(grid.y)));
        float glass_lighting=mix(.56,occupied,room_detail);
        if(style<.5) {
            color=estate_wall(UV,seed,2.67+seed*.924,3.17,glass_lighting,glass);
            float region=neighbourhood.y*(1.-smoothstep(.18,.76,neighbourhood.x));
            color*=mix(vec3(1.),vec3(1.12,.785,.63),region*seed);
        }
        color*=1.-ledge*.24;
        vec3 pane=mix(vec3(.026,.046,.061),vec3(.107,.148,.196),glass_lighting);
        if(style>.5 && style<1.5){
            float sky=smoothstep(-.25,.53,(mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL)).y);
            vec3 tint=mix(vec3(.06,.151,.159),vec3(.089,.134,.191),smoothstep(.14,.61,seed));
            tint=mix(tint,vec3(.164,.164,.146),smoothstep(.71,.95,seed));
            pane=mix(pane,tint*(.54+.93*sky),.79);
        }
        color=mix(color,pane,glass);
        rough=mix(rough,.139+.086*stains.r,glass);
        metal=mix(metal,.036,glass);
        float lit=room_light(night,occupied,room_detail,style<.5?.348*room_use.x:(style<1.5?.259*room_use.y:.118*room_use.z),UV,seed);
        float tint=mix(.269,smoothstep(.86,.98,occupied),room_detail);
        bulb=glass*mix(vec3(1.,.447,.177),vec3(.618,.734,.963),tint)*lit*.162;
        room_section(color,bulb,grid,vec2(2.67+seed*.924,3.17),VIEW,NORMAL,
                     VIEW_MATRIX[1].xyz,seed,step(.5,style),glass,d);
        color*=.69+.31*smoothstep(-1.,4.1,UV.y);
    }
    color*=.846+.221*stains.r+.085*(stains.a-.5)*fine;
    float transmission=city_transmission(d,(mat3(INV_VIEW_MATRIX)*VERTEX).y,extinction,INV_VIEW_MATRIX[3].y);
    ALBEDO=color*transmission;
    METALLIC=metal;
    ROUGHNESS=rough;
    SPECULAR=.362*transmission;
    vec3 bounce=mix(vec3(.9,.54,.235),vec3(.37,.563,.925),stains.r);
    float skyglow=block_spill(d,(1.-up)*(1.-smoothstep(.0,6.,UV.y)));
    EMISSION=airlight(haze,normalize(mat3(INV_VIEW_MATRIX)*VERTEX),extinction)*(1.-transmission)+transmission*(1.92*bulb+night*bounce*skyglow*(1.-.46*up));
    SURFACE_LIGHT;
}
