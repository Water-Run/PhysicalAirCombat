// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled,blend_mix,depth_draw_never,diffuse_burley,specular_schlick_ggx;
// The sampler is only bound to the actual glass of a wet aircraft.
// Coordinates and wiper axes are in the pilot's frame, not screen UVs.
uniform sampler2D outside:hint_screen_texture,filter_linear_mipmap,repeat_disable;
uniform mat4 from_window;
uniform vec3 tint;
uniform float weight;
uniform vec4 film; // water and ice (kg/m2), accumulated runoff (m), sim seconds
uniform vec2 slip;
uniform mat4 left_motor;
uniform mat4 right_motor;
uniform vec3 blade; // inner and outer sweep radii, travel (rad)
uniform vec4 liquid[4]; // sectors from the recorded reservoir
varying vec3 loc;

vec3 noise3(vec2 k){
    vec3 p=fract(k.xyx*vec3(.1193,.1013,.1379));
    p+=dot(p,p.yzx+23.87);
    return fract((p.xxy+p.yzx)*p.zyx);
}
void vertex(){
    loc=(from_window*vec4(VERTEX,1.)).xyz;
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
    float radius=(.058+.198*h.y)*(.63+.58*wet);
    vec2 q=fract(delta)-.5-(h.xy-.5)*.62;
    q+=vec2(q.y*sin(7.*q.y+h.y*5.),cos(q.x*9.+h.x*4.)*.03)*.095;
    float along=dot(q,dir);
    float cross_=dot(q,vec2(dir.y,-dir.x));
    vec2 xy=vec2(cross_,along/(1.+energy*h.y*.86))/max(.009,radius);
    float d=length(xy);
    float aa=clamp(fwidth(d)*.62,.03,.57);
    float cap=(1.-smoothstep(.72-aa,.99+aa,d))*present;
    float rim=cap*exp(-abs(d-.69)*6.);
    return vec4(q/max(.021,radius)*cap,cap,rim);
}

void fragment(){
    vec2 uv=loc.xy+vec2(.413*abs(loc.z)*sign(loc.x),.67*loc.z);
    float cosine=abs(dot(VIEW,NORMAL));
    float path=1.-min(1.,cosine);
    float wet=film.x/(.004+film.x);
    if(blade.y>0.){
        wet=swept((left_motor*vec4(loc,1.)).xyz,wet);
        wet=swept((right_motor*vec4(loc,1.)).xyz,wet);
    }
    float freezing=1.-exp(-14.*film.y);
    float speed=clamp(abs(slip.y)*3.3,0.,1.);
    vec2 direction=normalize(slip+vec2(.00001,.00002));
    vec2 shear=vec2(slip.x*.13,film.z)*vec2(1.,.47);
    vec2 trails=uv-shear;
    trails.x+=.0017*sin(uv.y*34.+uv.x*32.+sin(uv.x*107.));
    vec4 large=beads(trails,direction,51.,wet*.79,speed);
    vec4 fine=beads(uv+vec2(79.15,11.23),direction,127.,wet*.90,.1);
    vec4 small=beads(uv-shear*.14+vec2(18.43,71.23),direction,237.,wet*.76,.3);
    vec4 water=large+fine*.64+small*.38;
    float line=pow(max(0.,sin(512.*trails.x+2.1*sin(34.*trails.y+uv.x*84.))),19.);
    line*=smoothstep(.11,.74,sin(trails.y*41.+trails.x*23.)*.5+.5)*speed*wet*wet;
    float ice_noise=noise3(floor(uv*185.)).g;
    float frost=freezing*(.47+.41*ice_noise+.12*sin(444.*uv.x+144.*uv.y));
    vec2 refract_uv=SCREEN_UV+(.0024+.0012*path)*water.xy+vec2(.00068*line,0.);
    vec3 light=textureLod(outside,clamp(refract_uv,vec2(.001),vec2(.999)),min(3.6,3.6*frost+.55*wet*line)).rgb;
    float glow=.17*water.a+.24*pow(max(.0,1.-length(water.xy-vec2(-.32,.26))),9.)*water.b;
    float trans=clamp(.024+weight*.48+.12*pow(path,4.)+.832*water.z+.32*line+frost,.0,.93);
    vec3 wet_color=mix(tint*.42,light,.91)*(.93+.16*water.y)+glow*(light+.16);
    vec3 scatter=mix(wet_color,vec3(.56,.613,.652),frost);
    ALBEDO=mix(tint*.37,vec3(.216,.271,.319),frost);
    EMISSION=scatter*min(1.,water.z*2.8+.79*line+.91*frost);
    SPECULAR=.48;
    ROUGHNESS=.125+.45*frost;
    CLEARCOAT=.46;
    CLEARCOAT_ROUGHNESS=.088;
    ALPHA=trans;
}
