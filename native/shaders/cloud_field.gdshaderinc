// SPDX-License-Identifier: GPL-3.0-or-later
// Map and view integrate the same wind-advected field.
float density(vec3 point,bool detail){
    float h=(point.y-cloud_floor)/(cloud_top-cloud_floor);
    if(h<0. || h>1.)return 0.;
    vec2 uv=weather_uv+point.xz/65536.;
    vec2 coverage=textureLod(climate,uv,0.).rg;
    float field=mix(coverage.r,textureLod(climate,uv*2.51+.176,0.).g,.34);
    float cover=smoothstep(.562-cloud_cover*.446,.876-cloud_cover*.421,field);
    if(cover<.009)return 0.;
    float tall=smoothstep(.47,.82,coverage.g*.66+field*.34);
    float top=clamp(.256+cover*.558+tall*.294,.25,.999);
    float layer=smoothstep(.0,.086,h)*(1.-smoothstep(.32*top,top,h));
    vec3 p=vec3(uv.x,point.y/65536.,uv.y)*8.89;
    p.xz+=vec2(.139,-.11)*h;
    vec4 n=textureLod(volume,p,0.);
    float broad=n.r*.658+n.g*.526+.62*cover-.779;
    broad-=(1.-layer)*.528;
    if(broad<.012)return 0.;
    if(detail){
        vec3 curl=(n.gbr-.49)*.231;
        vec4 cells=textureLod(volume,p*3.61+curl+vec3(clock_s*.00074,0.,0.),0.);
        float texture_=cells.g*.65+cells.b*.246+cells.a*.104;
        broad-=.214*(1.-texture_)*(1.-smoothstep(.13,.58,broad));
        broad+=(cells.r-.54)*.082;
        if(quality>1.5 && broad>0. && broad<.33)
            broad+=.085*(textureLod(volume,p*12.74+curl,0.).g-.58);
    }
    return max(0.,min(1.,broad*2.62))*layer*cover;
}
