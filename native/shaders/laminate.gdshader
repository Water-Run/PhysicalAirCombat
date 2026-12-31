// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled,blend_mix,depth_draw_never,diffuse_burley,specular_schlick_ggx;
// The sampler is only bound to the actual glass of a wet aircraft.
// Coordinates and wiper axes are in the pilot's frame, not screen UVs.
uniform sampler2D outside:hint_screen_texture,filter_linear_mipmap,repeat_disable;
uniform sampler2D scene_depth:hint_depth_texture,filter_nearest,repeat_disable;
uniform mat4 from_window;
uniform vec4 section; // centre, sill, half width, planar flag
uniform vec3 cabin_centre;
uniform vec3 cabin_half;
uniform vec3 tint;
uniform float weight;
uniform float polish=.12;
uniform vec4 film; // forward water and ice (kg/m2), rivulet run (m), sim seconds
// Forward, left, right and roof. State is water and ice in kg/m2, radius in
// m of the largest drop that holds on, and how often the standing water was
// replaced. Runs are the distance covered by the rivulets and their speed.
uniform vec4 face_state[4];
uniform vec2 face_run[4];
uniform vec3 stream; // air past the canopy, m/s
uniform vec3 down;
uniform vec4 rainfall; // slope 1/m, water kg/m3, drops per m3, fall m/s
uniform float air_density=1.225;
uniform mat4 left_motor;
uniform mat4 right_motor;
uniform vec3 blade; // inner and outer sweep radii, travel (rad)
uniform vec4 liquid[4]; // sectors from the recorded reservoir
uniform bool sweep_pattern=false;
varying vec3 loc;
varying vec3 observer;
varying vec3 pane_normal;
varying mat3 to_view;

vec3 noise3(vec2 k){
    vec3 p=fract(k.xyx*vec3(.1193,.1013,.1379));
    p+=dot(p,p.yzx+23.87);
    return fract((p.xxy+p.yzx)*p.zyx);
}
void vertex(){
    loc=(from_window*vec4(VERTEX,1.)).xyz;
    observer=(from_window*inverse(MODELVIEW_MATRIX))[3].xyz;
    pane_normal=mat3(from_window)*NORMAL;
    to_view=mat3(MODELVIEW_MATRIX)*transpose(mat3(from_window));
}

float swept(vec3 v,float base){
    float r=length(v.xy);
    float a=atan(v.y,v.x)/max(.0001,blade.z);
    if(a<0. || a>=1. || abs(v.z)>.138 || r<blade.x || r>blade.y)return base;
    int k=clamp(int(a*16.),0,15);
    float w=min(.98,liquid[k/4][k%4]);
    w=.05*w/(1.-w); // kg/m2, as packed by the recorder
    float contact=smoothstep(blade.x,blade.x+.011,r)*(1.-smoothstep(blade.y-.008,blade.y,r));
    return mix(base,w,contact);
}

// Same fits as Windscreen: drops stand on 30 % of the glass, with a mean
// height of 0.45 radii.
float standing(float bead){return 135.*max(bead,.00004);}
int which(vec4 share,float pick){
    return pick<share.x?0:pick<share.x+share.y?1:pick<share.x+share.y+share.z?2:3;
}

// Drops held by the glass. Each one grows from a point as water arrives.
// When it is too large for its grip it slides off and leaves the place to
// the next. The cells are fixed to the pane and the life of a drop follows
// the recorded exchange of water, so pausing and rewinding keep the picture.
// Returns the slope of the surface in the plane of the glass, how much of
// the pixel is covered, and the radius in metres.
vec4 beads(vec2 st,vec2 dir,float cell,float salt,vec4 share,float wetness[4],float pixel){
    vec4 best=vec4(0.);
    vec2 here=st/cell;
    vec2 home=floor(here);
    for(int j=-1;j<=1;++j)for(int i=-1;i<=1;++i){
        vec2 id=home+vec2(float(i),float(j));
        vec3 h=noise3(id+salt);
        int k=which(share,h.z);
        float age=face_state[k].w*(.6+.8*h.y)+h.x*9.;
        float life=fract(age);
        vec3 g=noise3(id+salt+mod(floor(age),61.)*vec2(3.7,5.3));
        if(g.z>.86*wetness[k])continue;
        float r=min(face_state[k].z,.44*cell)*(.28+.72*g.x)*pow(clamp(life*1.25,0.,1.),.333);
        if(r<.3*pixel)continue;
        float slide=smoothstep(.87,1.,life);
        vec2 middle=(id+.5+.62*(g.yx-.5))*cell+dir*slide*slide*1.1*cell;
        vec2 q=st-middle;
        float along=dot(q,dir),across=dot(q,vec2(dir.y,-dir.x));
        // Wobbly outline, and a tail while it moves.
        r*=1.+.13*sin(2.*atan(across,along)+g.y*6.3);
        along/=1.+1.6*slide*step(along,0.);
        float d=length(vec2(along,across))/r;
        float edge=clamp(pixel/r,.04,.9);
        float cap=(1.-smoothstep(1.-edge,1.+edge,d))*min(1.,r/pixel)*(1.-smoothstep(.96,1.,life));
        if(cap>best.z)best=vec4(q/max(r,1.e-6),cap,r);
    }
    return best;
}

