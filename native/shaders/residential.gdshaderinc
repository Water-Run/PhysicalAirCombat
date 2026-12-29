// SPDX-License-Identifier: GPL-3.0-or-later
// One set of dimensional modules for extruded footprints and instanced
// infill. The pitch is measured in metres in the building's own frame.
// Fade subpixel details to their area average, keeping the development
// palette visible without making a distant tower flash on camera motion.
// Stable room occupancy, independent of floating-origin rebases and frame
// rate. "night" is the continuous solar-elevation output from the ephemeris.
float room_seed(vec2 cell,float finish) {
    vec3 q=fract(vec3(cell+73.,finish*36.9)*vec3(.1287,.1071,.1369));
    q+=dot(q,q.yzx+29.17);
    return fract((q.x+q.y)*q.z);
}
float room_light(float phase,float roll,float detail,float chance,vec2 metres,float facade) {
    float on=smoothstep(.05,.85,phase);
    float lit=smoothstep(1.-chance*on,1.04-chance*on,roll);
    // Average the occupancy curve before reducing the spatial frequency.
    // A uniform roll above 1-p has weighted mean p*(.94-.23*p).
    // The .04-wide transition moves the corresponding cutoff by .02.
    // This keeps the same mean emitted light per unit of glass even when
    // the camera cannot resolve the individual windows any more.
    float p=max(0.,chance*on-.02);
    float mean=p*(.94-.23*p);
    vec2 group_pos=metres/vec2(10.7,8.9);
    float group_roll=room_seed(floor(group_pos),facade+.71);
    float blend=smoothstep(.27,.91,max(fwidth(group_pos.x),fwidth(group_pos.y)));
    // Keep some floor-to-floor variance while a group still covers several
    // pixels. The symmetric multiplier has an expected value of one.
    float group=1.+(.78-.78*blend)*(smoothstep(.13,.87,group_roll)*2.-1.);
    return on*mix(mean*group,lit*(.48+.46*roll),detail);
}

float block_spill(float d,float ground) {
    // The low-frequency street contribution survives pixel integration.
    // Atmospheric extinction is applied once by each receiving material.
    return .0057+.0074*(1.-smoothstep(290.,5100.,d))+
        ground*(.012+.034*(1.-smoothstep(290.,3730.,d)));
}
float estate_rect(vec2 coord,vec2 half_width,vec2 blur) {
    vec2 mask=1.-smoothstep(half_width-blur,half_width+blur,abs(coord));
    return mask.x*mask.y;
}

vec3 estate_wall(vec2 metres,float finish,float bay,float storey,
        float occupancy,inout float glazing) {
    vec2 grid=metres/vec2(bay,storey);
    vec2 px=max(fwidth(grid),vec2(.002));
    vec2 aa=min(px*.55,vec2(.45));
    float crisp=1.-smoothstep(.19,.89,max(px.x,px.y));
    float trim=1.-smoothstep(.061,.278,max(px.x,px.y));
    // A stairwell separates adjacent pairs of flats. The two balcony
    // stacks shade their glazing below the projecting floor slab.
    float column=abs(fract((floor(grid.x)+.5)*.2)-.5);
    float stair=1.-step(.09,column);
    float balcony=step(.32,column);
    float edge=step(.66,abs(fract(grid.x*.2)-.5)*2.);
    vec2 cell=fract(grid)-.5;
    float under=estate_rect(cell,vec2(.419,.42),aa);
    float collar=estate_rect(cell,vec2(.467,.46),aa);
    float pane=estate_rect(cell+vec2(0.,.026),vec2(.297-.16*stair,.283+.062*balcony),aa);
    float railing=estate_rect(cell+vec2(0.,.219),vec2(.418,.122),aa)*balcony;
    float sill=estate_rect(cell+vec2(0.,.352),vec2(.437,.041),aa)*balcony;
    float metal=estate_rect(cell+vec2(0.,.112),vec2(.426,.017),aa)*balcony;
    float mullion=estate_rect(cell,vec2(.013,.38),aa);
    float vent=estate_rect(cell-vec2(.329,-.295),vec2(.113,.084),aa)*(1.-balcony)*(1.-stair);
    float podium=1.-smoothstep(2.4,3.36,metres.y);
    float slot=1.-smoothstep(.021,.024+aa.x*.2,abs(fract(grid.x*.2)-.5));
    float horizontal=estate_rect(cell+vec2(0.,.413),vec2(.5,.045),aa);
    float apron=estate_rect(cell+vec2(0.,.195),vec2(.47,.24),aa);
    float core=estate_rect(cell,vec2(.334,.435),aa);
    float variant=smoothstep(.37,.67,finish);
    vec3 stucco=mix(vec3(.51,.42,.318),vec3(.516,.552,.54),variant);
    vec3 facing=mix(vec3(.275,.153,.098),vec3(.147,.183,.206),variant);
    vec3 cladding=mix(stucco,facing,.78*stair+.27*edge+.12*balcony);
    cladding*=.86+.17*finish;
    vec3 near_wall=cladding*(1.-balcony*(.45*under+.175*collar));
    near_wall=mix(near_wall,facing,.36*horizontal*crisp);
    near_wall*=1.-slot*.34*trim;
    near_wall*=1.-.245*estate_rect(cell-vec2(0.,.363),vec2(.49,.054),aa);
    near_wall=mix(near_wall,facing,railing*.84);
    near_wall=mix(near_wall,stucco,apron*balcony*.13);
    near_wall=mix(near_wall,stucco*(1.14+.22*finish),sill);
    near_wall=mix(near_wall,vec3(.067,.072,.076),metal*trim);
    near_wall=mix(near_wall,vec3(.57,.56,.526),vent*trim);
    float opening=mix(.31-.14*stair,pane*(1.-mullion*trim)*(1.-.65*railing),crisp);
    // At a distance floor modules merge into a single facade tone.
    vec3 wall=mix(mix(stucco,facing,.24),near_wall,crisp);
    wall=mix(wall,facing,.77*podium);
    float lobby=mix(.37,core*(.91-.42*mullion)+.07*stair,crisp);
    glazing=mix(opening,lobby,podium)*(.84+.16*occupancy);
    return wall;
}

vec3 estate_roof(vec2 metres,vec2 extent,float finish) {
    vec2 dd=max(fwidth(metres),vec2(.01));
    float details=1.-smoothstep(.19,1.45,max(dd.x,dd.y));
    vec2 gap=min(metres,extent-metres);
    float d=min(gap.x,gap.y);
    float edge=1.-smoothstep(.135,.37,d);
    float parapet=1.-smoothstep(.26,1.14,d);
    vec2 tile=fract(metres/3.52)-.5;
    float seam=1.-estate_rect(tile,vec2(.481),min(dd*.15,vec2(.47)));
    vec2 m=metres-extent*.5;
    vec2 footprint=min(extent*vec2(.21,.28),vec2(6.1,3.9));
    float plant=estate_rect(m,footprint,dd*.48);
    float vent=estate_rect(m+vec2(.37,-.19),max(vec2(.31),footprint-vec2(1.32,.78)),dd*.48);
    float grills=estate_rect(fract(m*vec2(.55,.31))-.5,vec2(.418,.32),dd*.21);
    vec3 membrane=mix(vec3(.154,.147,.128),vec3(.353,.357,.342),finish);
    membrane=mix(membrane,vec3(.292,.135,.085),step(.872,finish));
    membrane*=1.+details*(.78*edge-.47*parapet-.18*seam);
    return mix(membrane,vec3(.386,.389,.366)-(.113+.18*grills)*vent,details*plant);
}
