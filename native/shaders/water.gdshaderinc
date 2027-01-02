// SPDX-License-Identifier: GPL-3.0-or-later
// The surface of rivers, lakes and the sea. Same table, same wave trains and
// same limits as src/water.cpp, which the contacts use. Uniforms are set by
// terrain.gd from FlightAtlas.waters and FlightAtlas.sea_state.
const int WAVE_TRAINS=32;
const int WAVE_WINDS=24;
const int WAVE_GRADES=24;
uniform bool has_waters=false;
uniform sampler2D water_flow:filter_linear,repeat_disable;  // current, depth, room
uniform sampler2D water_mix:filter_linear,repeat_disable;   // fresh, silt, bank
uniform sampler2D sea_state:filter_linear,repeat_disable;   // wind sea, period, swell, wind
uniform sampler2D shore_map:filter_linear,repeat_disable;   // metres to the coast
uniform sampler2D ripple_map:filter_linear_mipmap_anisotropic,repeat_enable;  // slopes
uniform vec2 ripple_axis=vec2(1.,0.);    // downwind
uniform vec4 sea_map;                    // local degrees to the state of the sea
uniform vec4 wave_train[64];             // wave number east and south, phase now; then its groups
uniform vec4 wave_share[192];            // amplitudes per metre, 24 periods by 32 trains
uniform float rain_rate=0.;              // mm/h at the eye
struct Water {
    float wind_height;
    float period;
    float swell;
    float wind;
    vec2 current;                        // east and south, m/s
    float depth;
    float room;
    float fresh;
    float silt;
    float bank;                          // slope of the floor at the coast
    float pond;                          // 1 where land cuts it off from a salt cell
};
float water_growth(float wind){return 2.56e-6*wind*wind/9.80665;}
float water_developed(float wind){float h=.21*wind*wind/9.80665;return h*h;}
float water_period(float height,float wind){
    if(wind<.2 || height<=0.)return .8;
    float fetch=height*height/water_growth(wind);
    return .286*pow(max(0.,9.80665*fetch/(wind*wind)),.333333)*wind/9.80665;
}
// st are degrees east and north of the south-west corner of the window.
Water water_at(vec2 st){
    vec2 uv=vec2(st.x,3.-st.y)/3.;
    vec4 a=textureLod(water_flow,uv,0.);
    vec3 b=textureLod(water_mix,uv,0.).rgb;
    vec4 c=textureLod(sea_state,(st+sea_map.xy)*sea_map.zw,0.);
    Water w;
    vec2 q=(a.rg*255.-128.)/127.;
    w.current=4.*q*abs(q)*vec2(1.,-1.);
    w.depth=.5*(exp(a.b*9.3927452)-1.);
    // Land may cut this water off from the sea that its cell belongs to.
    float shut=textureLod(shore_map,(st*900.+.5)/2701.,0.).g;
    w.room=10.*(exp(min(a.a,shut)*7.6014023)-1.);
    w.fresh=b.r;
    w.silt=b.g*b.g;
    // Then it has no tide, salt or current either. See pond_depth in water.hpp.
    float pond=w.fresh<.5?1.-smoothstep(.76,.97,shut):0.;
    w.current*=1.-pond;
    w.pond=pond;
    w.fresh=mix(w.fresh,1.,pond);
    w.silt=mix(w.silt,.02,pond);
    w.bank=.004*exp(b.b*5.0106353);   // as coast_fall
    w.wind=c.a;
    float near=sqrt(min(water_developed(w.wind),water_growth(w.wind)*2.5*w.room));
    float open=smoothstep(400.,2500.,w.room)*(1.-smoothstep(.75,.97,w.fresh));
    w.wind_height=mix(near,max(near,c.r),open);
    w.period=mix(water_period(near,w.wind),c.g,open);
    w.swell=c.b*open;
    return w;
}
// Slope at which the floor leaves the nearest coast, also valid behind it.
float coast_fall(vec2 st){return .004*exp(textureLod(water_mix,vec2(st.x,3.-st.y)/3.,0.).b*5.0106353);}
// Distance to the coast, positive at sea, and the depth of the floor there.
float offshore(vec2 st){return textureLod(shore_map,(st*900.+.5)/2701.,0.).r*510.-60.;}
float beach_depth(float off,float bank){return max(.05,bank*off)+.5*max(0.,off-300.);}
// Waves break where they stand higher than .6 of the depth.
float water_limit(inout Water w,float depth){
    float limit=.6*depth,all=length(vec2(w.wind_height,w.swell));
    float k=all>limit?limit/max(all,1e-4):1.;
    w.wind_height*=k;
    w.swell*=k;
    return k;
}
float train_amplitude(int i,Water w,int grade,float t){
    float a=mix(wave_share[grade*8+i/4][i%4],wave_share[grade*8+8+i/4][i%4],t);
    return a*(i<WAVE_WINDS?w.wind_height:w.swell);
}
float wave_grade(float period){
    return clamp(log(max(period,.8)/.8)/2.9957323,0.,1.)*float(WAVE_GRADES-1);
}
// Height of the trains that a mesh with this spacing can carry.
float wave_lift(vec2 p,Water w,float spacing){
    float grade=wave_grade(w.period);
    int g=min(int(grade),WAVE_GRADES-2);
    float lift=0.;
    for(int i=0;i<WAVE_TRAINS;++i){
        vec4 t=wave_train[2*i],h=wave_train[2*i+1];
        float shown=smoothstep(4.,7.,6.2831853/(length(t.xy)*spacing));
        if(shown<=0.)continue;
        lift+=shown*train_amplitude(i,w,g,grade-float(g))*1.4142136*cos(dot(t.xy,p)+t.z)*cos(dot(h.xy,p)+h.z);
    }
    return lift;
}
// Slope east and south, height over the significant height, and the slope
// variance of everything too small for this pixel.
vec4 wave_slope(vec2 p,vec2 px,vec2 py,Water w){
    float grade=wave_grade(w.period);
    int g=min(int(grade),WAVE_GRADES-2);
    vec2 slope=vec2(0.);
    float lift=0.,rest=0.;
    for(int i=0;i<WAVE_TRAINS;++i){
        vec4 t=wave_train[2*i],h=wave_train[2*i+1];
        float a=train_amplitude(i,w,g,grade-float(g));
        if(a<1e-4)continue;
        float k=length(t.xy);
        float shown=1.-smoothstep(1.,2.6,abs(dot(t.xy,px))+abs(dot(t.xy,py)));
        rest+=.5*a*a*k*k*(1.-shown*shown);
        if(shown<=0.)continue;
        float angle=dot(t.xy,p)+t.z;
        float bunch=dot(h.xy,p)+h.z;
        float crest=1.4142136*shown*a*cos(bunch);
        slope-=crest*sin(angle)*t.xy+1.4142136*shown*a*sin(bunch)*cos(angle)*h.xy;
        lift+=crest*cos(angle);
    }
    return vec4(slope,lift/max(.05,length(vec2(w.wind_height,w.swell))),rest);
}
// Ripples of the wind between 3 m and 16 cm, too short for the trains and for
// any hull. Three sizes of one tile of many waves, each running at the speed
// of its length, with a second copy at an angle so that no tile shows.
// Returns a slope of unit variance and the share that this pixel resolves.
const vec3 RIPPLE_TILE=vec3(31.,11.7,4.5);
const vec3 RIPPLE_SPEED=vec3(1.64,1.01,.67);
vec2 ripple_read(vec2 p,vec2 axis,float tile,float run,vec2 dx,vec2 dy){
    vec2 side=vec2(-axis.y,axis.x);
    vec2 q=vec2(dot(p,axis)-run,dot(p,side))/tile;
    vec2 g=textureGrad(ripple_map,q,vec2(dot(dx,axis),dot(dx,side))/tile,vec2(dot(dy,axis),dot(dy,side))/tile).rg-.5;
    return 6.*(g.x*axis+g.y*side);
}
vec3 wind_ripples(vec2 p,vec2 axis,float clock,vec2 dx,vec2 dy,float foot){
    vec2 slope=vec2(0.);
    float seen=0.;
    vec2 other=vec2(.921*axis.x-.389*axis.y,.921*axis.y+.389*axis.x);
    for(int i=0;i<3;++i){
        float tile=RIPPLE_TILE[i];
        float shown=1.-smoothstep(.2,.65,foot*17./tile);
        if(shown<=0.)break;
        float run=RIPPLE_SPEED[i]*clock;
        slope+=ripple_read(p,axis,tile,run,dx,dy)+ripple_read(p+71.3,other,tile*.83,run*.91,dx,dy);
        seen+=shown/3.;
    }
    return vec3(slope/sqrt(6.),seen);
}
float ring_hash(vec3 p){
    p=fract(p*.1031);
    p+=dot(p,p.zyx+31.32);
    return fract((p.x+p.y)*p.z);
}
// Broken waves run up the beach as bores at the speed of a shallow wave,
// sqrt(g depth), one per period. Returns the share of foam: a front with a
// trail behind it on the seaward side. lift is the height of the waves that
// arrive, drift and lace are noise.
float surf(vec2 p,float off,float lift,float period,float clock,float drift,float lace,float foot,float bank){
    // They break at .6 of the depth.
    float edge=lift/(.6*bank);
    float x=max(off,.05);
    float zone=(1.-smoothstep(.7*edge,1.2*edge,x*(1.+.8*(drift-.5))))*smoothstep(.03,.14,lift);
    if(zone<=0.)return 0.;
    float turn=(clock+2.*sqrt(x/(9.80665*bank)))/period+4.*(drift-.5);
    float behind=fract(turn);
    float apart=period*sqrt(9.80665*bank*x);
    // Crests are short. Each wave breaks along other stretches of the beach.
    vec2 q=p/vec2(38.);
    vec2 cell=floor(q),t=smoothstep(vec2(0.),vec2(1.),fract(q));
    float wave=mod(floor(turn),61.);
    float stretch=mix(mix(ring_hash(vec3(cell,wave)),ring_hash(vec3(cell+vec2(1.,0.),wave)),t.x),
        mix(ring_hash(vec3(cell+vec2(0.,1.),wave)),ring_hash(vec3(cell+1.,wave)),t.x),t.y);
    float front=exp(-(3.5+5.*stretch)*behind)*smoothstep(0.,.04+foot/max(apart,.1),behind)*smoothstep(.28,.62,stretch)*1.25;
    float bore=clamp(front*(.5+1.1*lace)+.25*smoothstep(.45,.8,lace)*(1.-behind),0.,1.);
    // Too narrow for a pixel: their mean.
    bore=mix(bore,.24,smoothstep(.12,.45,foot/max(apart,.1)));
    float edge_foam=(1.-smoothstep(1.,6.,x))*(.35+.6*lace);
    // A steep coast has no bores: where the slope is large against the
    // steepness of the wave (Iribarren number above 3.3), the water only
    // surges up and down and foams along the wall or the rock.
    float steep=bank/sqrt(max(lift,.02)/(1.56*period*period));
    bore*=1.-smoothstep(2.4,4.,steep);
    // Waves that stay at .6 of the depth lose energy per area in proportion
    // to the slope. Spread over a wide flat, little of it turns into foam.
    bore*=min(1.,bank/.022);
    return zone*max(bore,edge_foam);
}
// Slope variance of a clean sea, Cox and Munk.
float wave_variance(float wind){return .003+.00512*wind;}
// Share of the sea covered by whitecaps, Monahan and O'Muircheartaigh.
float whitecap(float wind){return min(.3,3.84e-6*pow(max(0.,wind),3.41));}