// Rivulets run along the resultant of air drag and weight. Heads move with
// the recorded run.
vec4 rivulets(vec2 st,vec2 dir,float pitch,float salt,vec4 share,vec4 amount,float pixel){
    float s=dot(st,dir),c=dot(st,vec2(dir.y,-dir.x));
    // Slow water finds its way around dry spots. A strong wind pulls it
    // straight.
    float wander=pitch*(.05+.3*exp(-length(stream)*.03));
    c+=wander*(sin(s*17.+c*9.+salt)+.45*sin(s*53.+c*31.+2.*salt));
    float lane=floor(c/pitch);
    vec3 h=noise3(vec2(lane,salt));
    int k=which(share,h.z);
    if(amount[k]<.01 || h.x>.35+.5*amount[k])return vec4(0.);
    float x=(fract(c/pitch)-.5-.4*(h.y-.5))*pitch;
    // Each stream is fed in surges. The fronts are thicker and move along.
    float wave=2.2+2.5*h.y;
    float phase=s*wave-face_run[k].x*wave*(.7+.6*h.x)+h.x*37.;
    vec3 g=noise3(vec2(mod(floor(phase),97.),lane+salt));
    float head=fract(phase),until=.45+.75*g.x;
    float body=smoothstep(0.,.03,1.-head)*smoothstep(1.-until,1.18-until,head)*step(g.y,.45+.5*amount[k]);
    float half_width=(.00035+.0009*h.y)*(.5+.5*amount[k])*(.7+.8*smoothstep(.72,1.,head));
    float d=abs(x)/half_width;
    float edge=clamp(pixel/half_width,.12,.95);
    float cap=body*(1.-smoothstep(1.-edge,1.+edge,d))*min(1.,half_width/pixel);
    return vec4(vec2(dir.y,-dir.x)*clamp(x/half_width,-1.,1.),cap,half_width);
}

// A drop that strikes the glass spreads to 0.9 Re^0.2 of its size within a
// few milliseconds, then draws back. Only drops above 1.2 mm are shown. How
// many there are follows from the spectrum and the closing speed.
vec4 splashes(vec2 st,float closing,float salt,float pixel){
    if(rainfall.z<=0. || closing<=.05)return vec4(0.);
    const float cell=.026,period=.13,least=.0012;
    float rate=rainfall.z*exp(-rainfall.x*least)*closing;
    vec2 here=st/cell+salt;
    vec2 id=floor(here);
    vec3 h=noise3(id+17.*salt);
    float clock=film.w/period+h.x;
    vec3 g=noise3(id+mod(floor(clock),89.)*vec2(2.3,7.1)+salt);
    if(g.z>1.-exp(-rate*cell*cell*period))return vec4(0.);
    float age=fract(clock)*period;
    float size=least-log(max(.02,noise3(id+g.xy*51.).x))/max(500.,rainfall.x);
    float reach=min(.45*cell,.45*pow(max(0.,closing*size*1.e6),.2)*size);
    vec2 q=(fract(here)-.5-(g.xy-.5)*(1.-2.*reach/cell))*cell;
    float r=reach*(1.-exp(-age*closing/size*.3))*(1.-.55*smoothstep(.02,.12,age));
    float turn=atan(q.y,q.x);
    float ragged=1.+.09*sin(3.*turn+g.y*9.)+.05*sin(7.*turn+g.x*21.);
    float d=length(q)/max(1.e-5,r*ragged);
    float edge=clamp(pixel/max(r,1.e-5),.25,.95);
    float cap=(1.-smoothstep(1.-edge,1.+edge,d))*exp(-age*22.);
    // A thin sheet inside a thicker rim. It breaks up as it draws back.
    float rim=smoothstep(.3,.8,d)*(1.-smoothstep(.8,1.2,d));
    float grain=noise3(floor(q/.0011)).x;
    return vec4(q/max(1.e-5,length(q))*(.8-d)*rim*1.6,cap*(.12+.42*rim)*mix(1.,step(.45,grain),smoothstep(.01,.05,age)),r);
}

