// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
uniform sampler2D atlas:filter_linear,repeat_disable;
uniform vec2 center;
uniform vec2 extent;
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
    if(any(lessThan(uv,vec2(0.)))||any(greaterThan(uv,vec2(1.))))result=vec3(.013,.02,.032);
    COLOR=vec4(result,1.);
}
