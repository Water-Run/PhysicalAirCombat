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