// Rings of raindrops, one per cell and life. Slopes of a short wave packet
// that runs out at 0.25 m/s and dies in half a second.
vec2 rain_rings(vec2 p,float clock,float rate){
    vec2 total=vec2(0.);
    float share=min(1.,rate/14.);
    for(int layer=0;layer<3;++layer){
        float cell=.19+.07*float(layer);
        vec2 q=p/cell+vec2(17.3,9.1)*float(layer);
        vec2 id=floor(q);
        float delay=ring_hash(vec3(id,float(layer)));
        float turn=clock/.62+delay;
        float life=fract(turn);
        vec3 key=vec3(id,mod(floor(turn),97.)+31.*float(layer));
        if(ring_hash(key+.5)>share)continue;
        vec2 centre=.32+.36*vec2(ring_hash(key+3.7),ring_hash(key+8.1));
        vec2 r=(fract(q)-centre)*cell;
        float away=length(r),front=.155*life;
        float packet=exp(-((away-front)*(away-front)*6944.))*sin((away-front)*420.);
        total+=r/max(away,1e-3)*packet*(1.-life)*(1.-life)*.55*
            (1.-smoothstep(.75,1.,max(abs(fract(q.x)-.5),abs(fract(q.y)-.5))*2.));
    }
    return total;
}
// Diffuse reflectance of the water column over its bed. Absorption and
// backscatter of pure water, river humus and suspended silt, per metre.
// Silt 1 stands for 70 g/m3.
vec3 water_tone(Water w,float depth,vec3 bed){
    vec3 absorb=vec3(.34,.066,.034)+w.fresh*vec3(.015,.055,.15)+w.silt*vec3(.42,.98,1.95);
    vec3 back=vec3(.0042,.0052,.0062)+w.silt*.56+w.fresh*.012;
    vec3 deep=.33*back/(absorb+back);
    return mix(deep,bed,exp(-2.6*depth*(absorb+back)));
}
