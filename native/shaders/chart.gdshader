// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
uniform sampler2D atlas:filter_linear,repeat_disable;
uniform sampler2D relief:filter_linear_mipmap,repeat_disable;
uniform bool has_relief=false;
uniform vec2 center;
uniform vec2 longitude_grid=vec2(115.,10.);
uniform vec2 latitude_grid=vec2(21.,8.);
uniform vec4 chart_clip=vec4(0.,0.,1.,1.);
uniform vec2 extent;
uniform int mode=0;
uniform int weather_mode=0;
uniform sampler2D clouds:filter_linear,repeat_disable;
uniform sampler2D regional:filter_linear_mipmap,repeat_disable;
uniform bool has_region=false;
uniform sampler2D aerial:filter_linear_mipmap,repeat_disable;
uniform sampler2D detail:filter_linear_mipmap,repeat_disable;
uniform vec2 sector=vec2(119.,25.);
uniform bool has_image=false;
uniform sampler2D inset_map:filter_linear_mipmap,repeat_disable;
uniform vec4 inset_bounds=vec4(0.);
void fragment(){
    vec2 uv=center+(UV-.5)*extent;
    float h=texture(atlas,uv).r;
    vec2 e=1./vec2(textureSize(atlas,0));
    float a=texture(atlas,uv+e).r;
    float b=texture(atlas,uv-e).r;
    float is_land=smoothstep(-4.,.04,h);
    if(has_relief){
        float packed_height=texture(relief,uv).r*255.;
        is_land=smoothstep(12.,36.,packed_height);
        float above=max(0.,packed_height-48.)/207.;
        h=4225.*above*above;
    }
    float t=clamp(h/2200.,0.,1.);
    vec3 land=mix(vec3(.074,.186,.165),vec3(.261,.242,.176),sqrt(t));
    land=mix(land,vec3(.5,.534,.49),t*t);
    land*=clamp(.87+(a-b)*.00133,.47,1.43);
    float contour=1.-smoothstep(0.,1.2*max(fwidth(h),.014),abs(mod(h+125.,250.)-125.));
    land+=vec3(.067,.078,.066)*contour*smoothstep(90.,470.,h);
    vec3 water=vec3(.017,.053,.098);
    vec3 result=mix(water,land,is_land);
    if(mode==1){
        // The regional map is north-up. It covers all degree cells,
        // independently of the terrain pages around the tracked aircraft.
        vec2 ll=uv*vec2(longitude_grid.y,latitude_grid.y)+vec2(longitude_grid.x,latitude_grid.x);
        if(has_region)result=texture(regional,vec2(uv.x,1.-uv.y)).rgb;
        float zoom=1.-smoothstep(.0012,.0035,length(fwidth(ll)));
        if(inset_bounds.z>0. || has_image){
            vec2 p=inset_bounds.z>0.?(ll-inset_bounds.xy)/inset_bounds.zw:(ll-sector)/3.;
            if(inset_bounds.z<=0.)p.y=1.-p.y;
            float fade=1.-smoothstep(.413,.499,max(abs(p.x-.5),abs(p.y-.5)));
            vec3 tile=inset_bounds.z>0.?texture(inset_map,p).rgb:texture(aerial,p).rgb;
            float brightness=max(tile.r,max(tile.g,tile.b));
            // Missing or masked sea pixels retain the regional water layer.
            // Also reject the flight renderer's empty ocean page fill.
            float valid=smoothstep(.08,.193,brightness)*smoothstep(.0,.029,distance(tile,vec3(18.,65.,78.)/255.));
            result=mix(result,tile,valid*fade*zoom);
            if(has_image){
                vec2 fz=(ll-vec2(119.17066667,25.91466667))*2.9296875;
                fz.y=1.-fz.y;
                float city=1.-smoothstep(.41,.497,max(abs(fz.x-.5),abs(fz.y-.5)));
                vec3 high=texture(detail,fz).rgb;
                result=mix(result,high,city*zoom*smoothstep(.08,.193,max(high.r,max(high.g,high.b))));
            }
        }
    }else if(mode==5) {
        // A quiet, cool land tint for road and transit colours. Retain
        // coastal detail even with every network switched off.
        vec3 shelf=vec3(.033,.090,.158);
        vec3 land_tint=mix(vec3(.115,.168,.210),vec3(.175,.252,.285),sqrt(t));
        result=mix(shelf,land_tint,is_land);
        result+=vec3(.054,.099,.14)*4.*is_land*(1.-is_land);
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
    if(any(lessThan(uv,chart_clip.xy))||any(greaterThan(uv,chart_clip.zw)))result=vec3(.013,.02,.032);
    COLOR=vec4(result,1.);
}
