// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_never,fog_disabled,blend_mix,shadows_disabled;
// Falling drops near the eye. Every instance is one drop of the spectrum in
// a box that repeats around the observer. It is fixed to the moving air and
// falls at its own speed, so an aircraft flies through the rain and the
// apparent slant is the true closing velocity. Only the largest drops are
// drawn. The rest are part of the extinction of the air.
uniform float edge=6.;       // m, side of the box
uniform float least=.001;    // m, smallest drop drawn
uniform float slope=2600.;   // 1/m of the size spectrum
uniform float buoyant=1.;    // fall speed against sea level
uniform vec3 eye;            // position in the air mass, modulo the box
uniform vec3 eye_local;      // the same point in the scene
uniform vec3 air_drift;      // air less observer, m/s
uniform float clock_s;
uniform float exposure=.02;  // s, persistence of the eye
uniform vec3 glow;
uniform float flash=0.;
uniform float cabin=0.;      // m kept clear of drops around the eye
varying float strength;
varying vec2 st;
vec3 seed3(float k){
    vec3 p=fract(vec3(k)*vec3(.1031,.11369,.13787)+vec3(.13,.57,.31));
    p+=dot(p,p.yzx+19.19);
    return fract((p.xxy+p.yzz)*p.zyx);
}
void vertex(){
    float id=float(INSTANCE_ID)+1.;
    vec3 h=seed3(id),g=seed3(id+4096.7);
    float size=min(.006,least-log(max(.0005,g.x))/slope);
    float fall=max(.5,9.65-10.3*exp(-600.*size))*buoyant;
    vec3 place=h*edge;
    place.y-=mod(fall*clock_s,edge);
    vec3 offset=mod(place-eye,edge)-.5*edge;
    vec3 motion=air_drift-vec3(0.,fall,0.);
    vec3 trail=motion*exposure;
    // Narrower than a pixel, a drop dims instead of shrinking.
    float range=max(.05,length(offset));
    float pixel=2.*range/(VIEWPORT_SIZE.y*abs(PROJECTION_MATRIX[1][1]));
    float width=max(size,1.1*pixel);
    // Only transverse motion spreads the light over multiple pixels.
    // Looking along a drop's path should leave a small glint, not a
    // degenerate triangle. Limit the shutter at the edge of the cell.
    vec3 ray=length(offset)>.0001 ? normalize(offset) : -INV_VIEW_MATRIX[2].xyz;
    vec3 transverse=trail-ray*dot(trail,ray);
    float extent=length(transverse);
    vec3 axis=extent>.0001 ? transverse/extent : (abs(ray.y)>.97?vec3(1.,0.,0.):vec3(0.,1.,0.));
    vec3 side=normalize(cross(axis,ray));
    axis=cross(ray,side);
    st=UV*2.-1.;
    float length_m=min(extent,.65*range);
    VERTEX=eye_local+offset+axis*st.y*.5*(length_m+width)+side*st.x*.5*width;
    NORMAL=-ray;
    float nearest=clamp(dot(offset,trail)/max(1.e-8,dot(trail,trail)),-.5,.5);
    float passing=length(offset-trail*nearest);
    float border=.5*edge-max(max(abs(offset.x),abs(offset.y)),abs(offset.z));
    // Share of the time that the drop covers a point of its trail. A bright
    // refracted sky shows about four times as well as a grey patch would.
    strength=min(1.,5.*size/(size+extent))*size/width*smoothstep(0.,.09*edge,border)*
        smoothstep(max(.12,cabin),max(.3,cabin*1.25),passing)*smoothstep(cabin,cabin+.4,range);
}
void fragment(){
    float body=(1.-st.x*st.x)*(1.-smoothstep(.72,1.,abs(st.y)));
    ALBEDO=glow+vec3(.59,.73,1.)*flash;
    ALPHA=clamp(strength*body,0.,.8);
}
