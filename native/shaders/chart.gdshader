// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
uniform sampler2D atlas:filter_linear,repeat_disable;
uniform vec2 center;
uniform vec2 extent;
uniform int mode=0;
uniform int weather_mode=0;
uniform sampler2D clouds:filter_linear,repeat_disable;
uniform sampler2D aerial:filter_linear_mipmap,repeat_disable;
uniform sampler2D detail:filter_linear_mipmap,repeat_disable;
uniform vec2 sector=vec2(119.,25.);
uniform bool has_image=false;
uniform sampler2D inset_map:filter_linear_mipmap,repeat_disable;
uniform vec4 inset_bounds=vec4(0.);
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
    if(mode==1 && inset_bounds.z>0.){
        vec2 ll=uv*vec2(10.,8.)+vec2(115.,21.);
        vec2 local=(ll-inset_bounds.xy)/inset_bounds.zw;
        float border=max(abs(local.x-.5),abs(local.y-.5));
        vec3 base=texture(inset_map,local).rgb;
        // No-data pixels at the coast are black in the reflectance atlas.
        float valid=smoothstep(.035,.19,max(base.r,max(base.g,base.b)));
        float land_cover=smoothstep(-1.,.1,h);
        result=mix(result,base*.83,valid*land_cover*(1.-smoothstep(.43,.5,border)));
    }else if(mode==1 && has_image) {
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
        vec3 cloud=mix(vec3(.195,.32,.45),vec3(.811,.91,1.),clamp(radar.r*.67+radar.g*.48+radar.b*.12,0.,1.));
        if(weather_mode==1){
            vec3 low=mix(vec3(.07,.28,.41),vec3(.08,.68,.71),smoothstep(.0,.31,radar.g));
            vec3 high=mix(vec3(.94,.76,.39),vec3(.94,.31,.19),smoothstep(.60,.97,radar.g));
            result=mix(result,mix(low,high,smoothstep(.31,.6,radar.g)),.88*smoothstep(.0,.19,radar.r));
        }else if(weather_mode==2){
            vec3 weak=mix(vec3(.11,.45,.79),vec3(.07,.68,.42),smoothstep(.0,.23,radar.b));
            vec3 strong=mix(vec3(.98,.72,.21),vec3(.88,.11,.17),smoothstep(.55,.89,radar.b));
            result=mix(result,mix(weak,strong,smoothstep(.23,.56,radar.b)),.84*smoothstep(.0,.055,radar.b));
        }else result=mix(result,cloud,radar.r*.91);
    }
    if(any(lessThan(uv,vec2(0.)))||any(greaterThan(uv,vec2(1.))))result=vec3(.013,.02,.032);
    COLOR=vec4(result,1.);
}