float exposure(vec2 uv,mat4 inverse_lens,float pane_z){
    float depth=textureLod(scene_depth,uv,0.).r;
    vec4 surface=inverse_lens*vec4(uv*2.-1.,mix(CLIP_SPACE_FAR,1.,depth),1.);
    float gap=-surface.z/max(surface.w,1.e-7)-pane_z;
    vec3 contact=loc+(loc-observer)*(gap/max(.01,pane_z));
    vec3 outside_pit=abs(contact-cabin_centre)-cabin_half;
    float distance_out=max(outside_pit.x,max(outside_pit.y,outside_pit.z));
    return smoothstep(.035,.092,distance_out)*smoothstep(.041,.074,gap);
}

void fragment(){
    vec3 n=normalize(pane_normal);
    if(dot(n,loc-observer)<0.)n=-n;
    // Circumferential and longitudinal distances on the curved hood.
    // The old projection folded at both sides and at the centreline.
    float radius=max(.09,section.z);
    float arc=atan(loc.x-section.x,loc.y-section.y+.25*radius);
    vec2 uv=vec2(radius*arc,.966*loc.z+.259*loc.y);
    vec3 across=vec3(cos(arc),-sin(arc),0.);
    if(section.w>.5){
        // Some airliners batch flat panes with different inclinations.
        // Compute the actual plane instead of smoothing across mullions.
        n=normalize(cross(dFdx(loc),dFdy(loc)));
        if(dot(n,loc-observer)<0.)n=-n;
        across=normalize(cross(n,vec3(0.,.55,1.)));
        uv=vec2(dot(loc,across),dot(loc,cross(across,n)));
    }
    across=normalize(across-n*dot(n,across));
    vec3 aft=cross(across,n);
    if(aft.z<0.)aft=-aft;
    float pixel=max(length(dFdx(loc)),length(dFdy(loc)));
    // Each point takes the water of the faces it looks towards.
    vec4 share=vec4(max(0.,dot(n,vec3(0.,.64,-.768))),max(0.,-.94*n.x+.34*n.y),max(0.,.94*n.x+.34*n.y),max(0.,.985*n.y+.17*n.z));
    share*=share;share*=share;share*=share;
    share/=max(1.e-5,dot(share,vec4(1.)));
    float wetness[4];
    vec4 amount=vec4(0.);
    float water=0.,ice=0.,bead=0.;
    for(int k=0;k<4;++k){
        float w=face_state[k].x;
        if(k==0 && sweep_pattern && blade.y>0.){
            w=swept((left_motor*vec4(loc,1.)).xyz,w);
            w=swept((right_motor*vec4(loc,1.)).xyz,w);
        }
        float stand=standing(face_state[k].z);
        wetness[k]=min(1.,w/stand);
        // Depth of the rivulets against 0.12 mm, on 15 % of the glass.
        amount[k]=clamp((w-stand)/.018,0.,1.)*step(.0001,face_run[k].y);
        water+=share[k]*wetness[k];
        ice+=share[k]*face_state[k].y;
        bead+=share[k]*face_state[k].z;
    }
    // Resultant on a drop of the local size, in the plane of the glass.
    vec3 along=stream-n*dot(stream,n);
    vec3 pull=along*length(along)*.5*air_density*.004*8.*bead*bead+(down-n*dot(down,n))*9810.*2.09*bead*bead*bead;
    vec2 dir=vec2(dot(pull,across),dot(pull,aft));
    dir=length(dir)>1.e-12?normalize(dir):vec2(0.,1.);
    vec4 drop=beads(uv,dir,.0093,3.,share,wetness,pixel);
    vec4 mid=beads(uv*mat2(vec2(.8,.6),vec2(-.6,.8)),dir*mat2(vec2(.8,.6),vec2(-.6,.8)),.0043,11.,share,wetness,pixel);
    mid.xy=mat2(vec2(.8,.6),vec2(-.6,.8))*mid.xy;
    if(mid.z*mid.w>drop.z*drop.w)drop=mid;
    if(pixel<.0011){
        vec4 fine=beads(uv,dir,.0019,29.,share,wetness,pixel);
        if(fine.z*fine.w>drop.z*drop.w)drop=fine;
    }
    vec4 line=rivulets(uv,dir,.023,7.,share,amount,pixel);
    vec4 thin=rivulets(uv,dir,.0127,19.,share,amount*.8,pixel);
    if(thin.z>line.z)line=thin;
    float closing=max(0.,-dot(stream+down*rainfall.w,n));
    vec4 hit=splashes(uv,closing,0.,pixel);
    vec4 more=splashes(uv,closing,.37,pixel);
    if(more.z>hit.z)hit=more;
    float freezing=1.-exp(-14.*ice);
    float ice_noise=noise3(floor(uv*185.)).g;
    float frost=freezing*(.47+.41*ice_noise+.12*sin(444.*uv.x+144.*uv.y));
    // Suppress water in the seal channel. Reject refraction samples
    // that cross the bow, the mirror housing or the nearby glare shield.
    float clear=exposure(SCREEN_UV,INV_PROJECTION_MATRIX,-VERTEX.z);
    // A drop is a lens with a very short focus. It shows the scene upside
    // down and small, which a coarser level of the picture stands for.
    vec2 tilt=drop.xy*drop.z*.5+line.xy*line.z*.33*(1.-drop.z)+hit.xy*hit.z*.15;
    vec2 reach=vec2(PROJECTION_MATRIX[0][0],abs(PROJECTION_MATRIX[1][1]))*.5;
    vec3 bend=to_view*(across*tilt.x+aft*tilt.y);
    vec2 bent=SCREEN_UV+vec2(-bend.x,bend.y)*reach;
    bent=clamp(bent,vec2(.002),vec2(.998));
    float unblocked=exposure(bent,INV_PROJECTION_MATRIX,-VERTEX.z);
    vec2 refract_uv=mix(SCREEN_UV,bent,unblocked);
    // Drops too small to see one by one still scatter the light.
    float mist=water*smoothstep(1.6*pixel,.25*pixel,bead)*.42;
    float covered=max(drop.z,max(line.z*.85,hit.z*.8));
    float shrink=log2(max(1.,.5*reach.y*VIEWPORT_SIZE.y/max(1.,drop.w/pixel)));
    float level=max(max(drop.z*shrink,2.*mist),max(3.6*frost,hit.z*2.));
    vec3 light=textureLod(outside,refract_uv,unblocked*min(5.5,level)).rgb;
    float d2=dot(drop.xy,drop.xy);
    float rim=1.-.5*drop.z*smoothstep(.45,1.,d2)-.13*line.z*abs(dot(line.xy,vec2(dir.y,-dir.x)));
    vec3 skyward=transpose(to_view)*vec3(0.,1.,0.);
    float gleam=drop.z*pow(max(0.,1.-length(drop.xy-.42*vec2(dot(skyward,across),dot(skyward,aft)))),7.)*.35+hit.z*.05;
    vec3 wet_color=light*mix(vec3(1.),rim*vec3(.96,.985,1.),covered)+gleam*(light+.1);
    float cosine=abs(dot(VIEW,NORMAL));
    float path=1.-min(1.,cosine);
    float dry=clamp(weight*.58+(.041+.959*pow(path,5.))*.164,0.,.81);
    float wetted=clamp(covered+(1.-covered)*mist,0.,1.);
    float film_share=clear*max(wetted,frost);
    float trans=mix(dry,.97,max(wetted,frost));
    vec3 scatter=mix(wet_color,vec3(.56,.613,.652),frost);
    ALBEDO=mix(tint*.58,mix(vec3(.02),vec3(.216,.271,.319),frost),film_share);
    EMISSION=scatter*film_share;
    SPECULAR=mix(.503,.48,film_share);
    ROUGHNESS=mix(clamp(polish*.77,.054,.26),.125+.45*frost,film_share);
    CLEARCOAT=mix(.42,.2,film_share);
    CLEARCOAT_ROUGHNESS=mix(.073,.088,film_share);
    ALPHA=mix(dry,trans,clear);
}
