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
varying float age;
varying vec2 st;
varying float strength;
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
    age=fract(turn);
    float size=min(.006,least-log(max(.002,h.x))/slope);
    vec2 offset=mod(g.xy*edge-eye,edge)-.5*edge;
    // A drop of 3 mm at 8 m/s throws water a few centimetres high.
    float reach=size*13.;
    float height=reach*4.*age*(1.-age)+.004;
    float width=reach*(.45+.9*age);
    vec3 foot=vec3(eye_local.x+offset.x,level(offset+grid_shift)+.012,eye_local.z+offset.y);
    vec3 view=foot-eye_local;
    float range=max(.1,length(view));
    float pixel=2.*range/(VIEWPORT_SIZE.y*abs(PROJECTION_MATRIX[1][1]));
    vec3 side=normalize(cross(view,vec3(0.,1.,0.)));
    st=vec2(UV.x*2.-1.,1.-UV.y);
    float w=max(width,1.2*pixel),t=max(height,1.2*pixel);
    VERTEX=foot+side*st.x*w*.5+vec3(0.,st.y*t,0.);
    strength=min(1.,width/w)*min(1.,height/t)*(1.-smoothstep(.34*edge,.5*edge,length(offset)));
}
void fragment(){
    // Side view of a crown: a rim of jets above a thin wall.
    float rim=.55+.25*st.x*st.x+.17*sin(st.x*11.);
    float wall=smoothstep(rim+.1,rim-.12,st.y)*(1.-smoothstep(.86,1.,abs(st.x)));
    ALBEDO=glow;
    ALPHA=clamp(wall*(.25+.6*st.y)*(1.-age)*strength*.75,0.,.7);
}
