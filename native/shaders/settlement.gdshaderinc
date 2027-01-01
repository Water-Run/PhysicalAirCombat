// SPDX-License-Identifier: GPL-3.0-or-later
// WorldCover fractions distinguish neighbourhood context, never the
// identity or age of an individual building. The same material families
// apply to traced footprints and estimated infill.
uniform sampler2D settlement_map : hint_default_black,filter_linear_mipmap,repeat_disable;
uniform vec2 district_base;
uniform vec2 district_patch;
uniform vec2 metres_per_degree;
uniform bool known_region=false;
// Focal length controls detail, never the optical path through the air.
uniform float lens_scale=1.;
uniform float map_height=0.;

float city_transmission(float d,float vertical,float extinction_,float camera_y){
    // Same effective column as the ground. The eye may be displaced
    // from the tangent origin, e.g. while reviewing a fixed camera.
    float high=max(0.,map_height+camera_y+.45*vertical);
    return exp(-d*extinction_*exp(-high*.000155));
}

vec3 settlement(vec2 plane){
    if(!known_region)return vec3(.54,0.,0.);
    vec2 grid=district_patch+plane*vec2(1.,-1.)/metres_per_degree;
    vec2 coords=district_base+grid;
    vec4 screen_area=textureLod(settlement_map,vec2(grid.x,3.-grid.y)/3.,0.);
    // Blend instead of cutting at a city or county boundary. The
    // mainland terracotta palette also covers Kinmen and the Penghu strait.
    float island=smoothstep(119.2,120.23,coords.x)*(1.-smoothstep(25.32,25.54,coords.y));
    float red=(1.-smoothstep(25.05,25.94,coords.y))*(.46+.54*smoothstep(116.6,117.9,coords.x));
    return vec3(screen_area.a,red,island);
}

vec3 village_roof(vec2 metres,float stable_value,vec3 region,float pitched){
    float distance_aa=max(fwidth(metres.x),fwidth(metres.y));
    float close=1.-smoothstep(.054,.57,distance_aa);
    float red=smoothstep(.61,.69,region.y*.53+stable_value*.72+region.z*.08);
    float intensity=.77+.32*stable_value;
    vec3 tile=mix(vec3(.105,.102,.101),vec3(.437,.091,.033),red);
    vec3 slab=mix(vec3(.272,.27,.245),vec3(.367,.353,.321),stable_value);
    if(region.z>.55 && stable_value<.34)slab=mix(vec3(.092,.216,.25),vec3(.33,.34,.33),stable_value*3.);
    vec3 base=mix(slab,tile,pitched);
    vec2 scale=metres/vec2(.213,.374);
    float ridge=sin(scale.x*6.28318);
    float course=step(.86,fract(scale.y));
    return base*intensity*(1.+close*mix(.04,.19,pitched)*(ridge-.82*course));
}

vec3 courtyard_wall(vec2 p,float width,float height,float stable_value,vec3 area,out float glass){
    float columns=clamp(floor(width/3.48+.5),2.,10.);
    float floors=max(1.,floor(height/3.27+.36));
    vec2 grid=p/vec2(width/columns,height/floors);
    vec2 cell=fract(grid)-.5;
    vec2 aa=clamp(fwidth(grid)*.55,vec2(.001),vec2(1.));
    float fine=1.-smoothstep(.124,.74,max(aa.x,aa.y));
    float first=1.-smoothstep(.9,1.,grid.y);
    float last=step(floors,grid.y);
    float entry=first*(1.-step(.5,abs(floor(grid.x)-floor(columns*.5))));
    float edge=1.-smoothstep(.0,.19,min(p.x,width-p.x));
    vec3 plaster=mix(vec3(.533,.51,.449),vec3(.469,.491,.487),stable_value);
    vec3 ceramic=mix(vec3(.22,.164,.106),vec3(.346,.119,.068),area.y);
    float trim=step(.594,stable_value);
    float belt=1.-smoothstep(.02,.059+aa.y,abs(cell.y+.439));
    float door=estate_rect(cell-vec2(.0,-.11),vec2(.375,.397),aa);
    float pane=estate_rect(cell-vec2(.0,.038),vec2(.258,.236),aa);
    float frame=estate_rect(cell-vec2(.0,.038),vec2(.287,.265),aa);
    float mullion=estate_rect(cell,vec2(.014,.291),aa);
    float rainhood=estate_rect(cell-vec2(.0,.32),vec2(.35,.025),aa);
    glass=mix(.232,mix(pane*(1.-mullion),door,entry),fine)*(1.-last);
    vec3 paint=mix(plaster,ceramic,.33*trim);
    paint=mix(paint,ceramic,(.19+trim*.33)*belt*fine);
    paint=mix(paint,ceramic,.52*(frame-pane)*fine);
    paint*=1.-(.34*rainhood+.18*edge)*fine;
    paint*=.61+.39*smoothstep(.0,.47,p.y);
    paint*=1.-.19*smoothstep(.93,1.,p.y/height);
    return paint;
}
