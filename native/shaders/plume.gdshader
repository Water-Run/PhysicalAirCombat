// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_back, blend_add, unshaded, depth_draw_never, fog_disabled;
instance uniform float level;
instance uniform float rotor;
instance uniform float clock_s;
uniform float seed=0.0;
varying vec3 surface_p;
varying vec3 view_ray;
varying vec3 observer;
uniform float radius=0.42;
uniform float length_m=3.1;

float jitter(vec3 p){
    vec3 i=floor(p);
    vec3 a=fract(p);
    a=a*a*(3.0-2.0*a);
    vec4 k=vec4(0.,37.,71.,108.)+dot(i,vec3(1.,37.,71.));
    vec4 low=fract(sin(k)*14291.37);
    vec4 high=fract(sin(1.+k)*14291.37);
    vec4 m=mix(low,high,a.x);
    return mix(mix(m.x,m.y,a.y),mix(m.z,m.w,a.y),a.z);
}
void vertex(){
    observer=(inverse(MODELVIEW_MATRIX)*vec4(0.,0.,0.,1.)).xyz;
    surface_p=VERTEX;
    view_ray=VERTEX-observer;
}
void fragment(){
    vec3 ray=normalize(view_ray);
    float burn=clamp(level,0.,1.);
    float span=length_m*(.39+.58*burn);
    vec3 flux=vec3(0.);
    float depth=min(radius*2.86/max(.1,length(ray.xy)),length_m*1.19);
    const int steps=12;
    float h=depth/float(steps);
    float t=clock_s+seed;
    for(int j=0;j<steps;j++){
        vec3 pos=surface_p+ray*(h*(float(j)+.35));
        float u=pos.z/span;
        if(u<0. || u>1.)continue;
        vec3 cell=pos*(2.95/radius);
        cell.z-=t*59.;
        float ripple=jitter(cell)*.17+jitter(2.3*cell)*.082;
        float core=.5+.5*cos((u*(3.3+1.7*u)*6.28318)+ripple*1.84);
        float r=length(pos.xy)/radius;
        float edge=(.97-.31*u-.137*core)*(1.+.044*sin(t*41.));
        float gas=1.-smoothstep(.15,.92,r/edge+ripple-.17);
        float tip=exp(-4.1*u)*(1.-smoothstep(.74,1.,u));
        float cone=pow(core,2.73)*(1.-smoothstep(.06,.62,r/edge));
        vec3 flame=mix(vec3(.32,.32,1.0),vec3(1.62,.553,.173),smoothstep(.12,.68,gas));
        flux+=h/radius*tip*(flame*gas+vec3(.74,.87,1.45)*cone*(.37+burn));
    }
    ALBEDO=flux*(.014*rotor+burn*2.28);
    ALPHA=clamp(burn*2.61+.047*rotor,0.0,1.0);
}
