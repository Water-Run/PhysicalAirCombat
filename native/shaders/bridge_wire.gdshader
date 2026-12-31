// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode world_vertex_coords, unshaded, cull_disabled, depth_draw_never;
uniform float convergence;
uniform float night;
uniform float extinction;
uniform vec3 haze;
#include "res://shaders/air.gdshaderinc"
varying flat float finish;
varying flat float beacon;
varying float coverage;
varying float height;
void vertex(){
    VERTEX.x+=VERTEX.x*VERTEX.z*convergence;
    height=VERTEX.y-MODEL_MATRIX[3].y;
    VERTEX.y-=dot(VERTEX.xz,VERTEX.xz)/12742000.;
    vec3 ray=VERTEX-CAMERA_POSITION_WORLD;
    float pixel=max(.001,2.*length(ray)/(VIEWPORT_SIZE.y*abs(PROJECTION_MATRIX[1][1])));
    finish=UV2.x;
    beacon=float(UV2.y<0.);
    float width=abs(UV2.y);
    if(beacon>.5){
        float visible=max(1.74*width,1.02*pixel);
        VERTEX+=(INV_VIEW_MATRIX[0].xyz*UV.x+INV_VIEW_MATRIX[1].xyz*UV.y)*visible;
        coverage=min(1.,2.1*width/visible);
    }else{
        vec3 cross_ray=cross(ray,NORMAL);
        float visible=max(pixel*1.08,width);
        VERTEX+=cross_ray/max(length(cross_ray),.01)*UV.x*visible*.5;
        coverage=width/visible;
    }
}
void fragment(){
    float d=length(VERTEX);
    float trans=exp(-d*extinction*exp(-max(0.,height-.55*(INV_VIEW_MATRIX*vec4(VERTEX,1.)).y)*.000155));
    vec3 ray=normalize(mat3(INV_VIEW_MATRIX)*VERTEX);
    vec3 air=airlight(haze,ray,extinction);
    vec3 amber=vec3(1.,.52,.144);
    vec3 blue=vec3(.181,.539,1.);
    vec3 red=vec3(1.,.082,.022);
    if(beacon>.5){
        vec3 tone=finish<.5?amber:(finish>1.5?blue:red);
        if(finish>2.5)tone=vec3(1.,.195,.044);
        float r=dot(UV,UV);
        float glow=exp(-r*5.)+.187*exp(-r*2.);
        float brightness=night;
        if(finish>.5 && finish<1.5)brightness=.54+.46*night;
        ALBEDO=tone*4.6;
        ALPHA=min(1.,coverage*glow)*brightness*trans;
    }else{
        vec3 body=vec3(.572,.58,.589);
        vec3 lamp=vec3(.08,.085,.093);
        if(finish<.5){
            body=vec3(.267,.295,.311);
            lamp=vec3(.044,.046,.052);
        }else if(finish>9.5){
            body=vec3(.023,.055,.013);
            lamp=vec3(.003,.006,.002);
        }else if(finish>8.5){
            body=vec3(.706,.046,.012);
            lamp=vec3(1.86,.091,.018);
        }else if(finish>7.5){
            body=vec3(.037,.058,.069);
            lamp=vec3(.009,.015,.019);
        }else if(finish>6.5){
            body=vec3(.217,.031,.008);
            lamp=vec3(.111,.035,.008);
        }else if(finish>4.5){
            body=vec3(.672,.062,.022);
            lamp=red*.491;
        }else if(finish>3.5){
            body=vec3(.723,.326,.074);
            lamp=amber*.39;
        }else if(finish>2.5){
            lamp=amber*.92;
        }else if(finish>1.5){
            lamp=blue*1.18;
        }
        ALBEDO=mix(air,mix(body,lamp,night),trans);
        ALPHA=coverage*(1.-smoothstep(18500.,24300.,d));
    }
}
