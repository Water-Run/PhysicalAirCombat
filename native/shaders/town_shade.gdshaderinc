// SPDX-License-Identifier: GPL-3.0-or-later
// Cast shadows end a few kilometres from the camera. Beyond them a street gets the
// mean sun that the buildings around it leave, or it would lie in full sun from
// afar and darken in one step on the way in. Buildings that stand independently
// leave exp(-L/tan(elevation)), with L the wall area across the sun per area of
// ground, from tools/city_shade.py.
global uniform sampler2D town_walls:filter_linear,repeat_disable;
global uniform vec4 town_at;   // position of the scene origin on that map, and its parts per metre
global uniform vec2 town_fade; // depth at which cast shadows start to fade, and at which they end

float town_sun(vec2 xz,float depth){
    float beyond=smoothstep(town_fade.x,town_fade.y,depth);
    if(beyond<=0.)return 1.;
    float stored=textureLod(town_walls,town_at.xy+xz*town_at.zw,0.).r;
    float walls=4.*stored*stored;
    float up=max(.02,air_lamp.y);
    return mix(1.,exp(-walls*sqrt(max(0.,1.-up*up))/up),beyond);
}

// Low buildings are no longer drawn beyond a few kilometres, higher ones later.
// Then the ground itself has to look like the town on it. Seen at an elevation e,
// boxes that stand independently cover 1 - exp(-F - L/tan(e)) of it, with F their
// roofs per ground. L/F is .93 and 1.49 for the two classes, the mean of the map.
global uniform vec4 town_low;  // distances at which the two classes start to sink and are gone
// Mean of what the houses of shaders/building.gdshader show: roofs by
// village_roof and estate_roof, walls by courtyard_wall with its windows.
vec3 town_region(vec2 xz,float settled){
    // As settlement() of shaders/settlement.gdshaderinc.
    vec2 on_map=town_at.xy+xz*town_at.zw;
    vec2 at=vec2(112.,29.25)+on_map*vec2(13.,-8.);
    float island=smoothstep(119.2,120.23,at.x)*(1.-smoothstep(25.32,25.54,at.y));
    float red=(1.-smoothstep(25.05,25.94,at.y))*(.46+.54*smoothstep(116.6,117.9,at.x));
    return vec3(settled,red,island);
}
vec3 town_roof(vec3 region){
    float pitched=(.38+.39*(1.-smoothstep(.23,.58,region.x))+.17*region.y)*(1.-.62*region.z)*.58;
    float red=clamp(1.-(.65-.53*region.y-.08*region.z)/(.72*max(.3,pitched/.58)),0.,1.);
    vec3 tile=mix(vec3(.105,.102,.101),vec3(.437,.091,.033),red)*.88;
    return mix(vec3(.265,.26,.24),tile,pitched);
}
// 72 of 100 parts of the walls are courtyard houses, .39 with a quarter of glass.
// The rest are offices and flats with more of it, .22.
const vec3 TOWN_WALL=vec3(.345,.335,.31);
// albedo becomes that of ground and town together. Returns the sun on it
// against the sun on open level ground.
float town_cover(vec2 xz,vec2 eye,float look_up,vec3 look,vec3 region,float street,inout vec3 albedo){
    float away=length(xz-eye);
    if(away<town_low.x)return street;
    vec2 stored=textureLod(town_walls,town_at.xy+xz*town_at.zw,0.).gb;
    vec2 walls=4.*stored*stored;
    // A house goes down by its height and 8 m. Half way through its roof is gone.
    walls*=smoothstep(vec2(.25),vec2(.7),smoothstep(town_low.xz,town_low.yw,vec2(away)));
    float side=walls.x+walls.y;
    if(side<.002)return street;
    float top=dot(walls,1./vec2(.93,1.49));
    float across=side*sqrt(max(0.,1.-look_up*look_up))/max(.01,look_up);
    float cover=1.-exp(-top-across);
    float roofs=cover*top/(top+across),faces=cover-roofs;
    // Walls of every bearing, weighted by how much of each the eye sees.
    float up=max(.02,air_lamp.y),flat_sun=sqrt(max(0.,1.-up*up));
    float apart=dot(look.xz,air_lamp.xz)/max(1e-4,length(look.xz)*length(air_lamp.xz));
    float turn=acos(clamp(apart,-1.,1.));
    float shadowed=side*flat_sun/up;
    float wall_sun=.25*((PI-turn)*apart+sin(turn))*flat_sun/up*(1.-exp(-shadowed))/max(1e-3,shadowed);
    vec3 roof=town_roof(region);
    // A wall sees half of the sky, and ground of about .2 in the other half.
    const float HALF_SKY=.6;
    vec3 wall=TOWN_WALL*HALF_SKY;
    vec3 mixed=(1.-cover)*albedo+roofs*roof+faces*wall;
    const vec3 LUMA=vec3(.2126,.7152,.0722);
    float sun=((1.-cover)*dot(albedo,LUMA)*street+roofs*dot(roof,LUMA)+faces*dot(wall,LUMA)*wall_sun/HALF_SKY)/max(1e-4,dot(mixed,LUMA));
    albedo=mixed;
    return sun;
}
