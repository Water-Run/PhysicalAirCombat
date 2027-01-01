// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform float convergence;
uniform float night;
uniform float extinction;
uniform vec3 haze;
#include "res://shaders/air.gdshaderinc"
#include "res://shaders/surface_light.gdshaderinc"
varying flat float paint;
varying float elevation;
void vertex(){
    VERTEX.x+=VERTEX.x*VERTEX.z*convergence;
    elevation=VERTEX.y-MODEL_MATRIX[3].y;
    RECEIVE(VERTEX.xz,VERTEX.y+air_origin.z)
    VERTEX.y-=dot(VERTEX.xz,VERTEX.xz)/12742000.;
    paint=UV2.x;
}
void fragment(){
    float d=length(VERTEX);
    float trans=exp(-d*extinction*exp(-max(0.,elevation-.55*(INV_VIEW_MATRIX*vec4(VERTEX,1.)).y)*.000155));
    vec3 ray=normalize(mat3(INV_VIEW_MATRIX)*VERTEX);
    vec3 air=airlight(haze,ray,extinction);
    float seam=1.-smoothstep(.008,.029,abs(fract(elevation/3.42)-.5));
    float detail=1.-smoothstep(80.,830.,d);
    bool steel=paint>4.5;
    bool truss=paint>5.5;
    vec3 base=truss?vec3(.241,.273,.285):(steel?vec3(.579,.049,.017):vec3(.531,.553,.565));
    base*=1.-detail*(seam*.116+sin(5.71*UV.x+.77*sin(UV.y))*.023);
    float flood=.081+.072*pow(max(.5+.5*cos(elevation*.152),0.),2.);
    vec3 light=truss?vec3(.252,.261,.278):(steel?vec3(1.,.121,.036):vec3(.77,.797,.904));
    ALBEDO=base*trans;
    METALLIC=steel?.39:.062;
    ROUGHNESS=steel?.569:.773;
    EMISSION=air*(1.-trans)+light*flood*trans*night;
    if(paint>6.5){
        // County crossings use lacquered posts, grey tiled roofs and
        // a precast stone walkway. The highlights follow the local face.
        bool wood=paint<7.5;
        bool tile_roof=paint>7.5 && paint<8.5;
        float ribs=sin(26.18*UV.x)*cos(.56*UV.y);
        float band=1.-smoothstep(.055,.11,abs(fract(4.1*UV.y)-.5));
        float close_up=1.-smoothstep(100.,368.,d);
        float grain=.5+.5*sin(152.*UV.x+1.17*cos(UV.y*2.3));
        if(wood){
            base=vec3(.217,.036,.014)*(.89+.19*close_up*grain);
            light=vec3(.163,.049,.014);
        }else if(tile_roof){
            base=vec3(.047,.064,.08)*(1.+close_up*(ribs*.27-band*.17));
            light=vec3(.012,.013,.016);
        }else{
            base=vec3(.37,.355,.321)*(1.-.053*grain*close_up);
            light=vec3(.03,.023,.016);
        }
        if(paint>15.5){
            vec2 grid=fract(UV/vec2(1.49,2.54));
            float mortar=smoothstep(.43,.49,max(abs(grid.x-.5),abs(grid.y-.5)));
            base=vec3(.311,.293,.262)*(1.-.19*mortar*detail+.045*grain);
            light=vec3(.022,.015,.012);
        }else if(paint>14.5){
            base=vec3(.318,.039,.019)*(1.-.082*grain);
            light=vec3(.126,.018,.004);
        }else if(paint>13.5){
            base=vec3(.227,.232,.234);
            light=vec3(.193,.136,.071);
        }else if(paint>12.5){
            base=vec3(.739,.649,.451)*(1.-.035*grain-.046*seam);
            light=vec3(.492,.381,.184)*(.61+.39*cos(elevation*.094));
        }else if(paint>11.5){
            base=vec3(.067,.112,.033)*(.75+.29*grain);
            light=vec3(.006,.01,.003);
        }else if(paint>10.5){
            base=vec3(.114,.119,.124);
            light=vec3(.015,.014,.012);
        }else if(paint>9.5){
            float stripe=step(.5,fract((UV.x+.75*UV.y)*.47));
            base=mix(vec3(.094,.077,.048),vec3(.746,.438,.082),stripe);
            light=vec3(.041,.017,.005)*(1.+stripe);
        }
        ALBEDO=base*trans;
        METALLIC=.033;
        ROUGHNESS=tile_roof?.517:.78;
        EMISSION=air*(1.-trans)+light*trans*night;
    }
    SURFACE_LIGHT;
}
