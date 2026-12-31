// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_never,fog_disabled,blend_mix,shadows_disabled;
// Crowns thrown up where the largest drops reach the ground or the water.
// Heights come from a 5 x 5 grid of the contact surface around the eye.
uniform float edge=22.;
uniform vec2 eye;            // horizontal position, modulo the box
uniform vec3 eye_local;
uniform float clock_s;
uniform float slope=2600.;
uniform float least=.002;
uniform float heights[25];   // relative to the scene origin
uniform vec2 grid_shift;     // eye less grid centre, m
uniform vec3 glow;
varying vec2 at;              // metres from the point of impact, across and up
varying flat vec4 shot;       // seconds since impact, drop diameter, view tilt, seed
varying flat float pixel;     // metres
varying flat float strength;
vec3 seed3(float k){
    vec3 p=fract(vec3(k)*vec3(.1031,.11369,.13787)+vec3(.13,.57,.31));
    p+=dot(p,p.yzx+19.19);
    return fract((p.xxy+p.yzz)*p.zyx);
}
float level(vec2 p){
    vec2 q=clamp(p/(edge*.25)+2.,0.,3.999);
    ivec2 k=ivec2(q);
    vec2 t=fract(q);
    int i=k.y*5+k.x;
    return mix(mix(heights[i],heights[i+1],t.x),mix(heights[i+5],heights[i+6],t.x),t.y);
}
void vertex(){
    float id=float(INSTANCE_ID)+1.;
    vec3 h=seed3(id);
    const float period=.24;
    float turn=clock_s/period+h.z;
    vec3 g=seed3(id*1.37+mod(floor(turn),211.)*17.3);
    float age=fract(turn)*period;
    float size=min(.006,least-log(max(.002,h.x))/slope);
    vec2 offset=mod(g.xy*edge-eye,edge)-.5*edge;
    vec3 foot=vec3(eye_local.x+offset.x,level(offset+grid_shift)+.004,eye_local.z+offset.y);
    vec3 view=foot-eye_local;
    float range=max(.1,length(view));
    pixel=2.*range/(VIEWPORT_SIZE.y*abs(PROJECTION_MATRIX[1][1]));
    vec3 side=normalize(cross(view,vec3(0.,1.,0.)));
    vec3 top=normalize(cross(side,view));
    // Room for the crown, the droplets it sheds and the ring around it.
    float reach=max(size*16.,2.*pixel);
    at=vec2(UV.x*2.-1.,1.7-UV.y*2.4)*reach;
    shot=vec4(age,size,clamp(-view.y/range,0.,1.),g.z);
    strength=1.-smoothstep(.34*edge,.5*edge,length(offset));
    // Pavement and paint are drawn a few centimetres above the contact
    // surface. Along the line of sight the picture stays where it is.
    float ahead=clamp(.07/max(.2,-view.y),0.,.25);
    VERTEX=eye_local+(view+side*at.x+top*at.y)*(1.-ahead);
}
// Share of a pixel covered by a line of the given half width.
float line(float away,float half_width){
    float w=max(half_width,.6*pixel);
    return min(1.,half_width/w)*(1.-smoothstep(.5*w,1.3*w,abs(away)));
}
void fragment(){
    float age=shot.x,size=shot.y,tilt=shot.z;
    float rise=sqrt(max(.02,1.-tilt*tilt));
    // The sheet stands up in about 10 ms, opens like the square root of time
    // and falls back under its weight. Sizes in drop diameters are fits to
    // published measurements of drops on a thin film: the crown opens to
    // about ten diameters at 8 m/s before it stops.
    float life=.03+9.*size;
    float t=age/life;
    float radius=.8*sqrt(max(0.,8.*size*min(age,.025)))+.4*size;
    float wall=size*3.4*max(0.,4.*t*(1.-t));
    float flat_y=max(.06,tilt);
    float cover=0.;
    float detail=smoothstep(1.3,4.,size*13./pixel);
    if(t<1. && detail>0.){
        float turn=atan(at.y-wall*rise,at.x*flat_y);
        float teeth=.72+.28*sin(turn*9.+shot.w*40.);
        // Rim and foot of the crown are circles seen at an angle.
        float rim=length(vec2(at.x,(at.y-wall*rise)/flat_y))-radius;
        float foot=length(vec2(at.x,at.y/flat_y))-radius*.86;
        cover=max(cover,line(rim*mix(flat_y,1.,abs(cos(turn))),size*.10)*teeth*(1.-.5*t));
        cover=max(cover,line(foot*mix(flat_y,1.,abs(cos(turn))),size*.05)*.4*(1.-t));
        // The sheet between them is thin and shows at its edges.
        float bulge=flat_y*sqrt(max(0.,radius*radius-at.x*at.x));
        float inside=step(abs(at.x),radius)*smoothstep(-.6*pixel,.6*pixel,at.y+bulge)*
            (1.-smoothstep(-.6*pixel,.6*pixel,at.y-wall*rise-bulge));
        cover=max(cover,.20*inside*(.35+.65*pow(clamp(abs(at.x)/radius,0.,1.),4.))*(1.-t));
    }
    // Droplets torn from the rim fly free. They slow little in this time.
    for(int k=0;k<7;++k){
        float u=fract(shot.w*7.31+float(k)*.61803),v=fract(shot.w*13.7+float(k)*.7548),w=fract(shot.w*3.1+float(k)*.5698);
        float way=6.28318*u,run=(.25+.55*v)*size*300.,up=(.35+.75*w)*size*340.;
        vec3 p=vec3(cos(way)*run*age,up*age-4.905*age*age,sin(way)*run*age);
        if(p.y<0.)continue;
        float r=size*(.05+.07*w);
        float away=length(at-vec2(p.x,p.y*rise+p.z*tilt));
        float shown=max(r,.55*pixel);
        cover=max(cover,min(1.,r*r/(shown*shown)*2.2)*(1.-smoothstep(.5*shown,1.2*shown,away)));
    }
    // A ring runs out over the film.
    float ring=length(vec2(at.x,at.y/flat_y))-(size+.17*age);
    cover=max(cover,detail*line(ring*mix(flat_y,1.,.5),.0011)*.22*(1.-smoothstep(.08,.2,age)));
    // Too small to resolve: the light all of it scatters, without a shape.
    float haze_=exp(-dot(at,at)/(2.*max(size*3.5,.7*pixel)*max(size*3.5,.7*pixel)))*min(1.,size*size*40./(pixel*pixel))*max(0.,1.-age/.13);
    cover=max(cover,(1.-detail)*.5*haze_);
    ALBEDO=glow;
    ALPHA=clamp(cover*strength*.8,0.,.8);
}
