// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
uniform sampler2D atlas:filter_linear,repeat_disable;
uniform vec2 center;
uniform vec2 extent;
uniform int mode=0;
uniform sampler2D clouds:filter_linear,repeat_disable;
uniform sampler2D aerial:filter_linear_mipmap,repeat_disable;
uniform sampler2D detail:filter_linear_mipmap,repeat_disable;
uniform vec2 sector=vec2(119.,25.);
uniform bool has_image=false;
void fragment(){
    vec2 uv=center+(UV-.5)*extent;
    float h=texture(atlas,uv).r;
    vec2 e=vec2(.00133,.00167);
    float a=texture(atlas,uv+e).r;
    float b=texture(atlas,uv-e).r;
    float t=clamp(h/2200.,0.,1.);
    vec3 land=mix(vec3(.074,.186,.165),vec3(.261,.242,.176),sqrt(t));
    land=mix(land,vec3(.5,.534,.49),t*t);
    land*=clamp(.87+(a-b)*.00133,.47,1.43);
    float contour=1.-smoothstep(0.,1.2*max(fwidth(h),.014),abs(mod(h+125.,250.)-125.));
    land+=vec3(.067,.078,.066)*contour*smoothstep(90.,470.,h);
    vec3 water=vec3(.017,.053,.098);
    vec3 result=mix(water,land,smoothstep(-4.,.04,h));
    if(mode==1 && has_image) {
        vec2 ll=uv*vec2(10.,8.)+vec2(115.,21.);
        vec2 local=(ll-sector)/3.;
        local.y=1.-local.y;
        float border=max(abs(local.x-.5),abs(local.y-.5));
        vec3 photo=texture(aerial,local).rgb;
        vec2 fz=(ll-vec2(119.17066667,25.91466667))*2.9296875;
        fz.y=1.-fz.y;
        float city=1.-smoothstep(.473,.497,max(abs(fz.x-.5),abs(fz.y-.5)));
        photo=mix(photo,texture(detail,fz).rgb,city);
        result=mix(result,photo,1.-smoothstep(.478,.5,border));
    }else if(mode==2) {
        vec3 tint=vec3(.034,.076,.104)+vec3(.053,.086,.092)*smoothstep(0.,400.,h);
        result=tint+.065*contour*smoothstep(5.,774.,h);
        result+=vec3(.121,.162,.177)*(1.-smoothstep(0.,22.,abs(h)));
    }else if(mode==3){
        result=mix(vec3(.031,.089,.13),mix(vec3(.102,.359,.285),vec3(.624,.412,.16),t),smoothstep(.01,25.,h));
        result= mix(result,vec3(.745,.198,.094),smoothstep(1620.,2950.,h)*.78);
        result*=clamp(.851+(a-b)*.00112,.38,1.41);
        result+=.062*contour;
    }
    if(mode==4) {
        vec3 radar=texture(clouds,UV).rgb;
        result=mix(result*.674,vec3(.153,.226,.285),.145);
        vec3 cloud=mix(vec3(.195,.32,.45),vec3(.811,.91,1.),clamp(radar.r*.41+radar.g*.43+radar.b*.38,0.,1.));
        result=mix(result,cloud,radar.r*.954);
    }
    if(any(lessThan(uv,vec2(0.)))||any(greaterThan(uv,vec2(1.))))result=vec3(.013,.02,.032);
    COLOR=vec4(result,1.);
}
