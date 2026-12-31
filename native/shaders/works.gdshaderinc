// SPDX-License-Identifier: GPL-3.0-or-later
// Estimated industrial buildings. Colours and shares: docs/scenery30.md.
float works_hash(float seed,float salt) {
    // No trigonometry, whose last digits differ between graphics drivers.
    vec2 q=fract(vec2(seed*173.31+salt*.7548,seed*97.73+salt*.5698));
    q+=dot(q,q.yx+19.19);
    return fract((q.x+q.y)*q.x);
}
// Coverage of a<fract(x)<b over the pixel. A pattern settles on its mean
// before its period shrinks to two pixels, so distant rows do not flicker.
float works_band(float x,float a,float b) {
    float rate=fwidth(x);
    float w=max(1.7*rate,1e-4);
    vec2 t=vec2(x+.5*w,x-.5*w);
    vec2 area=floor(t)*(b-a)+clamp(fract(t)-a,vec2(0.),vec2(b-a));
    return mix((area.x-area.y)/w,b-a,smoothstep(.12,.42,rate));
}
float works_step(float edge,float x) {
    float w=max(1.7*fwidth(x),1e-4);
    return clamp((x-edge)/w+.5,0.,1.);
}
vec3 works_tone(vec3 srgb,float seed) {
    return pow(srgb*(.93+.14*works_hash(seed,7.)),vec3(2.2));
}
vec3 works_roof_colour(float seed) {
    float pick=works_hash(seed,1.);
    float side=works_hash(seed,2.);
    vec3 c=vec3(.80,.785,.73);
    if(pick>.22)c=side<.5?vec3(.55,.585,.59):vec3(.55,.54,.495);
    if(pick>.58)c=side<.68?vec3(.41,.53,.635):vec3(.25,.335,.495);
    if(pick>.75)c=vec3(.255,.28,.27);
    if(pick>.89)c=side<.5?vec3(.67,.41,.345):vec3(.57,.47,.38);
    return works_tone(c,seed);
}
vec3 works_wall_colour(float seed) {
    float pick=works_hash(seed,4.);
    vec3 c=vec3(.735,.735,.715);
    if(pick>.46)c=vec3(.725,.70,.625);
    if(pick>.70)c=vec3(.61,.625,.62);
    if(pick>.90)c=vec3(.55,.61,.65);
    return works_tone(c,seed);
}
vec3 works_roof_surface(vec3 paint,vec2 metres,vec2 size) {
    // Sheet joints, and two translucent strips across the wider roofs.
    float joint=works_band(metres.x/.82,.44,.56);
    vec3 c=paint*(1.-.16*joint);
    float strip=works_band(metres.x/7.6+.2,.42,.53)*step(12.,size.x);
    return mix(c,vec3(.42,.45,.44),strip*.55);
}
vec3 works_facade(vec3 paint,vec2 at,float width,float height,float mill,float front,float seed,inout float pane) {
    float storey=height/max(1.,floor(height/3.5+.5));
    float bay=width/max(2.,floor(width/3.5+.5));
    float level=at.y/storey;
    float above=works_step(0.,at.y);
    // Mills carry separate windows. Steel sheds carry a continuous strip.
    float opening=works_band(level,.34,.76);
    float mullion=works_band(at.x/1.24,.05,.95);
    float row=mix(mullion*works_step(.7,at.x)*(1.-works_step(width-.7,at.x)),
        works_band(at.x/bay,.22,.78),mill);
    pane=opening*row*above;
    // Roller doors take one bay in three at ground level on the long sides.
    float door=works_band(at.x/bay/3.+.02*floor(seed*8.),.36,.64)*step(9.,width)*front;
    float height_=min(3.9,storey*.86);
    door*=(1.-works_step(height_,at.y))*above;
    pane*=1.-door;
    vec3 c=paint;
    if(mill<.5)c*=1.-.13*works_band(at.x/.32,.38,.62);
    // A painted string course above the first storey, as on the mills by
    // Changle airport, and a darker plinth.
    float course=works_step(storey*.98,at.y)*(1.-works_step(storey*1.05,at.y));
    c=mix(c,mix(vec3(.40,.21,.18),vec3(.15,.22,.31),step(.5,works_hash(seed,5.))),course*.5*mill);
    c*=1.-.28*(1.-works_step(.6,at.y))*above;
    vec3 shutter=mix(vec3(.33,.36,.37),vec3(.11,.19,.30),step(.6,works_hash(seed,6.)));
    shutter*=1.-.22*works_band(at.y/.22,.4,.6);
    return mix(c,shutter,door);
}
