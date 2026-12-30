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
uniform vec4 film; // water and ice (kg/m2), accumulated runoff (m), sim seconds
uniform vec2 slip;
uniform mat4 left_motor;
uniform mat4 right_motor;
uniform vec3 blade; // inner and outer sweep radii, travel (rad)
uniform vec4 liquid[4]; // sectors from the recorded reservoir
uniform bool sweep_pattern=false;
varying vec3 loc;
varying vec3 observer;

vec3 noise3(vec2 k){
    vec3 p=fract(k.xyx*vec3(.1193,.1013,.1379));
    p+=dot(p,p.yzx+23.87);
    return fract((p.xxy+p.yzx)*p.zyx);
}
void vertex(){
    loc=(from_window*vec4(VERTEX,1.)).xyz;
    observer=(from_window*inverse(MODELVIEW_MATRIX))[3].xyz;
}

float swept(vec3 v,float base){
    float r=length(v.xy);
    float a=atan(v.y,v.x)/max(.0001,blade.z);
    if(a<0. || a>=1. || abs(v.z)>.138 || r<blade.x || r>blade.y)return base;
    int k=clamp(int(a*16.),0,15);
    float w=liquid[k/4][k%4];
    float contact=smoothstep(blade.x,blade.x+.011,r)*(1.-smoothstep(blade.y-.008,blade.y,r));
    return mix(base,w,contact);
}

// Pinned beads grow with local retained mass. Larger mobile beads trace a
// path along the shear direction. All sampling is replay-time deterministic.
vec4 beads(vec2 st,vec2 dir,float size,float wet,float energy){
    vec2 delta=st*size;
    vec3 h=noise3(floor(delta));
    float present=smoothstep(h.z-.076,h.z+.118,wet);
    float radius=(.054+.157*h.y)*(.63+.58*wet);
    vec2 q=fract(delta)-.5-(h.xy-.5)*(.7-2.3*radius);
    q+=vec2(q.y*sin(7.*q.y+h.y*5.),cos(q.x*9.+h.x*4.)*.03)*.095;
    float along=dot(q,dir);
    float cross_=dot(q,vec2(dir.y,-dir.x));
    vec2 xy=vec2(cross_,along/(1.+energy*h.y*.77))/max(.009,radius);
    float d=length(xy);
    float aa=clamp(fwidth(d)*.62,.03,.57);
    float cap=(1.-smoothstep(.72-aa,.99+aa,d))*present;
    float rim=cap*exp(-abs(d-.69)*6.);
    return vec4(q/max(.021,radius)*cap,cap,rim);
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
    // Circumferential and longitudinal distances on the curved hood.
    // The old projection folded at both sides and at the centreline.
    float radius=max(.09,section.z);
    float arc=atan(loc.x-section.x,loc.y-section.y+.25*radius);
    vec2 uv=vec2(radius*arc,.966*loc.z+.259*loc.y);
    if(section.w>.5){
        // Some airliners batch flat panes with different inclinations.
        // Compute the actual plane instead of smoothing across mullions.
        vec3 n=normalize(cross(dFdx(loc),dFdy(loc)));
        if(dot(n,loc-observer)<0.)n=-n;
        vec3 flow=vec3(0.,.55,1.);
        vec3 u=normalize(cross(n,flow));
        uv=vec2(dot(loc,u),dot(loc,cross(u,n)));
    }
    float cosine=abs(dot(VIEW,NORMAL));
    float path=1.-min(1.,cosine);
    float wet=film.x/(.004+film.x);
    if(sweep_pattern && blade.y>0.){
        wet=swept((left_motor*vec4(loc,1.)).xyz,wet);
        wet=swept((right_motor*vec4(loc,1.)).xyz,wet);
    }
    float freezing=1.-exp(-14.*film.y);
    float speed=clamp(abs(slip.y)*3.3,0.,1.);
    vec2 direction=normalize(slip+vec2(.00001,.00002));
    vec2 shear=vec2(slip.x*.13,film.z*.47);
    vec2 trails=uv-shear;
    trails.x+=.0017*sin(uv.y*34.+uv.x*32.+sin(uv.x*107.));
    vec4 large=beads(trails,direction,68.,wet*.79,speed);
    vec4 fine=beads(uv+vec2(79.15,11.23),direction,151.,wet*.90,.1);
    vec4 small=beads(uv-shear*.14+vec2(18.43,71.23),direction,263.,wet*.76,.3);
    vec4 water=large+fine*.64+small*.38;
    float line=pow(max(0.,sin(512.*trails.x+2.1*sin(34.*trails.y+uv.x*84.))),19.);
    line*=smoothstep(.11,.74,sin(trails.y*41.+trails.x*23.)*.5+.5)*speed*wet*wet;
    float ice_noise=noise3(floor(uv*185.)).g;
    float frost=freezing*(.47+.41*ice_noise+.12*sin(444.*uv.x+144.*uv.y));
    // Suppress runoff in the seal channel. Reject refraction samples
    // that cross the bow, the mirror housing or the nearby glare shield.
    float clear=exposure(SCREEN_UV,INV_PROJECTION_MATRIX,-VERTEX.z);
    vec2 bent=SCREEN_UV+(.0024+.0012*path)*water.xy+vec2(.00068*line,0.);
    bent=clamp(bent,vec2(.001),vec2(.999));
    float unblocked=exposure(bent,INV_PROJECTION_MATRIX,-VERTEX.z);
    vec2 refract_uv=mix(SCREEN_UV,bent,unblocked);
    vec3 light=textureLod(outside,refract_uv,unblocked*min(3.6,3.6*frost+.55*wet*line)).rgb;
    float glow=.17*water.a+.24*pow(max(.0,1.-length(water.xy-vec2(-.32,.26))),9.)*water.b;
    float trans=clamp(.024+weight*.48+.12*pow(path,4.)+.832*water.z+.32*line+frost,.0,.93);
    vec3 wet_color=mix(tint*.42,light,.91)*(.93+.16*water.y)+glow*(light+.16);
    vec3 scatter=mix(wet_color,vec3(.56,.613,.652),frost);
    float dry=clamp(weight*.58+(.041+.959*pow(path,5.))*.164,0.,.81);
    ALBEDO=mix(tint*.58,mix(tint*.37,vec3(.216,.271,.319),frost),clear);
    EMISSION=scatter*min(1.,water.z*2.8+.79*line+.91*frost)*clear;
    SPECULAR=mix(.503,.48,clear);
    ROUGHNESS=mix(clamp(polish*.77,.054,.26),.125+.45*frost,clear);
    CLEARCOAT=mix(.42,.46,clear);
    CLEARCOAT_ROUGHNESS=mix(.073,.088,clear);
    ALPHA=mix(dry,trans,clear);
}
