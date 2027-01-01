// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode blend_add, cull_back, unshaded, depth_draw_never, fog_disabled;
// Render the hot part of a visible store plume in the motor frame. Powered
// fraction and ambient expansion come from the flight sample. This light
// model is a visual approximation and does not feed force into the solver.
uniform sampler2D turbulent : filter_linear_mipmap, repeat_enable;
instance uniform vec4 motor; // power, clock, expansion, seed
instance uniform float solids=.68;
varying vec3 local;
varying vec3 camera;
void vertex(){
    local=VERTEX;
    camera=(inverse(MODELVIEW_MATRIX)*vec4(0.,0.,0.,1.)).xyz;
}
void fragment(){
    vec3 slope=normalize(local-camera);
    vec3 lim=(sign(slope)*.5-local)*sign(slope)/max(abs(slope),vec3(.00001));
    float distance_m=max(.0,min(lim.x,min(lim.y,lim.z)));
    vec3 flux=vec3(.0);
    const int samples=12;
    float step_m=distance_m/float(samples);
    float t=motor.y;
    for(int i=0;i<samples;i++){
        vec3 q=local+slope*step_m*(float(i)+.5);
        float z=q.z+.5;
        vec2 uv=vec2(z*.67-t*2.2+motor.w,t*.13)+q.xy*.38;
        vec3 wobble=textureLod(turbulent,uv,0.).rgb-.5;
        float phase=cos(z*31.7/(motor.z*(1.+z*.51))+wobble.r*.68);
        float core=.115+.046*phase;
        float envelope=(.161+.258*smoothstep(0.,.574,z))*(1.-.54*smoothstep(.57,1.,z));
        float r=length(q.xy+wobble.gb*(.014+z*.093));
        float emission=exp(-(3.05-1.26*solids)*z)*(1.-smoothstep(.543,.998,z+.127*wobble.r));
        float hot=exp(-r*r/(core*core))*(.73+.27*phase);
        float jet=1.-smoothstep(.027,envelope,r+wobble.x*.054);
        // Hot gas and incandescent particles radiate separately. Even a
        // clean motor has luminous cells near the nozzle at full power.
        vec3 mantle=mix(vec3(.24,.27,.41),vec3(4.83,2.08,.41),solids);
        vec3 flame=mix(vec3(2.24,2.84,3.73),vec3(4.65,3.86,2.86),solids);
        flux+=step_m*emission*(mantle*jet+flame*hot*(1.+.44*phase));
    }
    ALBEDO=flux*(2.37+.36*motor.z)*motor.x;
    // Remove the empty faces of the ray-march box in close-ups.
    float glow=max(flux.r,max(flux.g,flux.b));
    if(glow<.00001)discard;
    ALPHA=smoothstep(.0,.012,glow)*clamp(motor.x*2.,0.,1.);
}
